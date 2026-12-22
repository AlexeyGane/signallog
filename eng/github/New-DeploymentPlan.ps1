#Requires -Version 7.2
<#
.SYNOPSIS
    Decides which parts a run of deploy.yml deploys to prod (ADR 0023 revision 2).

.DESCRIPTION
    Run by the job plan of deploy.yml in a full clone, with GH_TOKEN set to the GITHUB_TOKEN of the workflow
    (deployments: read). Reads the newest record of each part from GitHub, compares the commits with Git and lets
    Get-DeploymentDecision decide (SignalLog.DeploymentPlan.psm1). Writes sha, iac, functions and web to the outputs
    of the step and the decisions with their reasons to the summary of the run. It changes nothing.

.PARAMETER Part
    What a manual run deploys: all, iac, functions or web. Empty on a push.

.PARAMETER Ref
    The commit that a manual run deploys. Empty: the commit that the run started from. It must be a commit of main: the
    GitHub Environments check the branch that the run started from, not this value.

.EXAMPLE
    ./eng/github/New-DeploymentPlan.ps1 -Part functions -Ref afb7dd5
#>
[CmdletBinding()]
param(
    [AllowEmptyString()] [ValidateSet('', 'all', 'iac', 'functions', 'web')] [string] $Part = '',
    [AllowEmptyString()] [string] $Ref = ''
)

$ErrorActionPreference = 'Stop'
# git merge-base answers with its exit code
$PSNativeCommandUseErrorActionPreference = $false
Set-StrictMode -Version Latest
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.DeploymentPlan.psm1') -Force

function Resolve-Commit([string] $Name) {
    $commit = git rev-parse --verify --quiet --end-of-options "$Name^{commit}"
    if ($LASTEXITCODE -ne 0) { return $null }
    return ([string] $commit).Trim()
}

function Test-Ancestor([string] $Ancestor, [string] $Descendant) {
    git merge-base --is-ancestor $Ancestor $Descendant
    if ($LASTEXITCODE -gt 1) { throw "git merge-base failed with exit code $LASTEXITCODE" }
    return $LASTEXITCODE -eq 0
}

if ($env:GITHUB_REF -ne 'refs/heads/main') { throw "deploy.yml deploys main only, but runs on $env:GITHUB_REF" }

$wanted = if ($Ref) { $Ref } else { $env:GITHUB_SHA }
$sha = Resolve-Commit $wanted
if (-not $sha) { throw "'$wanted' is not a commit of this repository" }
if (-not (Test-Ancestor $sha 'refs/remotes/origin/main')) { throw "$sha is not a commit of main" }

$decisions = foreach ($item in Get-DeploymentPart) {
    $record = $null
    $isOlder = $false
    $changedFiles = $null
    if (-not $Part) {
        $query = "environment=$($item.Environment)&task=$(Get-DeploymentRecordTask)&per_page=10"
        $json = gh api "repos/$env:GITHUB_REPOSITORY/deployments?$query"
        if ($LASTEXITCODE -ne 0) { throw "Reading the deployments of $($item.Environment) failed" }
        $record = Get-LatestDeploymentRecord -Deployments @($json -join "`n" | ConvertFrom-Json)
    }
    if ($record -and (Resolve-Commit $record.Sha)) {
        $isOlder = $sha -ne $record.Sha -and (Test-Ancestor $sha $record.Sha)
        $pathspecs = @($item.Paths | ForEach-Object { ConvertTo-GitPathspec -Path $_ })
        $changedFiles = @(git diff --name-only --no-renames $record.Sha $sha -- @pathspecs)
        if ($LASTEXITCODE -ne 0) { throw "git diff failed with exit code $LASTEXITCODE" }
    }
    Get-DeploymentDecision -Name $item.Name -Requested $Part -Record $record -IsOlder $isOlder `
        -ChangedFiles $changedFiles
}

$outputs = @("sha=$sha") + @($decisions | ForEach-Object { "$($_.Name)=$("$($_.Deploy)".ToLowerInvariant())" })
$title = "### Plan of the deployment of $($sha.Substring(0, 7))"
$summary = @($title, '', '| Part | Deployed | Why |', '|---|---|---|') +
    @($decisions | ForEach-Object { "| $($_.Name) | $(if ($_.Deploy) { 'yes' } else { 'no' }) | $($_.Reason) |" })
$summary | ForEach-Object { Write-Host $_ }

if ($env:GITHUB_OUTPUT) { Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value $outputs -Encoding utf8NoBOM }
if ($env:GITHUB_STEP_SUMMARY) { Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $summary -Encoding utf8NoBOM }
