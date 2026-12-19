#Requires -Version 7.2
<#
.SYNOPSIS
    Turns the live demo of an environment off at once, or on again: the kill switch of ADR 0024.
.DESCRIPTION
    Run by the owner, signed in with the Azure CLI. Sets the app setting Demo__Enabled of the function apps api and
    adapters. Off: the API refuses every start and heartbeat with HTTP 403 and reports the demo as turned off, and the
    replay adapter stops at its next slot of the queue replay-demo. Changing an app setting restarts the app. The next
    deployment of the environment turns the demo on again (Demo__Enabled in main.bicep).
.PARAMETER State
    On or Off.
.PARAMETER Environment
    The environment, prod by default.
.EXAMPLE
    pwsh -File eng/azure/Set-LiveDemo.ps1 -State Off
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateSet('On', 'Off')] [string] $State,
    [ValidateSet('dev', 'prod')] [string] $Environment = 'prod'
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Azure.psm1') -Force

$resourceGroup = "rg-signallog-$Environment"
$setting = 'Demo__Enabled'
$value = if ($State -eq 'On') { 'true' } else { 'false' }

# The API counts the leases and the adapters run the replay: both read the same setting
foreach ($app in @('api', 'adapters')) {
    $query = "[?starts_with(name, 'func-signallog-$app-')].name | [0]"
    $name = "$(Invoke-AzCli @('functionapp', 'list', '--resource-group', $resourceGroup, '--query', $query,
            '--output', 'tsv') | Select-Object -First 1)".Trim()
    if (-not $name) { throw "There is no $app function app in $resourceGroup." }

    Invoke-AzCli @('functionapp', 'config', 'appsettings', 'set', '--resource-group', $resourceGroup, '--name',
        $name, '--settings', "$setting=$value", '--output', 'none') | Out-Null
    Write-Host "    + $name`: live demo $($State.ToLowerInvariant()) ($setting=$value)" -ForegroundColor Green
}

if ($State -eq 'Off') {
    Write-Host '    ! it stays off until you turn it on or the next deployment' -ForegroundColor Yellow
}
