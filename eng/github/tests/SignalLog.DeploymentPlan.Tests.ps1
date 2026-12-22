# Pester 5 tests for deploy.yml and its plan (ADR 0023 revision 2): eng/github/SignalLog.DeploymentPlan.psm1,
# New-DeploymentPlan.ps1 and Save-DeploymentRecord.ps1. The scripts run against a Git repository in the test folder and
# a function gh that answers in the place of GitHub.
# Run: Invoke-Pester -Path eng/github/tests -Output Detailed

BeforeAll {
    $scripts = Split-Path -Parent $PSScriptRoot
    $root = Split-Path -Parent (Split-Path -Parent $scripts)
    Import-Module (Join-Path -Path $scripts -ChildPath 'SignalLog.DeploymentPlan.psm1') -Force

    $workflows = Join-Path -Path $root -ChildPath '.github/workflows'
    $deploy = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'deploy.yml')

    function Get-WorkflowPath([string] $File) {
        # The entries of the first paths: list of a workflow
        $text = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath $File)
        $list = [regex]::Match($text, "(?m)^    paths:\s*\n(?:^      (?:- '[^']+'|#[^\n]*)\s*\n)+").Value
        return @([regex]::Matches($list, "- '([^']+)'") | ForEach-Object { $_.Groups[1].Value })
    }

    function Get-DeployJob([string] $Name) {
        $job = [regex]::Match($deploy, ('(?ms)^  ' + $Name + ':\s*$(.+?)(?=^  \S|\z)'))
        $job.Success | Should -BeTrue -Because "deploy.yml has the job $Name"
        return $job.Groups[1].Value
    }

    function New-Record([string] $Sha, [string] $Result = 'success', [long] $Id = 1) {
        $payload = [pscustomobject]@{ result = $Result }
        [pscustomobject]@{ id = $Id; sha = $Sha; task = 'signallog-record'; payload = $payload }
    }

    $shaA = 'a' * 40
    $shaB = 'b' * 40
}

AfterAll {
    Remove-Module SignalLog.DeploymentPlan -Force -ErrorAction SilentlyContinue
}

Describe 'Workflow deploy.yml' {
    It 'starts on a push for the union of the paths of the parts' {
        $union = @((Get-DeploymentPart).Paths | Where-Object { -not $_.StartsWith('!') } | Sort-Object -Unique)
        # src/** holds the web UI too
        $union = @($union | Where-Object { $_ -ne 'src/SignalLog.Web/**' })
        @(Get-WorkflowPath 'deploy.yml' | Sort-Object -Unique) | Should -Be $union
    }

    It 'previews a pull request for the same paths as the part iac' {
        $iac = Get-DeploymentPart | Where-Object Name -EQ 'iac'
        @(Get-WorkflowPath 'iac.yml' | Sort-Object) | Should -Be @($iac.Paths | Sort-Object)
    }

    It 'has one group of runs that no called workflow uses, or a job would wait for its own run' {
        $deploy | Should -Match '(?m)^concurrency:\s*\n  group: deploy-prod\s*\n  cancel-in-progress: false\s*$'
        foreach ($file in @('iac.yml', 'functions.yml', 'web.yml')) {
            $called = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath $file)
            $called | Should -Not -Match '(?m)^\s+group: .*(deploy-prod|github\.workflow)' -Because $file
        }
    }

    It 'calls the workflow of each part with the planned commit, the secrets and an ID token' {
        foreach ($part in Get-DeploymentPart) {
            $job = Get-DeployJob $part.Name
            $job | Should -Match "uses: \./\.github/workflows/$($part.Name)\.yml"
            $job | Should -Match 'ref: \$\{\{ needs\.plan\.outputs\.sha \}\}'
            $job | Should -Match '(?m)^    secrets: inherit\s*$'
            $job | Should -Match '(?m)^      id-token: write\s*$'
        }
        # The job what-if asks for it, and GitHub starts no run whose called workflow asks for more than the caller has
        Get-DeployJob 'iac' | Should -Match '(?m)^      pull-requests: write\s*$'
    }

    It 'runs a part only after every planned part above it has succeeded' {
        $iacDone = "\(needs\.plan\.outputs\.iac == 'false' \|\| needs\.iac\.result == 'success'\)"
        $functionsDone = "\(needs\.plan\.outputs\.functions == 'false' \|\| needs\.functions\.result == 'success'\)"
        Get-DeployJob 'functions' |
            Should -Match "(?s)!cancelled\(\) && needs\.plan\.outputs\.functions == 'true'\s+&& $iacDone"
        Get-DeployJob 'web' | Should -Match (
            "(?s)!cancelled\(\) && needs\.plan\.outputs\.web == 'true'\s+&& $iacDone\s+&& $functionsDone")
    }

    It 'records the results also after a failure, with the only token that may write deployments' {
        Get-DeployJob 'record' | Should -Match "if: always\(\) && needs\.plan\.result == 'success'"
        [regex]::Matches($deploy, 'deployments: write').Count | Should -Be 1
        Get-DeployJob 'record' | Should -Match 'deployments: write'
    }

    It 'passes the inputs through the environment, never into the text of a script' {
        $deploy | Should -Not -Match '(?m)run:.*\$\{\{'
        Get-DeployJob 'plan' | Should -Match 'REF: \$\{\{ inputs\.ref \}\}'
    }
}

Describe 'Get-LatestDeploymentRecord' {
    It 'is null without a record, and leaves out the deployments that GitHub creates for a job' {
        Get-LatestDeploymentRecord -Deployments @() | Should -BeNullOrEmpty
        $own = [pscustomobject]@{ id = 9; sha = $shaB; task = 'deploy'; payload = [pscustomobject]@{} }
        Get-LatestDeploymentRecord -Deployments @($own) | Should -BeNullOrEmpty
    }

    It 'takes the newest record, whatever the order of the answer' {
        $records = @((New-Record $shaA -Id 5), (New-Record $shaB 'failure' -Id 7), (New-Record $shaA -Id 6))
        $record = Get-LatestDeploymentRecord -Deployments $records
        $record.Sha | Should -Be $shaB
        $record.Succeeded | Should -BeFalse
    }

    It 'reads a payload that GitHub returns as text' {
        $record = [pscustomobject]@{ id = 1; sha = $shaA; task = 'signallog-record'; payload = '{"result":"success"}' }
        (Get-LatestDeploymentRecord -Deployments @($record)).Succeeded | Should -BeTrue
    }
}

Describe 'Get-DeploymentDecision' {
    BeforeAll {
        $good = [pscustomobject]@{ Sha = $shaA; Succeeded = $true }
        $bad = [pscustomobject]@{ Sha = $shaA; Succeeded = $false }
    }

    It 'deploys a part that changed since its last success, and names a file' {
        $decision = Get-DeploymentDecision -Name 'web' -Record $good -ChangedFiles @('a.ts', 'b.ts', 'c.ts')
        $decision.Deploy | Should -BeTrue
        $decision.Reason | Should -Be 'changed since aaaaaaa: `a.ts` and 2 more'
    }

    It 'leaves out a part without a change' {
        (Get-DeploymentDecision -Name 'web' -Record $good -ChangedFiles @()).Deploy | Should -BeFalse
    }

    It 'deploys without a record, after a failed attempt and when Git cannot compare' {
        (Get-DeploymentDecision -Name 'web' -Record $null -ChangedFiles $null).Deploy | Should -BeTrue
        # Also when no file differs: the failed attempt may have replaced a part of prod
        (Get-DeploymentDecision -Name 'web' -Record $bad -ChangedFiles @()).Deploy | Should -BeTrue
        (Get-DeploymentDecision -Name 'web' -Record $good -ChangedFiles $null).Deploy | Should -BeTrue
    }

    It 'never puts an older push over a newer deployment' {
        $decision = Get-DeploymentDecision -Name 'web' -Record $good -IsOlder $true -ChangedFiles @('a.ts')
        $decision.Deploy | Should -BeFalse
    }

    It 'deploys by hand what the run names, changed or not' {
        (Get-DeploymentDecision -Name 'web' -Requested 'all' -Record $null).Deploy | Should -BeTrue
        (Get-DeploymentDecision -Name 'web' -Requested 'web' -Record $null).Deploy | Should -BeTrue
        (Get-DeploymentDecision -Name 'web' -Requested 'iac' -Record $null).Deploy | Should -BeFalse
    }
}

Describe 'New-DeploymentPlan.ps1' {
    BeforeAll {
        $clone = Join-Path -Path $TestDrive -ChildPath 'clone'
        New-Item -ItemType Directory -Path $clone | Out-Null
        Push-Location -LiteralPath $clone
        git init --quiet --initial-branch main

        function Add-Commit([string[]] $Files) {
            foreach ($file in $Files) {
                New-Item -ItemType File -Path $file -Force -Value ([guid]::NewGuid().ToString()) | Out-Null
            }
            git add --all
            git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit --quiet --message c
            return git rev-parse HEAD
        }

        $first = Add-Commit @('src/SignalLog.Api/a.cs', 'src/SignalLog.Web/a.ts', 'infra/environment/main.bicep')
        $code = Add-Commit @('src/SignalLog.Api/a.cs')
        $page = Add-Commit @('src/SignalLog.Web/a.ts')
        $docs = Add-Commit @('docs/a.md')
        git update-ref refs/remotes/origin/main HEAD
        git switch --quiet --create other $first
        $foreign = Add-Commit @('src/SignalLog.Api/b.cs')
        git switch --quiet main

        $saved = @{}
        foreach ($name in @('GITHUB_REF', 'GITHUB_SHA', 'GITHUB_REPOSITORY', 'GITHUB_OUTPUT', 'GITHUB_STEP_SUMMARY')) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $env:GITHUB_REPOSITORY = 'o/r'
        $env:GITHUB_STEP_SUMMARY = Join-Path -Path $TestDrive -ChildPath 'summary.md'

        # The commit of the last success of each environment
        $global:planRecords = @{}
        function global:gh {
            $global:LASTEXITCODE = 0
            $environment = [regex]::Match("$args", 'environment=([a-z-]+)&').Groups[1].Value
            $sha = $global:planRecords[$environment]
            if (-not $sha) { return '[]' }
            return ConvertTo-Json -Compress -InputObject @(
                @{ id = 1; sha = $sha; task = 'signallog-record'; payload = @{ result = 'success' } })
        }

        function Invoke-Plan([string] $Commit, [hashtable] $Records = @{}, [hashtable] $Arguments = @{}) {
            $env:GITHUB_REF = 'refs/heads/main'
            $env:GITHUB_SHA = $Commit
            $env:GITHUB_OUTPUT = Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).txt"
            $global:planRecords = $Records
            & (Join-Path -Path $scripts -ChildPath 'New-DeploymentPlan.ps1') @Arguments 6>$null
            return (Get-Content -LiteralPath $env:GITHUB_OUTPUT) -join ' '
        }
    }

    AfterAll {
        Pop-Location
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        Remove-Item -Path Function:\gh
        Remove-Variable -Name planRecords -Scope Global
    }

    It 'finds the changes of a run that the queue cancelled, not only those of the last push' {
        # $code was cancelled: nothing recorded it. The push of $page alone changes the web UI only
        $records = @{ 'prod' = $first; 'prod-code' = $first; 'prod-web' = $first }
        Invoke-Plan -Commit $page -Records $records | Should -Be "sha=$page iac=false functions=true web=true"
    }

    It 'compares each part with its own last commit' {
        $records = @{ 'prod' = $first; 'prod-code' = $code; 'prod-web' = $first }
        Invoke-Plan -Commit $page -Records $records | Should -Be "sha=$page iac=false functions=false web=true"
    }

    It 'takes a change of the web UI for no change of the functions, and a change of docs for none at all' {
        $records = @{ 'prod' = $code; 'prod-code' = $code; 'prod-web' = $page }
        Invoke-Plan -Commit $docs -Records $records | Should -Be "sha=$docs iac=false functions=false web=false"
    }

    It 'deploys everything without records' {
        Invoke-Plan -Commit $docs | Should -Be "sha=$docs iac=true functions=true web=true"
    }

    It 'leaves out a push that is older than what is deployed' {
        $records = @{ 'prod' = $page; 'prod-code' = $page; 'prod-web' = $page }
        Invoke-Plan -Commit $code -Records $records | Should -Be "sha=$code iac=false functions=false web=false"
    }

    It 'rolls one part back to an earlier commit of main, also by its short name' {
        $arguments = @{ Part = 'functions'; Ref = $first.Substring(0, 8) }
        Invoke-Plan -Commit $docs -Arguments $arguments | Should -Be "sha=$first iac=false functions=true web=false"
    }

    It 'takes the empty inputs of a push' {
        Invoke-Plan -Commit $docs -Arguments @{ Part = ''; Ref = '' } | Should -Match "^sha=$docs "
    }

    It 'refuses a commit outside main, an unknown name and a run from another branch' {
        foreach ($name in @($foreign, 'other')) {
            { Invoke-Plan -Commit $docs -Arguments @{ Part = 'all'; Ref = $name } } |
                Should -Throw '*is not a commit of main*'
        }
        { Invoke-Plan -Commit $docs -Arguments @{ Part = 'all'; Ref = '--all' } } |
            Should -Throw '*is not a commit of this repository*'
        $env:GITHUB_REF = 'refs/heads/other'
        { & (Join-Path -Path $scripts -ChildPath 'New-DeploymentPlan.ps1') } | Should -Throw '*deploys main only*'
    }

    It 'says in the summary what is deployed and why' {
        Get-Content -Raw -LiteralPath $env:GITHUB_STEP_SUMMARY |
            Should -Match '\| functions \| yes \| changed since [0-9a-f]{7}: `src/SignalLog.Api/a.cs` \|'
    }
}

Describe 'Save-DeploymentRecord.ps1' {
    BeforeAll {
        $global:posts = [System.Collections.Generic.List[object]]::new()
        function global:gh {
            $global:LASTEXITCODE = 0
            $body = $input | Out-String | ConvertFrom-Json
            $global:posts.Add([pscustomobject]@{ Path = "$($args[3])"; Body = $body })
            return '{ "id": 42 }'
        }
        $savedRepository = $env:GITHUB_REPOSITORY
        $savedRun = $env:GITHUB_RUN_ID
        $env:GITHUB_REPOSITORY = 'o/r'
        $env:GITHUB_RUN_ID = '7'
        & (Join-Path -Path $scripts -ChildPath 'Save-DeploymentRecord.ps1') -Sha $shaA `
            -Result @{ iac = 'success'; functions = 'cancelled'; web = 'skipped' } 6>$null
    }

    AfterAll {
        $env:GITHUB_REPOSITORY = $savedRepository
        $env:GITHUB_RUN_ID = $savedRun
        Remove-Item -Path Function:\gh
        Remove-Variable -Name posts -Scope Global
    }

    It 'records an attempt with its result, and nothing for a part that did not run' {
        $created = @($global:posts | Where-Object Path -EQ 'repos/o/r/deployments')
        $created.Body.environment | Should -Be @('prod', 'prod-code')
        $created.Body.payload.result | Should -Be @('success', 'cancelled')
        $created.Body.ref | Should -Be @($shaA, $shaA)
        $statuses = @($global:posts | Where-Object Path -EQ 'repos/o/r/deployments/42/statuses')
        $statuses.Body.state | Should -Be @('success', 'failure')
    }

    It 'asks GitHub for no merge and for no check' {
        $global:posts[0].Body.auto_merge | Should -BeFalse
        $global:posts[0].Body.PSObject.Properties.Name | Should -Contain 'required_contexts'
        @($global:posts[0].Body.required_contexts).Count | Should -Be 0
    }
}
