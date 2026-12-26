#Requires -Version 7.2
<#
.SYNOPSIS
    Waits until the Functions host of each function app runs in Azure, or fails with the name of each app whose host
    does not (ADR 0023 revision 3).

.DESCRIPTION
    Run by functions.yml after it has published the packages, signed in to the Azure CLI as the identity that publishes
    code; the owner can run it at any time. It only reads: it invokes no function, stores no tick and does not start
    the live demo. The request wakes an app that has no instance.

    The identity needs Microsoft.Web/sites/hostruntime/host/read. That action reads the state of the host; the keys of
    the host and every change have actions of their own.

.PARAMETER Name
    The function apps.

.PARAMETER ResourceGroup
    Their resource group.

.PARAMETER LogFolder
    A folder with the deployment log of each app, <app>.log.json, as Kudu returns it. A failure then quotes the lines
    that tell of a failed start.

.PARAMETER CheckKeysRefused
    Also fail if the identity gets the keys of a host. For the identity of the pipeline only: the owner may read them.

.EXAMPLE
    ./eng/github/Wait-FunctionAppStart.ps1 -Name $names -ResourceGroup rg-signallog-prod
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string[]] $Name,
    [Parameter(Mandatory)] [string] $ResourceGroup,
    [string] $LogFolder = '',
    [switch] $CheckKeysRefused
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.FunctionApps.psm1') -Force

function Get-AzValue([string[]] $Arguments) {
    $value = az @Arguments --output tsv
    if ($LASTEXITCODE -ne 0 -or -not $value) { throw "az $($Arguments[0..1] -join ' ') failed" }
    return ([string] $value).Trim()
}

$settings = (Import-PowerShellDataFile -LiteralPath (
        Join-Path -Path $PSScriptRoot -ChildPath 'function-apps.settings.psd1')).Host
$subscriptionId = Get-AzValue @('account', 'show', '--query', 'id')
$token = Get-AzValue @('account', 'get-access-token', '--resource', 'https://management.azure.com/',
    '--query', 'accessToken')
if ($env:GITHUB_ACTIONS) { Write-Host "::add-mask::$token" }

$site = @{ SubscriptionId = $subscriptionId; ResourceGroup = $ResourceGroup }
$request = @{ Token = $token; TimeoutSeconds = $settings.RequestTimeoutSeconds }
$results = Wait-HostStart -Name $Name -Settings $settings -GetAnswer {
    param([string[]] $Apps)
    $uris = [ordered]@{}
    foreach ($app in $Apps) { $uris[$app] = Get-HostRuntimeUri @site -Name $app -Path 'admin/host/status' }
    Get-HostAnswer -Uri $uris @request
}

foreach ($app in $results | Where-Object { -not $_.Started -and $LogFolder }) {
    $log = Join-Path -Path $LogFolder -ChildPath "$($app.Name).log.json"
    if (-not (Test-Path -LiteralPath $log)) { continue }
    $hint = Get-DeploymentLogHint -Json ([string] (Get-Content -Raw -LiteralPath $log))
    if ($hint) { $app.Detail += "; the deployment log says: $($hint -join ' ')" }
}
$ok = Write-StartResult -Title 'Function apps run after the deployment' -Result $results

if ($CheckKeysRefused) {
    # Any app will do, the role is the same for all; a host that runs answers for itself. The body is never written
    $app = $results | Where-Object { $_.Started } | Select-Object -First 1
    if ($app) {
        $uris = @{ $app.Name = Get-HostRuntimeUri @site -Name $app.Name -Path 'admin/host/keys' }
        $code = (Get-HostAnswer -Uri $uris @request)[$app.Name].Code
        if ($code -eq 200) {
            Write-Host "::error::The identity can read the keys of $($app.Name), against ADR 0005"
            $ok = $false
        }
        elseif ($code -in 401, 403) { Write-Host "The keys of $($app.Name) stay closed to this identity: HTTP $code" }
        else { Write-Host "::warning::Whether the keys of $($app.Name) stay closed is unknown: HTTP $code" }
    }
}
# Not exit 1: the step that calls the script would go on, and only $LASTEXITCODE would tell
if (-not $ok) { throw 'The check of the function apps failed; the errors above say why' }
