#Requires -Version 7.2
<#
.SYNOPSIS
    Turns the replay adapter of an environment on or off, or on for a number of minutes.
.DESCRIPTION
    Run by the owner, signed in with the Azure CLI. The template deploys the function ReplayAdapter disabled, so it
    costs nothing while nobody watches (ADR 0000); this script sets the app setting AzureWebJobs.ReplayAdapter.Disabled
    of the adapter function app. Changing an app setting restarts the app. The next deployment of the environment
    turns the adapter off again.
.PARAMETER State
    On or Off.
.PARAMETER Minutes
    With On: wait this many minutes, then turn the adapter off again. Ctrl+C leaves it on.
.PARAMETER Environment
    The environment, prod by default.
.EXAMPLE
    pwsh -File eng/azure/Set-ReplayAdapter.ps1 -State On -Minutes 5
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateSet('On', 'Off')] [string] $State,
    [ValidateRange(1, 120)] [int] $Minutes = 0,
    [ValidateSet('dev', 'prod')] [string] $Environment = 'prod'
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Azure.psm1') -Force

$resourceGroup = "rg-signallog-$Environment"
$setting = 'AzureWebJobs.ReplayAdapter.Disabled'

function Set-AdapterState([string] $Name, [bool] $Enabled) {
    $value = if ($Enabled) { 'false' } else { 'true' }
    Invoke-AzCli @('functionapp', 'config', 'appsettings', 'set', '--resource-group', $resourceGroup, '--name',
        $Name, '--settings', "$setting=$value", '--output', 'none') | Out-Null
    $text = if ($Enabled) { 'on' } else { 'off' }
    Write-Host "    + $Name`: replay adapter $text ($setting=$value)" -ForegroundColor Green
}

$query = "[?starts_with(name, 'func-signallog-adapters-')].name | [0]"
$name = "$(Invoke-AzCli @('functionapp', 'list', '--resource-group', $resourceGroup, '--query', $query,
        '--output', 'tsv') | Select-Object -First 1)".Trim()
if (-not $name) { throw "There is no adapter function app in $resourceGroup." }

Set-AdapterState -Name $name -Enabled ($State -eq 'On')
if ($State -eq 'On' -and $Minutes -gt 0) {
    Write-Host "    . on until $([DateTime]::Now.AddMinutes($Minutes).ToString('HH:mm'))" -ForegroundColor DarkGray
    Start-Sleep -Seconds ($Minutes * 60)
    Set-AdapterState -Name $name -Enabled $false
}
elseif ($State -eq 'On') {
    Write-Host '    ! it stays on until you turn it off or the next deployment' -ForegroundColor Yellow
}
