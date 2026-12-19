# Pester 5 tests for the GitHub Actions workflows under .github/workflows and their lockfile (ADR 0004).
# Run: Invoke-Pester -Path eng/github/tests -Output Detailed

BeforeDiscovery {
    $repository = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $workflows = @(Get-ChildItem -LiteralPath (Join-Path $repository '.github/workflows') -Filter '*.yml' |
            ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } })
}

BeforeAll {
    $repository = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $lockPath = Join-Path $repository '.github/workflows/actions.lock'

    function Get-ActionReference([string] $Path) {
        # "uses: owner/repo[/path]@ref # comment" -> Action (owner/repo), Step (owner/repo/path), Ref
        foreach ($line in Get-Content -LiteralPath $Path) {
            if ($line -match '^\s*(-\s+)?uses:\s*(?<step>(?<action>[^/@\s]+/[^/@\s]+)[^@\s]*)@(?<ref>[^\s#]+)') {
                [pscustomobject]@{ Action = $Matches.action; Step = $Matches.step; Ref = $Matches.ref }
            }
        }
    }

    function Get-LockedWorkflow([string] $Path) {
        # The workflows section of actions.lock: workflow path -> the 'owner/repo@ref' entries it lists
        $locked = @{}
        $current = $null
        $inWorkflows = $false
        foreach ($line in Get-Content -LiteralPath $Path) {
            if ($line -match '^workflows:\s*$') { $inWorkflows = $true; continue }
            if ($line -match '^\S') { $inWorkflows = $false; continue }
            if (-not $inWorkflows) { continue }
            if ($line -match "^\s{4}'(?<workflow>[^']+)':\s*$") {
                $current = $Matches.workflow
                $locked[$current] = [System.Collections.Generic.List[string]]::new()
            }
            elseif ($current -and $line -match "^\s{8}-\s+'(?<entry>[^']+)'\s*$") {
                $locked[$current].Add($Matches.entry.ToLowerInvariant())
            }
        }
        return $locked
    }

    function Get-MissingLockEntry([string] $WorkflowPath, [string] $Key, [hashtable] $Locked) {
        # The actions of a workflow that its lockfile entry does not list; GitHub compares owner and repository
        # names without regard to case, and the lockfile writes them in lowercase
        $entries = if ($Locked.ContainsKey($Key)) { $Locked[$Key] } else { @() }
        foreach ($reference in @(Get-ActionReference $WorkflowPath)) {
            $entry = "$($reference.Action)@$($reference.Ref)".ToLowerInvariant()
            if ($entry -notin $entries) { $entry }
        }
    }
}

Describe 'Workflow <Name>' -ForEach $workflows {
    It 'names a release tag in every uses: line, not a branch or a commit SHA' {
        foreach ($reference in @(Get-ActionReference $Path)) {
            # The one exception (ADR 0004): Azure/static-web-apps-deploy has a tag v1 and a branch v1 at different
            # commits and no other release tag, so its uses: line names the branch v1-self-hosted, which no tag shares
            if ($reference.Action -eq 'Azure/static-web-apps-deploy') {
                $reference.Ref | Should -Be 'v1-self-hosted' -Because "the branch that no tag shares, for $($reference.Step) in $Name"
                continue
            }
            # vMAJOR.MINOR.PATCH; a prefix such as verify/ is part of the tag name of gh-actions-lock
            $reference.Ref | Should -Match '^(?:[a-z]+/)?v\d+\.\d+\.\d+$' -Because "$($reference.Step) in $Name"
        }
    }
    It 'uses one version for all steps of the same action' {
        foreach ($group in @(Get-ActionReference $Path | Group-Object -Property Action)) {
            @($group.Group.Ref | Sort-Object -Unique).Count |
                Should -Be 1 -Because "the steps of $($group.Name) in $Name must run the same version"
        }
    }
    It 'is onboarded to actions.lock with every action it uses' {
        $missing = @(Get-MissingLockEntry -WorkflowPath $Path -Key ".github/workflows/$Name" -Locked (Get-LockedWorkflow $lockPath))
        $missing | Should -BeNullOrEmpty -Because "run gh actions-lock after changing a uses: line of $Name"
    }
}

Describe 'actions.lock' {
    It 'records a full commit for every dependency' {
        $commits = @(Select-String -LiteralPath $lockPath -Pattern "^\s+commit:\s*'(?<commit>[^']*)'" |
                ForEach-Object { $_.Matches[0].Groups['commit'].Value })
        $commits.Count | Should -BeGreaterThan 0
        foreach ($commit in $commits) { $commit | Should -Match '^sha1-[0-9a-f]{40}$' }
    }
    It 'lists no workflow that does not exist' {
        foreach ($workflow in (Get-LockedWorkflow $lockPath).Keys) {
            Join-Path $repository $workflow | Should -Exist
        }
    }
    It 'finds an action that is missing from the lockfile' {
        $workflow = Join-Path $TestDrive 'extra.yml'
        Set-Content -LiteralPath $workflow -Value @(
            'jobs:', '  build:', '    steps:', '      - uses: actions/checkout@v7.0.1', '      - uses: actions/cache@v5.0.0'
        )
        $locked = @{ '.github/workflows/extra.yml' = [System.Collections.Generic.List[string]] @('actions/checkout@v7.0.1') }
        Get-MissingLockEntry -WorkflowPath $workflow -Key '.github/workflows/extra.yml' -Locked $locked |
            Should -Be 'actions/cache@v5.0.0'
    }
}
