# Pester 5 tests for eng/scripts/SignalLog.Change.psm1. External commands (az, gh, git, Azure DevOps REST)
# are mocked; nothing here touches GitHub, Azure Boards or the working copy.
# Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeAll {
    # A copy loaded from another path (for example main while testing a staged change) makes Mock -ModuleName ambiguous
    Get-Module -Name SignalLog.Change | Remove-Module -Force
    $modulePath = Join-Path -Path (Split-Path -Parent $PSScriptRoot) -ChildPath 'SignalLog.Change.psm1'
    Import-Module $modulePath -Force
    Initialize-ChangeContext -Staging (Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'signallog-change-tests') -Token 'test-token' | Out-Null
}

AfterAll {
    Remove-Module SignalLog.Change -Force -ErrorAction SilentlyContinue
}

Describe 'Module' {
    It 'parses without errors' {
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($modulePath, [ref] $null, [ref] $errors) | Out-Null
        $errors | Should -BeNullOrEmpty
    }

    It 'exports Invoke-Change and keeps the command wrappers private' {
        $commands = (Get-Module SignalLog.Change).ExportedFunctions.Keys
        $commands | Should -Contain 'Invoke-Change'
        $commands | Should -Not -Contain 'Invoke-Gh'
        $commands | Should -Not -Contain 'Invoke-Git'
    }

    It 'requires a staging folder for a full change' {
        { Initialize-ChangeContext -Token 'x' } | Should -Throw '*Staging*'
        Initialize-ChangeContext -Staging (Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'signallog-change-tests') -Token 'test-token' | Out-Null
    }

    It 'builds the context from the repository name' {
        $ctx = Get-ChangeContext
        $ctx.Owner | Should -Be 'AlexeyGane'
        $ctx.Name | Should -Be 'signallog'
        $ctx.BaseUrl | Should -Be 'https://dev.azure.com/alexeygane/SignalLog'
    }

    It 'keeps the Azure DevOps token out of the output of Initialize-ChangeContext' {
        # A caller that forgets | Out-Null sees the context on the console (found in AB#97)
        $ctx = Initialize-ChangeContext -Staging 'S' -Token 'secret-token-97'
        $shown = @(
            $ctx | Out-String
            $ctx | Format-List -Property * | Out-String
            $ctx | ConvertTo-Json -Depth 5
            Get-ChangeContext | Out-String
        ) -join "`n"
        $shown | Should -Not -BeLike '*secret-token-97*'
        $ctx.PSObject.Properties.Name | Should -Not -Contain 'Headers'
        $staging = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'signallog-change-tests'
        Initialize-ChangeContext -Staging $staging -Token 'test-token' | Out-Null
    }

    It 'still sends the token to Azure DevOps' {
        $staging = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'signallog-change-tests'
        Initialize-ChangeContext -Staging $staging -Token 'test-token' | Out-Null
        Mock -ModuleName SignalLog.Change Invoke-BoardRequest {
            [pscustomobject]@{ id = 7; auth = $Request.Headers.Authorization }
        }
        (Get-BoardItem -Id 7).auth | Should -Be 'Bearer test-token'
    }
}

Describe 'Expand-ChangeText' {
    It 'replaces every placeholder' {
        Expand-ChangeText 'docs/AB{id}-x AB#{id} {evidence}' @{ id = 17; evidence = 'E' } | Should -Be 'docs/AB17-x AB#17 E'
    }
    It 'leaves text without placeholders alone' {
        Expand-ChangeText 'plain' @{ id = 1 } | Should -Be 'plain'
    }
}

Describe 'Get-StagedSourcePath' {
    It 'maps .github to github in the staging tree' {
        $p = Get-StagedSourcePath -Staging 'S' -Path '.github/pull_request_template.md'
        $p | Should -Be (Join-Path (Join-Path 'S' 'tree') 'github/pull_request_template.md')
    }
    It 'keeps other paths' {
        Get-StagedSourcePath -Staging 'S' -Path 'docs/note.md' | Should -Be (Join-Path (Join-Path 'S' 'tree') 'docs/note.md')
    }
    It 'does not touch names that only start with .github' {
        Get-StagedSourcePath -Staging 'S' -Path '.githubx/a' | Should -Be (Join-Path (Join-Path 'S' 'tree') '.githubx/a')
    }
}

Describe 'Resolve-CheckRun' {
    It 'is pending when there are no checks yet' {
        (Resolve-CheckRun -Checks @()).State | Should -Be 'pending'
    }
    It 'ignores a run cancelled by a newer run of the same check' {
        $checks = @(
            [pscustomobject]@{ name = 'build'; bucket = 'cancel' }
            [pscustomobject]@{ name = 'build'; bucket = 'pass' }
            [pscustomobject]@{ name = 'pr-title'; bucket = 'pass' }
        )
        $r = Resolve-CheckRun -Checks $checks
        $r.State | Should -Be 'pass'
        $r.Summary | Should -Be 'build=pass, pr-title=pass'
    }
    It 'treats a check with only cancelled runs as pending' {
        $r = Resolve-CheckRun -Checks @([pscustomobject]@{ name = 'build'; bucket = 'cancel' })
        $r.State | Should -Be 'pending'
    }
    It 'fails on a red check and names it' {
        $checks = @(
            [pscustomobject]@{ name = 'build'; bucket = 'fail' }
            [pscustomobject]@{ name = 'pr-title'; bucket = 'pass' }
        )
        $r = Resolve-CheckRun -Checks $checks
        $r.State | Should -Be 'fail'
        $r.Failed | Should -Be @('build')
    }
    It 'counts skipped checks as finished' {
        $checks = @(
            [pscustomobject]@{ name = 'deploy'; bucket = 'skipping' }
            [pscustomobject]@{ name = 'build'; bucket = 'pass' }
        )
        (Resolve-CheckRun -Checks $checks).State | Should -Be 'pass'
    }
    It 'waits for the review-threads check like any other check' {
        $checks = @(
            [pscustomobject]@{ name = 'review-threads'; bucket = 'pending' }
            [pscustomobject]@{ name = 'build'; bucket = 'pass' }
        )
        (Resolve-CheckRun -Checks $checks).State | Should -Be 'pending'
    }
}

Describe 'ConvertFrom-RunList' {
    It 'returns null for no runs' {
        ConvertFrom-RunList -Lines @() | Should -BeNullOrEmpty
        ConvertFrom-RunList -Lines $null | Should -BeNullOrEmpty
    }
    It 'returns null for "null null" (regression: AB#19 deployment step)' {
        ConvertFrom-RunList -Lines @('null null') | Should -BeNullOrEmpty
    }
    It 'parses id and url' {
        $run = ConvertFrom-RunList -Lines @('19126734 https://github.com/AlexeyGane/signallog/actions/runs/19126734')
        $run.Id | Should -Be 19126734
        $run.Url | Should -Be 'https://github.com/AlexeyGane/signallog/actions/runs/19126734'
    }
}

Describe 'Format-ReviewProgress' {
    It 'counts the open review threads' {
        $p = Format-ReviewProgress -Open 3 -Total 4
        $p.Done | Should -BeFalse
        $p.Text | Should -Be '3 of 4 review threads open'
    }
    It 'is done when every review thread is resolved' {
        $p = Format-ReviewProgress -Open 0 -Total 4
        $p.Done | Should -BeTrue
        $p.Text | Should -Be 'all 4 review threads resolved: the merge is yours'
    }
    It 'is never done before the workflow has opened any thread' {
        (Format-ReviewProgress -Open 0 -Total 0).Done | Should -BeFalse
    }
}

Describe 'Wait-ReviewAndMerge' {
    It 'reports the open threads and returns once the pull request is merged' {
        $script:answers = [System.Collections.Generic.Queue[object]]::new()
        $script:answers.Enqueue([pscustomobject]@{ state = 'OPEN'; total = 2; open = 1 })
        $script:answers.Enqueue([pscustomobject]@{ state = 'MERGED'; total = 2; open = 0 })
        Mock -ModuleName SignalLog.Change Invoke-Gh { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        Mock -ModuleName SignalLog.Change Get-ReviewThreadCount { $script:answers.Dequeue() }
        Mock -ModuleName SignalLog.Change Start-Sleep { }
        Wait-ReviewAndMerge -Number 40 6>$null
        Should -Invoke -ModuleName SignalLog.Change Get-ReviewThreadCount -Times 2
        Should -Invoke -ModuleName SignalLog.Change Invoke-Gh -Times 1 -ParameterFilter { $Arguments -contains '--web' }
    }
    It 'stops when the pull request is closed without merging' {
        Mock -ModuleName SignalLog.Change Invoke-Gh { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        Mock -ModuleName SignalLog.Change Get-ReviewThreadCount { [pscustomobject]@{ state = 'CLOSED'; total = 1; open = 1 } }
        { Wait-ReviewAndMerge -Number 40 6>$null } | Should -Throw '*closed without merging*'
    }
}

Describe 'Copy-StagedFile and Reset-PreparedFile with a deleted file' {
    BeforeEach {
        $files = [ordered]@{
            'a.md'    = @('1111111111111111111111111111111111111111', '2222222222222222222222222222222222222222')
            'gone.ps1' = @('4444444444444444444444444444444444444444', $null)
        }
    }
    It 'deletes a file whose blob after the change is null and copies the others' {
        Mock -ModuleName SignalLog.Change New-Item { }
        Mock -ModuleName SignalLog.Change Copy-Item { }
        Mock -ModuleName SignalLog.Change Remove-Item { }
        Mock -ModuleName SignalLog.Change Test-Path { $true }
        Copy-StagedFile -Files $files
        Should -Invoke -ModuleName SignalLog.Change Remove-Item -Times 1 -ParameterFilter { $LiteralPath -eq 'gone.ps1' }
        Should -Invoke -ModuleName SignalLog.Change Copy-Item -Times 1 -ParameterFilter { $Destination -eq 'a.md' }
    }
    It 'puts back a deletion left by an interrupted run (<status>)' -ForEach @(@{ status = ' D' }, @{ status = 'D ' }) {
        $script:line = "$status gone.ps1"
        Mock -ModuleName SignalLog.Change Invoke-Git {
            if ($Arguments[0] -eq 'status') { [pscustomobject]@{ ExitCode = 0; Output = @($script:line) } }
            else { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        }
        Reset-PreparedFile -Files $files 6>$null
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -Times 1 -Exactly -ParameterFilter { $Arguments[0] -eq 'restore' -and $Arguments -contains 'gone.ps1' }
    }
    It 'refuses a deletion the change did not prepare' {
        Mock -ModuleName SignalLog.Change Invoke-Git { [pscustomobject]@{ ExitCode = 0; Output = @(' D a.md') } } -ParameterFilter { $Arguments[0] -eq 'status' }
        Mock -ModuleName SignalLog.Change Test-Path { $LiteralPath -ne 'a.md' }
        { Reset-PreparedFile -Files $files } | Should -Throw '*did not prepare*'
    }
}

Describe 'Add-ChangeFile in a Git repository' {
    # A real repository in the temp folder: the case it covers is how git itself treats a deletion in the index
    BeforeEach {
        $repo = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "signallog-add-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path $repo | Out-Null
        Push-Location -LiteralPath $repo
        git init --quiet
        git config user.email 'test@example.com'
        git config user.name 'Test'
        git config commit.gpgsign false
        Set-Content -LiteralPath 'a.md' -Value 'a'
        Set-Content -LiteralPath 'gone.md' -Value 'gone'
        Set-Content -LiteralPath 'staged-gone.md' -Value 'staged'
        git add --all
        git commit --quiet --message 'base'
        Set-Content -LiteralPath 'a.md' -Value 'a2'
        Set-Content -LiteralPath 'new.md' -Value 'new'
        Remove-Item -LiteralPath 'gone.md'
        git rm --quiet 'staged-gone.md'
        $files = [ordered]@{
            'a.md'           = @($null, "$(git hash-object 'a.md')".Trim())
            'new.md'         = @($null, "$(git hash-object 'new.md')".Trim())
            'gone.md'        = @($null, $null)
            'staged-gone.md' = @($null, $null)
        }
    }
    AfterEach {
        Pop-Location
        Remove-Item -LiteralPath $repo -Recurse -Force
    }
    It 'stages a deletion that is only in the working copy and one that is already staged' {
        Add-ChangeFile -Files $files
        { Test-StagedBlob -Files $files } | Should -Not -Throw
        @(git diff --cached --name-status) | Sort-Object | Should -Be @("D`tgone.md", "D`tstaged-gone.md", "M`ta.md", "A`tnew.md" | Sort-Object)
    }
    It 'stages the same result when it runs again' {
        Add-ChangeFile -Files $files
        Add-ChangeFile -Files $files
        { Test-StagedBlob -Files $files } | Should -Not -Throw
    }
}

Describe 'Invoke-ResultCheck' {
    It 'counts failures, encodes names and treats a throwing check as failed' {
        $checks = [ordered]@{
            'page opens'     = $true
            'a < b'          = $false
            'throws'         = { throw 'boom' }
            'scriptblock ok' = { 1 -eq 1 }
        }
        $r = Invoke-ResultCheck -Checks $checks 6>$null
        $r.Failed | Should -Be 2
        $r.Html | Should -Match '<li>OK: page opens</li>'
        $r.Html | Should -Match '<li><b>FAILED</b>: a &lt; b</li>'
        $r.Html | Should -Match '<li><b>FAILED</b>: throws</li>'
        $r.Html | Should -Match '<li>OK: scriptblock ok</li>'
    }
}

Describe 'Test-Baseline' {
    BeforeAll {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[-1]) {
                'HEAD:a.md' { [pscustomobject]@{ ExitCode = 0; Output = @('1111111111111111111111111111111111111111') } }
                default { [pscustomobject]@{ ExitCode = 1; Output = @() } }
            }
        }
    }
    It 'passes when blobs match and a new file is absent' {
        $files = [ordered]@{ 'a.md' = @('1111111111111111111111111111111111111111', 'x'); 'new.md' = @($null, 'y') }
        { Test-Baseline -Files $files 6>$null } | Should -Not -Throw
    }
    It 'throws when a blob differs' {
        $files = [ordered]@{ 'a.md' = @('2222222222222222222222222222222222222222', 'x') }
        { Test-Baseline -Files $files } | Should -Throw '*a.md at HEAD*'
    }
    It 'throws when a file expected to exist is absent' {
        $files = [ordered]@{ 'gone.md' = @('3333333333333333333333333333333333333333', 'x') }
        { Test-Baseline -Files $files } | Should -Throw '*absent*'
    }
}

Describe 'Test-PullRequestHead' {
    BeforeEach {
        $files = [ordered]@{ 'a.md' = @('1111111111111111111111111111111111111111', '2222222222222222222222222222222222222222'); 'new.md' = @($null, '3333333333333333333333333333333333333333') }
    }
    It 'passes when the branch carries the staged blobs and nothing else' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'rev-parse' {
                    switch ($Arguments[-1]) {
                        'origin/feature/AB9-x:a.md' { [pscustomobject]@{ ExitCode = 0; Output = @('2222222222222222222222222222222222222222') } }
                        'origin/feature/AB9-x:new.md' { [pscustomobject]@{ ExitCode = 0; Output = @('3333333333333333333333333333333333333333') } }
                        default { [pscustomobject]@{ ExitCode = 1; Output = @() } }
                    }
                }
                'diff' { [pscustomobject]@{ ExitCode = 0; Output = @('a.md', 'new.md') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        { Test-PullRequestHead -Branch 'feature/AB9-x' -Files $files 6>$null } | Should -Not -Throw
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'fetch' -and $Arguments -contains 'feature/AB9-x' } -Times 1
    }
    It 'throws and names the file when the branch carries an earlier version (regression: AB#26, PR #29)' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'rev-parse' {
                    switch ($Arguments[-1]) {
                        'origin/feature/AB9-x:a.md' { [pscustomobject]@{ ExitCode = 0; Output = @('4444444444444444444444444444444444444444') } }
                        'origin/feature/AB9-x:new.md' { [pscustomobject]@{ ExitCode = 0; Output = @('3333333333333333333333333333333333333333') } }
                        default { [pscustomobject]@{ ExitCode = 1; Output = @() } }
                    }
                }
                'diff' { [pscustomobject]@{ ExitCode = 0; Output = @('a.md', 'new.md') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        { Test-PullRequestHead -Branch 'feature/AB9-x' -Files $files } | Should -Throw '*a.md: 4444444444444444444444444444444444444444 on the branch, 2222222222222222222222222222222222222222 in this change*'
    }
    It 'throws when a file of the change is missing on the branch' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'rev-parse' {
                    if ($Arguments[-1] -eq 'origin/feature/AB9-x:a.md') { [pscustomobject]@{ ExitCode = 0; Output = @('2222222222222222222222222222222222222222') } }
                    else { [pscustomobject]@{ ExitCode = 1; Output = @() } }
                }
                'diff' { [pscustomobject]@{ ExitCode = 0; Output = @('a.md') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        { Test-PullRequestHead -Branch 'feature/AB9-x' -Files $files } | Should -Throw '*new.md: absent on the branch*'
    }
    It 'throws when the branch changes a file outside the change' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'rev-parse' {
                    switch ($Arguments[-1]) {
                        'origin/feature/AB9-x:a.md' { [pscustomobject]@{ ExitCode = 0; Output = @('2222222222222222222222222222222222222222') } }
                        'origin/feature/AB9-x:new.md' { [pscustomobject]@{ ExitCode = 0; Output = @('3333333333333333333333333333333333333333') } }
                        default { [pscustomobject]@{ ExitCode = 1; Output = @() } }
                    }
                }
                'diff' { [pscustomobject]@{ ExitCode = 0; Output = @('a.md', 'new.md', 'stray.md') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        { Test-PullRequestHead -Branch 'feature/AB9-x' -Files $files } | Should -Throw '*stray.md: changed on the branch, not part of this change*'
    }
    It 'throws when the branch cannot be fetched' {
        Mock -ModuleName SignalLog.Change Invoke-Git { [pscustomobject]@{ ExitCode = 128; Output = @("fatal: couldn't find remote ref") } } -ParameterFilter { $Arguments[0] -eq 'fetch' }
        { Test-PullRequestHead -Branch 'feature/AB9-x' -Files $files } | Should -Throw '*git fetch*failed*'
    }
}

Describe 'Invoke-Change on a resumed run' {
    It 'stops before the CI wait when the open pull request carries other blobs' {
        Mock -ModuleName SignalLog.Change Get-BoardItem { [pscustomobject]@{ fields = [pscustomobject]@{ 'System.State' = 'Resolved' } } }
        Mock -ModuleName SignalLog.Change Get-ChangePullRequest { $null } -ParameterFilter { $State -eq 'merged' }
        Mock -ModuleName SignalLog.Change Get-ChangePullRequest { 29 } -ParameterFilter { $State -eq 'open' }
        Mock -ModuleName SignalLog.Change New-SignedCommit { throw 'must not commit' }
        Mock -ModuleName SignalLog.Change Wait-PullRequestCheck { throw 'must not wait' }
        Mock -ModuleName SignalLog.Change Wait-ReviewAndMerge { throw 'must not wait for the merge' }
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'rev-parse' { [pscustomobject]@{ ExitCode = 0; Output = @('4444444444444444444444444444444444444444') } }
                'diff' { [pscustomobject]@{ ExitCode = 0; Output = @('a.md') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        $change = @{
            Story  = 26
            Branch = 'feature/AB{id}-x'
            Title  = 't AB#{id}'
            Files  = [ordered]@{ 'a.md' = @('1111111111111111111111111111111111111111', '2222222222222222222222222222222222222222') }
        }
        { Invoke-Change $change 6>$null } | Should -Throw '*feature/AB26-x does not carry this change*'
        Should -Invoke -ModuleName SignalLog.Change Wait-PullRequestCheck -Times 0
        Should -Invoke -ModuleName SignalLog.Change New-SignedCommit -Times 0
    }
}

Describe 'Test-WorkingTreeChange' {
    BeforeEach {
        $files = [ordered]@{
            'a.md'    = @('1111111111111111111111111111111111111111', '2222222222222222222222222222222222222222')
            'new.md'  = @($null, '3333333333333333333333333333333333333333')
            'gone.md' = @('4444444444444444444444444444444444444444', $null)
        }
        Mock -ModuleName SignalLog.Change Test-Path { $true }
        Mock -ModuleName SignalLog.Change Test-Path { $false } -ParameterFilter { $LiteralPath -eq 'gone.md' }
    }
    It 'passes when the working copy holds exactly the change, a deleted file included' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'status' { [pscustomobject]@{ ExitCode = 0; Output = @(' M a.md', '?? new.md', ' D gone.md') } }
                'hash-object' {
                    switch ($Arguments[-1]) {
                        'a.md' { [pscustomobject]@{ ExitCode = 0; Output = @('2222222222222222222222222222222222222222') } }
                        'new.md' { [pscustomobject]@{ ExitCode = 0; Output = @('3333333333333333333333333333333333333333') } }
                    }
                }
            }
        }
        { Test-WorkingTreeChange -Files $files 6>$null } | Should -Not -Throw
    }
    It 'throws and names a file the change does not include' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'status' { [pscustomobject]@{ ExitCode = 0; Output = @(' M a.md', '?? new.md', ' D gone.md', ' M stray.md') } }
                'hash-object' {
                    switch ($Arguments[-1]) {
                        'a.md' { [pscustomobject]@{ ExitCode = 0; Output = @('2222222222222222222222222222222222222222') } }
                        'new.md' { [pscustomobject]@{ ExitCode = 0; Output = @('3333333333333333333333333333333333333333') } }
                    }
                }
            }
        }
        { Test-WorkingTreeChange -Files $files } | Should -Throw '*stray.md: changed in the working copy, not part of this change*'
    }
    It 'throws and names a file whose content differs from the verified blob' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'status' { [pscustomobject]@{ ExitCode = 0; Output = @(' M a.md', '?? new.md', ' D gone.md') } }
                'hash-object' {
                    switch ($Arguments[-1]) {
                        'a.md' { [pscustomobject]@{ ExitCode = 0; Output = @('5555555555555555555555555555555555555555') } }
                        'new.md' { [pscustomobject]@{ ExitCode = 0; Output = @('3333333333333333333333333333333333333333') } }
                    }
                }
            }
        }
        { Test-WorkingTreeChange -Files $files } | Should -Throw '*a.md: 5555555555555555555555555555555555555555 in the working copy, 2222222222222222222222222222222222222222 in this change*'
    }
    It 'throws when a file to be deleted is still there' {
        Mock -ModuleName SignalLog.Change Test-Path { $true } -ParameterFilter { $LiteralPath -eq 'gone.md' }
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'status' { [pscustomobject]@{ ExitCode = 0; Output = @(' M a.md', '?? new.md') } }
                'hash-object' {
                    switch ($Arguments[-1]) {
                        'a.md' { [pscustomobject]@{ ExitCode = 0; Output = @('2222222222222222222222222222222222222222') } }
                        'new.md' { [pscustomobject]@{ ExitCode = 0; Output = @('3333333333333333333333333333333333333333') } }
                        'gone.md' { [pscustomobject]@{ ExitCode = 0; Output = @('4444444444444444444444444444444444444444') } }
                    }
                }
            }
        }
        { Test-WorkingTreeChange -Files $files } | Should -Throw '*gone.md: 4444444444444444444444444444444444444444 in the working copy, absent in this change*'
    }
}

Describe 'Test-ChangeBranch' {
    It 'passes on the branch with no commits beyond main' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'branch' { [pscustomobject]@{ ExitCode = 0; Output = @('feature/AB9-x') } }
                'rev-list' { [pscustomobject]@{ ExitCode = 0; Output = @('0') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        { Test-ChangeBranch -Branch 'feature/AB9-x' 6>$null } | Should -Not -Throw
    }
    It 'names a detached HEAD instead of failing on an empty branch name' {
        Mock -ModuleName SignalLog.Change Invoke-Git { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        { Test-ChangeBranch -Branch 'feature/AB9-x' } | Should -Throw "*on 'a detached HEAD'*"
    }
    It 'throws on another branch' {
        Mock -ModuleName SignalLog.Change Invoke-Git { [pscustomobject]@{ ExitCode = 0; Output = @('main') } }
        { Test-ChangeBranch -Branch 'feature/AB9-x' } | Should -Throw "*on 'main', expected feature/AB9-x*"
    }
    It 'throws when the branch already has commits' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'branch' { [pscustomobject]@{ ExitCode = 0; Output = @('feature/AB9-x') } }
                'rev-list' { [pscustomobject]@{ ExitCode = 0; Output = @('2') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        { Test-ChangeBranch -Branch 'feature/AB9-x' } | Should -Throw '*already has 2 commit(s)*'
    }
}

Describe 'Start-Change' {
    BeforeEach {
        Mock -ModuleName SignalLog.Change Get-BoardItem { [pscustomobject]@{ fields = [pscustomobject]@{ 'System.State' = 'New' } } }
        Mock -ModuleName SignalLog.Change Set-BoardItemState { }
    }
    It 'makes the work item Active and creates the branch from an up-to-date main' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            if ($Arguments[0] -eq 'branch' -and $Arguments[1] -eq '--show-current') { [pscustomobject]@{ ExitCode = 0; Output = @('main') } }
            else { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        }
        $r = Start-Change @{ Story = 9; Branch = 'feature/AB{id}-x' } 6>$null
        $r.Id | Should -Be 9
        $r.Branch | Should -Be 'feature/AB9-x'
        Should -Invoke -ModuleName SignalLog.Change Set-BoardItemState -ParameterFilter { $Id -eq 9 -and $State -eq 'Active' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'pull' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'switch' -and $Arguments[1] -eq '-c' -and $Arguments[2] -eq 'feature/AB9-x' -and $Arguments[3] -eq 'origin/main' } -Times 1
    }
    It 'starts from a detached HEAD in a second working copy without touching main' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'branch' { [pscustomobject]@{ ExitCode = 0; Output = @() } }
                'worktree' { [pscustomobject]@{ ExitCode = 0; Output = @('worktree /repos/SignalLog', 'HEAD 1111', 'branch refs/heads/main', '', 'worktree /repos/SignalLog-docs', 'HEAD 2222', 'detached') } }
                'rev-parse' { [pscustomobject]@{ ExitCode = 0; Output = @('/repos/SignalLog-docs') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        (Start-Change @{ Story = 9; Branch = 'docs/AB{id}-x' } 6>$null).Branch | Should -Be 'docs/AB9-x'
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'switch' -and $Arguments[1] -eq 'main' } -Times 0
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'pull' } -Times 0
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'switch' -and $Arguments[1] -eq '-c' -and $Arguments[2] -eq 'docs/AB9-x' -and $Arguments[3] -eq 'origin/main' } -Times 1
    }
    It 'refuses to leave uncommitted changes behind' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'branch' { [pscustomobject]@{ ExitCode = 0; Output = @('main') } }
                'status' { [pscustomobject]@{ ExitCode = 0; Output = @(' M docs/note.md') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        { Start-Change @{ Story = 9; Branch = 'feature/AB{id}-x' } 6>$null } | Should -Throw '*uncommitted changes*'
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'switch' } -Times 0
    }
    It 'does nothing to git when the branch is already checked out' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            if ($Arguments[0] -eq 'branch' -and $Arguments[1] -eq '--show-current') { [pscustomobject]@{ ExitCode = 0; Output = @('feature/AB9-x') } }
            else { throw "unexpected git $($Arguments -join ' ')" }
        }
        (Start-Change @{ Story = 9; Branch = 'feature/AB{id}-x' } 6>$null).Branch | Should -Be 'feature/AB9-x'
    }
}

Describe 'Update-MainBranch with two working copies' {
    It 'switches to main and pulls in the working copy that owns main' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'worktree' { [pscustomobject]@{ ExitCode = 0; Output = @('worktree /repos/SignalLog', 'branch refs/heads/main', '', 'worktree /repos/SignalLog-docs', 'detached') } }
                'rev-parse' { [pscustomobject]@{ ExitCode = 0; Output = @('/repos/SignalLog/') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        Update-MainBranch
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'fetch' -and $Arguments -contains 'main' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'switch' -and $Arguments[1] -eq 'main' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'pull' } -Times 1
    }
    It 'detaches at origin/main when another working copy has main checked out' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'worktree' { [pscustomobject]@{ ExitCode = 0; Output = @('worktree /repos/SignalLog', 'branch refs/heads/main', '', 'worktree /repos/SignalLog-docs', 'branch refs/heads/docs/AB9-x') } }
                'rev-parse' { [pscustomobject]@{ ExitCode = 0; Output = @('/repos/SignalLog-docs') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        Update-MainBranch
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'switch' -and $Arguments[1] -eq '--detach' -and $Arguments[2] -eq 'origin/main' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'switch' -and $Arguments[1] -eq 'main' } -Times 0
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'pull' } -Times 0
    }
    It 'works as before with a single working copy' {
        Mock -ModuleName SignalLog.Change Invoke-Git {
            switch ($Arguments[0]) {
                'worktree' { [pscustomobject]@{ ExitCode = 0; Output = @('worktree /repos/SignalLog', 'branch refs/heads/docs/AB9-x') } }
                'rev-parse' { [pscustomobject]@{ ExitCode = 0; Output = @('/repos/SignalLog') } }
                default { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            }
        }
        Update-MainBranch
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'switch' -and $Arguments[1] -eq 'main' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Invoke-Git -ParameterFilter { $Arguments[0] -eq 'pull' } -Times 1
    }
    It 'says that a failed fetch may be a lock of the other working copy' {
        Mock -ModuleName SignalLog.Change Invoke-Git { [pscustomobject]@{ ExitCode = 1; Output = @("error: cannot lock ref 'refs/remotes/origin/main'") } } -ParameterFilter { $Arguments[0] -eq 'fetch' }
        { Update-MainBranch } | Should -Throw '*another working copy may hold a lock*'
    }
}

Describe 'Invoke-SolutionCheck' {
    It 'runs the CI build steps, the build without persistent build servers, and reads the test summary' {
        Mock -ModuleName SignalLog.Change Invoke-Native {
            if ($Arguments[0] -eq 'test') { [pscustomobject]@{ ExitCode = 0; Output = @('Test run summary: Passed!', '  total: 57') } }
            elseif (($Arguments -join ' ') -match 'Invoke-Pester') { [pscustomobject]@{ ExitCode = 0; Output = @('RESULT 1 1 0 5.7.1') } }
            else { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        }
        $r = Invoke-SolutionCheck 6>$null
        $r.Passed | Should -BeTrue
        $r.Tests | Should -Be 'total: 57'
        Should -Invoke -ModuleName SignalLog.Change Invoke-Native -ParameterFilter { $FilePath -eq 'dotnet' -and $Arguments[0] -eq 'build' -and $Arguments -contains '--disable-build-servers' -and $Arguments -contains 'Release' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Invoke-Native -ParameterFilter { $FilePath -eq 'pwsh' -and ($Arguments -join ' ') -match 'Test-BannedApi\.ps1' } -Times 1
    }
    It 'runs the tooling tests last, in their own pwsh process, and reports their summary' {
        Mock -ModuleName SignalLog.Change Invoke-Native {
            if (($Arguments -join ' ') -match 'Invoke-Pester') { [pscustomobject]@{ ExitCode = 0; Output = @('Tests Passed: 110', 'RESULT 110 110 0 5.7.1') } }
            else { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        }
        $r = Invoke-SolutionCheck 6>$null
        $r.Passed | Should -BeTrue
        $r.Tooling | Should -Match '^110 of 110 passed \(Pester 5\.7\.1, PowerShell '
        Should -Invoke -ModuleName SignalLog.Change Invoke-Native -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'pwsh' -and $Arguments -contains '-NoProfile' -and ($Arguments -join ' ') -match 'Invoke-Pester' }
    }
    It 'fails on failed tooling tests although Invoke-Pester exits 0' {
        Mock -ModuleName SignalLog.Change Invoke-Native {
            if (($Arguments -join ' ') -match 'Invoke-Pester') { [pscustomobject]@{ ExitCode = 0; Output = @('RESULT 107 110 3 5.7.1') } }
            else { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        }
        $r = Invoke-SolutionCheck 6>$null
        $r.Passed | Should -BeFalse
        $r.Failed | Should -Be @('tooling')
    }
    It 'stops at the first failed step and names it, also when the failed run prints no summary' {
        Mock -ModuleName SignalLog.Change Invoke-Native {
            if ($Arguments[0] -eq 'test') { [pscustomobject]@{ ExitCode = 1; Output = @('failed') } }
            else { [pscustomobject]@{ ExitCode = 0; Output = @() } }
        }
        $r = Invoke-SolutionCheck 6>$null
        $r.Passed | Should -BeFalse
        $r.Failed | Should -Be @('test')
        Should -Invoke -ModuleName SignalLog.Change Invoke-Native -ParameterFilter { $Arguments[0] -eq 'format' } -Times 0
    }
}

Describe 'Tooling tests in their own process' {
    It 'tests both test folders of the given tree, quoting the path' {
        $command = Get-ToolingTestCommand -Root "D:\src\_staging\o'brien\build"
        $command | Should -Match ([regex]::Escape("'D:\src\_staging\o''brien\build"))
        $command | Should -Match 'eng.scripts.tests'
        $command | Should -Match 'eng.github.tests'
        $command | Should -Match '-MinimumVersion 5\.5 -MaximumVersion 5\.99\.99'
        $command | Should -Match "'RESULT \{0\} \{1\} \{2\} \{3\}'"
    }
    It 'reads the RESULT line and ignores the rest of the output' {
        $r = ConvertFrom-ToolingTestOutput -Output @('[+] something', 'RESULT 3 4 1 5.7.1', 'trailing')
        $r.Passed | Should -BeFalse
        $r.FailedCount | Should -Be 1
        $r.Summary | Should -Match '^3 of 4 passed \(Pester 5\.7\.1'
    }
    It 'is never passed without tests or without a RESULT line' {
        (ConvertFrom-ToolingTestOutput -Output @('RESULT 0 0 0 5.7.1')).Passed | Should -BeFalse
        ConvertFrom-ToolingTestOutput -Output @('no result') | Should -BeNullOrEmpty
    }
    It 'runs pwsh without the profile and throws when Pester reports no result' {
        Mock -ModuleName SignalLog.Change Invoke-Native { [pscustomobject]@{ ExitCode = 1; Output = @('Import-Module: Pester not found') } }
        { Invoke-ToolingTest -Root 'x' 6>$null } | Should -Throw '*no result*'
        Should -Invoke -ModuleName SignalLog.Change Invoke-Native -Times 1 -ParameterFilter { $FilePath -eq 'pwsh' -and $Arguments[0] -eq '-NoProfile' -and $Arguments -contains '-NonInteractive' }
    }
    It 'returns the result of a run in a real new process' -Skip:(-not (Get-Command -Name pwsh -ErrorAction SilentlyContinue)) {
        $tree = Join-Path -Path $TestDrive -ChildPath 'tree'
        foreach ($folder in 'eng/scripts/tests', 'eng/github/tests') { New-Item -ItemType Directory -Path (Join-Path $tree $folder) -Force | Out-Null }
        Set-Content -LiteralPath (Join-Path $tree 'eng/scripts/tests/A.Tests.ps1') -Value "Describe 'a' { It 'passes' { 1 | Should -Be 1 } }"
        Set-Content -LiteralPath (Join-Path $tree 'eng/github/tests/B.Tests.ps1') -Value "Describe 'b' { It 'fails' { 1 | Should -Be 2 } }"
        Mock -ModuleName SignalLog.Change Out-Host { }
        $r = Invoke-ToolingTest -Root $tree 6>$null
        $r.TotalCount | Should -Be 2
        $r.FailedCount | Should -Be 1
        $r.Passed | Should -BeFalse
    }
}

Describe 'Copy-ChangeTestTree' {
    BeforeEach {
        $script:root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
        $script:work = Join-Path -Path $root -ChildPath 'work'
        $script:staging = Join-Path -Path $root -ChildPath 'staging'
        foreach ($file in @{ 'a.md' = 'old a'; 'keep.md' = 'keep'; 'gone.ps1' = 'gone'; '.github/workflows/ci.yml' = 'old ci' }.GetEnumerator()) {
            $path = Join-Path -Path $work -ChildPath $file.Key
            New-Item -ItemType Directory -Path (Split-Path -Path $path -Parent) -Force | Out-Null
            Set-Content -LiteralPath $path -Value $file.Value -NoNewline
        }
        foreach ($file in @{ 'tree/a.md' = 'new a'; 'tree/new.md' = 'new'; 'tree/github/workflows/ci.yml' = 'new ci' }.GetEnumerator()) {
            $path = Join-Path -Path $staging -ChildPath $file.Key
            New-Item -ItemType Directory -Path (Split-Path -Path $path -Parent) -Force | Out-Null
            Set-Content -LiteralPath $path -Value $file.Value -NoNewline
        }
        Initialize-ChangeContext -Staging $staging -Token 'test-token' | Out-Null
        Mock -ModuleName SignalLog.Change Invoke-Git { [pscustomobject]@{ ExitCode = 0; Output = @('a.md', 'keep.md', 'gone.ps1', '.github/workflows/ci.yml', 'listed-but-deleted.md') } } -ParameterFilter { $Arguments -contains 'ls-files' }
        Push-Location -LiteralPath $work
    }
    AfterEach {
        Pop-Location
    }
    It 'copies the working copy, applies the staged files and leaves out the deleted ones' {
        $files = [ordered]@{
            'a.md'                     = @(('1' * 40), ('2' * 40))
            'new.md'                   = @($null, ('3' * 40))
            '.github/workflows/ci.yml' = @(('4' * 40), ('5' * 40))
            'gone.ps1'                 = @(('6' * 40), $null)
        }
        $build = Copy-ChangeTestTree -Files $files
        $build | Should -Be (Join-Path -Path $staging -ChildPath 'build')
        Get-Content -LiteralPath (Join-Path $build 'a.md') -Raw | Should -Be 'new a'
        Get-Content -LiteralPath (Join-Path $build 'new.md') -Raw | Should -Be 'new'
        Get-Content -LiteralPath (Join-Path $build '.github/workflows/ci.yml') -Raw | Should -Be 'new ci'
        Get-Content -LiteralPath (Join-Path $build 'keep.md') -Raw | Should -Be 'keep'
        Test-Path -LiteralPath (Join-Path $build 'gone.ps1') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $build 'listed-but-deleted.md') | Should -BeFalse
    }
    It 'replaces an earlier copy' {
        $stale = Join-Path -Path $staging -ChildPath 'build/stale.md'
        New-Item -ItemType Directory -Path (Split-Path -Path $stale -Parent) -Force | Out-Null
        Set-Content -LiteralPath $stale -Value 'stale'
        $build = Copy-ChangeTestTree -Files ([ordered]@{})
        Test-Path -LiteralPath (Join-Path $build 'stale.md') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $build 'keep.md') | Should -BeTrue
    }
}

Describe 'Invoke-Change in branch mode' {
    It 'checks branch, baseline on origin/main and working copy, and commits on the branch without copying staged files' {
        Mock -ModuleName SignalLog.Change Get-BoardItem { [pscustomobject]@{ fields = [pscustomobject]@{ 'System.State' = 'Active' } } }
        Mock -ModuleName SignalLog.Change Get-ChangePullRequest { $null }
        Mock -ModuleName SignalLog.Change Test-ChangeBranch { }
        Mock -ModuleName SignalLog.Change Test-Baseline { }
        Mock -ModuleName SignalLog.Change Test-WorkingTreeChange { }
        Mock -ModuleName SignalLog.Change Test-BoardComment { $true }
        Mock -ModuleName SignalLog.Change Reset-PreparedFile { throw 'must not reset' }
        Mock -ModuleName SignalLog.Change Update-MainBranch { throw 'must not switch to main' }
        Mock -ModuleName SignalLog.Change Copy-StagedFile { throw 'must not copy staged files' }
        Mock -ModuleName SignalLog.Change New-SignedCommit { }
        Mock -ModuleName SignalLog.Change New-ChangePullRequest { throw 'stop after the commit' }
        $change = @{
            Story           = 9
            FromWorkingTree = $true
            Branch          = 'feature/AB{id}-x'
            Title           = 't AB#{id}'
            Files           = [ordered]@{ 'a.md' = @('1111111111111111111111111111111111111111', '2222222222222222222222222222222222222222') }
            CommitBody      = 'body'
            PrBody          = 'Work item: AB#{id}'
        }
        { Invoke-Change $change 6>$null } | Should -Throw '*stop after the commit*'
        Should -Invoke -ModuleName SignalLog.Change Test-ChangeBranch -ParameterFilter { $Branch -eq 'feature/AB9-x' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Test-Baseline -ParameterFilter { $Revision -eq 'origin/main' } -Times 1
        Should -Invoke -ModuleName SignalLog.Change Test-WorkingTreeChange -Times 1
        Should -Invoke -ModuleName SignalLog.Change New-SignedCommit -ParameterFilter { $OnBranch -and $Branch -eq 'feature/AB9-x' } -Times 1
    }
}

Describe 'Invoke-Change session link' {
    BeforeEach {
        Mock -ModuleName SignalLog.Change Get-BoardItem {
            [pscustomobject]@{ fields = [pscustomobject]@{ 'System.State' = 'Active' } }
        }
        Mock -ModuleName SignalLog.Change Get-ChangePullRequest { $null }
        Mock -ModuleName SignalLog.Change Test-ChangeBranch { }
        Mock -ModuleName SignalLog.Change Test-Baseline { }
        Mock -ModuleName SignalLog.Change Test-WorkingTreeChange { }
        Mock -ModuleName SignalLog.Change Test-BoardComment { $true }
        Mock -ModuleName SignalLog.Change New-SignedCommit { $global:SignalLogCommitMessage = $Message }
        Mock -ModuleName SignalLog.Change New-ChangePullRequest {
            $global:SignalLogPullRequestBody = $Body
            throw 'stop after the pull request'
        }
        $script:blobBefore = '1' * 40
        $script:blobAfter = '2' * 40
        $script:change = @{
            Story           = 9
            FromWorkingTree = $true
            Branch          = 'feature/AB{id}-x'
            Title           = 't AB#{id}'
            Files           = [ordered]@{ 'a.md' = @($script:blobBefore, $script:blobAfter) }
            CommitBody      = 'body'
            PrBody          = 'Work item: AB#{id}'
        }
    }
    AfterEach {
        $captured = 'SignalLogCommitMessage', 'SignalLogPullRequestBody'
        Remove-Variable -Name $captured -Scope Global -ErrorAction SilentlyContinue
    }

    It 'writes the Claude-Session trailer and the pull request line from Session' {
        $script:change.Session = 'https://claude.ai/chat/new-session'
        { Invoke-Change $script:change 6>$null } | Should -Throw '*stop after the pull request*'
        $global:SignalLogCommitMessage | Should -BeLike "*`nClaude-Session: https://claude.ai/chat/new-session"
        $global:SignalLogPullRequestBody | Should -BeLike "*`n`nhttps://claude.ai/chat/new-session"
    }
    It 'writes neither without Session' {
        { Invoke-Change $script:change 6>$null } | Should -Throw '*stop after the pull request*'
        $global:SignalLogCommitMessage | Should -BeLike '*Co-Authored-By: Claude*'
        $global:SignalLogCommitMessage | Should -Not -BeLike '*Claude-Session*'
        $global:SignalLogPullRequestBody | Should -Not -BeLike '*claude.ai*'
    }
    It 'refuses a Session that is not an https URL before it touches the work item' {
        Mock -ModuleName SignalLog.Change Resolve-ChangeWorkItem { throw 'must not resolve the work item' }
        $script:change.Session = 'session_01'
        { Invoke-Change $script:change 6>$null } | Should -Throw '*https URL*'
        Should -Invoke -ModuleName SignalLog.Change Resolve-ChangeWorkItem -Times 0
    }
    It 'names no fixed Claude session in the module' {
        Get-Content -LiteralPath $modulePath -Raw | Should -Not -BeLike '*claude.ai/code/session_*'
    }
}

Describe 'New-BoardItem' {
    It 'returns an existing work item without creating one' {
        Mock -ModuleName SignalLog.Change Invoke-BoardApi { [pscustomobject]@{ workItems = @([pscustomobject]@{ id = 42 }) } } -ParameterFilter { $Path -like 'wit/wiql*' }
        Mock -ModuleName SignalLog.Change Invoke-BoardApi { throw 'must not create' } -ParameterFilter { $Path -like 'wit/workitems/$*' }
        New-BoardItem -Item @{ Type = 'User Story'; Title = 'T'; Area = 'Platform' } -ParentId 1 6>$null | Should -Be 42
    }
    It 'creates the work item under its parent when none exists' {
        Mock -ModuleName SignalLog.Change Invoke-BoardApi { [pscustomobject]@{ workItems = @() } } -ParameterFilter { $Path -like 'wit/wiql*' }
        Mock -ModuleName SignalLog.Change Invoke-BoardApi { [pscustomobject]@{ id = 43 } } -ParameterFilter { $Path -like 'wit/workitems/$*' }
        New-BoardItem -Item @{ Type = 'User Story'; Title = 'T'; Area = 'Platform'; Tags = 'ADR-0003' } -ParentId 15 6>$null | Should -Be 43
        Should -Invoke -ModuleName SignalLog.Change Invoke-BoardApi -ParameterFilter {
            $Path -like 'wit/workitems/$User%20Story*' -and $Body -match 'workItems/15' -and $Body -match 'SignalLog\\\\Platform'
        } -Times 1
    }
}

Describe 'Test-BoardComment' {
    It 'finds a marker in the Discussion' {
        Mock -ModuleName SignalLog.Change Invoke-BoardApi { [pscustomobject]@{ comments = @([pscustomobject]@{ text = '<p><b>[evidence AB#17]</b></p>' }) } }
        Test-BoardComment -Id 17 -Marker '[evidence AB#17]' | Should -BeTrue
        Test-BoardComment -Id 17 -Marker '[result AB#17]' | Should -BeFalse
    }
    It 'is false for a work item without comments' {
        Mock -ModuleName SignalLog.Change Invoke-BoardApi { [pscustomobject]@{ comments = @() } }
        Test-BoardComment -Id 17 -Marker '[evidence AB#17]' | Should -BeFalse
    }
}

Describe 'Wait-Deployment' {
    BeforeEach {
        Mock -ModuleName SignalLog.Change Start-Sleep { }
    }

    It 'waits for the run to appear instead of watching run "null"' {
        $global:SignalLogChangeTestCalls = 0
        Mock -ModuleName SignalLog.Change Wait-WorkflowRun { 'success' }
        Mock -ModuleName SignalLog.Change Invoke-Gh {
            $global:SignalLogChangeTestCalls++
            if ($global:SignalLogChangeTestCalls -lt 3) { [pscustomobject]@{ ExitCode = 0; Output = @() } }
            else { [pscustomobject]@{ ExitCode = 0; Output = @('555 https://example.test/runs/555') } }
        }
        $run = Wait-Deployment -Sha 'abc' 6>$null
        $run.Id | Should -Be 555
        Should -Invoke -ModuleName SignalLog.Change Wait-WorkflowRun -ParameterFilter { $Run.Id -eq 555 } -Times 1
        Remove-Variable -Name SignalLogChangeTestCalls -Scope Global
    }

    It 'throws with the conclusion when the run does not succeed' {
        Mock -ModuleName SignalLog.Change Wait-WorkflowRun { 'failure' }
        Mock -ModuleName SignalLog.Change Invoke-Gh {
            [pscustomobject]@{ ExitCode = 0; Output = @('7 https://example.test/runs/7') }
        }
        { Wait-Deployment -Sha 'abc' 6>$null } | Should -Throw '*failed (failure)*'
    }
}

Describe 'Wait-WorkflowRun (AB#68)' {
    BeforeEach {
        Mock -ModuleName SignalLog.Change Start-Sleep { }
        $run = [pscustomobject]@{ Id = 900; Url = 'https://example.test/runs/900' }
    }

    It 'returns the conclusion of the completed run' {
        Mock -ModuleName SignalLog.Change Invoke-Gh {
            [pscustomobject]@{ ExitCode = 0; Output = @('completed success', 'completed|deploy (prod)') }
        }
        Wait-WorkflowRun -Run $run -Workflow 'iac.yml' 6>$null | Should -Be 'success'
    }

    It 'names the run that holds the concurrency group of a pending run, with its link' {
        $global:SignalLogChangeTestViews = 0
        Mock -ModuleName SignalLog.Change Invoke-Gh {
            if ($Arguments[1] -eq 'list') {
                return [pscustomobject]@{
                    ExitCode = 0
                    Output   = @(
                        '900 pending 439652a https://example.test/runs/900'
                        '800 waiting 6817060 https://example.test/runs/800'
                    )
                }
            }
            $global:SignalLogChangeTestViews++
            if ($global:SignalLogChangeTestViews -eq 1) {
                return [pscustomobject]@{ ExitCode = 0; Output = @('pending null', 'pending|what-if (prod)') }
            }

            return [pscustomobject]@{ ExitCode = 0; Output = @('completed success', 'completed|what-if (prod)') }
        }
        $output = Wait-WorkflowRun -Run $run -Workflow 'iac.yml' 6>&1 | ForEach-Object { "$_" }
        $output | Should -Contain '      run 800 at 6817060, waits for an approval: approve or reject it: https://example.test/runs/800'
        ($output -join "`n") | Should -Not -Match 'run 900 at'
        Remove-Variable -Name SignalLogChangeTestViews -Scope Global
    }

    It 'asks for the approval once while a job waits for it' {
        $global:SignalLogChangeTestViews = 0
        Mock -ModuleName SignalLog.Change Invoke-Gh {
            $global:SignalLogChangeTestViews++
            if ($global:SignalLogChangeTestViews -le 3) {
                return [pscustomobject]@{
                    ExitCode = 0
                    Output   = @('waiting null', 'completed|what-if (prod)', 'waiting|deploy (prod)')
                }
            }

            return [pscustomobject]@{ ExitCode = 0; Output = @('completed success', 'completed|deploy (prod)') }
        }
        $output = Wait-WorkflowRun -Run $run -Workflow 'iac.yml' 6>&1 | ForEach-Object { "$_" }
        $approval = @($output | Where-Object { $_ -match 'Waiting for your approval' })
        $approval.Count | Should -Be 1
        $approval[0] | Should -Match 'https://example.test/runs/900'
        Should -Invoke -ModuleName SignalLog.Change Invoke-Gh -ParameterFilter { $Arguments[1] -eq 'list' } -Times 0
        Remove-Variable -Name SignalLogChangeTestViews -Scope Global
    }

    It 'keeps polling when gh fails for a moment' {
        $global:SignalLogChangeTestViews = 0
        Mock -ModuleName SignalLog.Change Invoke-Gh {
            $global:SignalLogChangeTestViews++
            if ($global:SignalLogChangeTestViews -eq 1) { return [pscustomobject]@{ ExitCode = 1; Output = @() } }

            return [pscustomobject]@{ ExitCode = 0; Output = @('completed failure', 'completed|deploy (prod)') }
        }
        Wait-WorkflowRun -Run $run -Workflow 'iac.yml' 6>$null | Should -Be 'failure'
        Remove-Variable -Name SignalLogChangeTestViews -Scope Global
    }
}

Describe 'Azure DevOps token' {
    BeforeEach {
        $global:SignalLogTokenCount = 0
        Mock -ModuleName SignalLog.Change Invoke-Az { $global:SignalLogTokenCount++; "token-$global:SignalLogTokenCount" }
        $ctx = Initialize-ChangeContext -Staging 'S'
    }
    AfterEach {
        Remove-Variable -Name SignalLogTokenCount, SignalLogRequestCount -Scope Global -ErrorAction SilentlyContinue
        Initialize-ChangeContext -Staging (Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath 'signallog-change-tests') -Token 'test-token' | Out-Null
    }

    It 'is taken from the Azure CLI at start' {
        Mock -ModuleName SignalLog.Change Invoke-BoardRequest {
            [pscustomobject]@{ id = 7; auth = $Request.Headers.Authorization }
        }
        $ctx.TokenFromAz | Should -BeTrue
        (Get-BoardItem -Id 7).auth | Should -Be 'Bearer token-1'
    }
    It 'stays out of the context shown on the console, also after it is renewed' {
        Mock -ModuleName SignalLog.Change Invoke-BoardRequest { [pscustomobject]@{ id = 7 } }
        $ctx.TokenTaken = (Get-Date).AddMinutes(-31)
        Get-BoardItem -Id 7 6>$null | Out-Null
        $global:SignalLogTokenCount | Should -Be 2
        $shown = (Get-ChangeContext | Format-List -Property * | Out-String) + ($ctx | ConvertTo-Json -Depth 5)
        $shown | Should -Not -BeLike '*token-1*'
        $shown | Should -Not -BeLike '*token-2*'
    }
    It 'is renewed before a request when it is older than 30 minutes' {
        Mock -ModuleName SignalLog.Change Invoke-BoardRequest { [pscustomobject]@{ id = 7; auth = $Request.Headers.Authorization } }
        $ctx.TokenTaken = (Get-Date).AddMinutes(-31)
        $item = Get-BoardItem -Id 7 6>$null
        $item.auth | Should -Be 'Bearer token-2'
        $global:SignalLogTokenCount | Should -Be 2
    }
    It 'is kept while it is fresh' {
        Mock -ModuleName SignalLog.Change Invoke-BoardRequest { [pscustomobject]@{ id = 7 } }
        Get-BoardItem -Id 7 | Out-Null
        $global:SignalLogTokenCount | Should -Be 1
    }
    It 'is renewed and the request repeated once when Azure DevOps answers with a sign-in page' {
        $global:SignalLogRequestCount = 0
        Mock -ModuleName SignalLog.Change Invoke-BoardRequest {
            $global:SignalLogRequestCount++
            if ($global:SignalLogRequestCount -eq 1) { '<html>Sign in</html>' } else { [pscustomobject]@{ comments = @(); auth = $Request.Headers.Authorization } }
        }
        $answer = & (Get-Module SignalLog.Change) { Invoke-BoardApi -Path 'wit/workItems/22/comments' } 6>$null
        $answer.auth | Should -Be 'Bearer token-2'
        $global:SignalLogRequestCount | Should -Be 2
    }
    It 'throws a clear error when the page comes back again' {
        Mock -ModuleName SignalLog.Change Invoke-BoardRequest { '<html>Sign in</html>' }
        { Test-BoardComment -Id 22 -Marker '[result AB#22]' 6>$null } | Should -Throw '*page instead of JSON*'
    }
    It 'is never replaced when it was given for tests' {
        Initialize-ChangeContext -Staging 'S' -Token 'fixed' | Out-Null
        Mock -ModuleName SignalLog.Change Invoke-BoardRequest { '<html>Sign in</html>' }
        { Get-BoardItem -Id 1 } | Should -Throw '*page instead of JSON*'
        $global:SignalLogTokenCount | Should -Be 1 -Because 'only the start-up context of BeforeEach asked az'
    }
}
