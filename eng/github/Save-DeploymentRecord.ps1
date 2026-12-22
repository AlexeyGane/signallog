#Requires -Version 7.2
<#
.SYNOPSIS
    Records which commit of each part reached prod, or failed to (ADR 0023 revision 2).

.DESCRIPTION
    Run by the job record of deploy.yml, with GH_TOKEN set to the GITHUB_TOKEN of the workflow (deployments: write).
    Creates a GitHub deployment with its status for every part that the run tried to deploy; a part that was skipped
    keeps its last record. New-DeploymentPlan.ps1 reads the records.

.PARAMETER Sha
    The commit that the run deployed.

.PARAMETER Result
    The result of the job of each part: success, failure, cancelled or skipped.

.EXAMPLE
    ./eng/github/Save-DeploymentRecord.ps1 -Sha $sha `
        -Result @{ iac = 'skipped'; functions = 'success'; web = 'skipped' }
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Sha,
    [Parameter(Mandatory)] [hashtable] $Result
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.DeploymentPlan.psm1') -Force

function Invoke-GhPost([string] $Path, [object] $Body) {
    $answer = $Body | ConvertTo-Json -Depth 5 | gh api --method POST $Path --input -
    if ($LASTEXITCODE -ne 0) { throw "POST $Path failed: $answer" }
    return $answer | ConvertFrom-Json
}

$deployments = "repos/$env:GITHUB_REPOSITORY/deployments"
foreach ($part in Get-DeploymentPart) {
    $partResult = $Result[$part.Name]
    $body = Get-DeploymentRecordBody -Part $part -Sha $Sha -Result $partResult -RunId $env:GITHUB_RUN_ID
    if (-not $body) {
        Write-Host "$($part.Name): not deployed by this run, nothing to record"
        continue
    }
    $deployment = Invoke-GhPost -Path $deployments -Body $body
    # The status is for people: the page of the environment shows it. The plan reads the payload
    Invoke-GhPost -Path "$deployments/$($deployment.id)/statuses" -Body @{
        state   = if ($partResult -eq 'success') { 'success' } else { 'failure' }
        log_url = "$env:GITHUB_SERVER_URL/$env:GITHUB_REPOSITORY/actions/runs/$env:GITHUB_RUN_ID"
    } | Out-Null
    Write-Host "$($part.Name): $partResult at $Sha, recorded as deployment $($deployment.id)"
}
