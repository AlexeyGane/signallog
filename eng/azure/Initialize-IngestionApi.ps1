#Requires -Version 7.2
<#
.SYNOPSIS
    Creates or updates the app registration SignalLog Ingestion API with its app role Prices.Publish, and gives the
    role to the owner and to the identity of the adapters.
.DESCRIPTION
    Run by the owner of the directory, signed in with the Azure CLI (az login --tenant <directory>). API Management
    accepts a tick only with a Microsoft Entra token for this registration that carries the app role Prices.Publish
    (ADR 0005, ADR 0010); infra/environment/prod.bicepparam names its client ID in ingestionApiClientId. A deployment
    stack cannot create an app registration or an app role assignment: Microsoft Graph is outside Azure Resource
    Manager. Safe to run again. Run it:
    1. before the first deployment of the gateway, for the client ID, and to give the role to the owner, so
       Send-TestTick.ps1 can post a tick through the gateway;
    2. after that deployment, to give the role to the system-assigned identity of the adapter function app, which
       exists only then; and again whenever the app is created anew, since a new app has a new identity.
    The owner gets a token for the API with:
        az account get-access-token --scope api://<client ID>/user_impersonation
    A token issued before the owner got the role doesn't carry it; the Azure CLI keeps a token for about an hour.
.PARAMETER Environment
    The environment whose adapter function app gets the role, prod by default.
.EXAMPLE
    pwsh -File eng/azure/Initialize-IngestionApi.ps1
#>
[CmdletBinding()]
param(
    [ValidateSet('dev', 'prod')] [string] $Environment = 'prod'
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Azure.psm1') -Force

$role = 'Prices.Publish'
$resourceGroup = "rg-signallog-$Environment"

function Write-Step([string] $Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string] $Text) { Write-Host "    + $Text" -ForegroundColor Green }
function Write-Skip([string] $Text) { Write-Host "    = $Text" -ForegroundColor DarkGray }

$account = Get-AzureAccount
Write-Step 'App registration SignalLog Ingestion API'
Write-Host "    directory $($account.TenantId), user $($account.UserName)"
$clientId = Set-ApiApplication -DisplayName 'SignalLog Ingestion API' -AppRole $role `
    -AppRoleDescription 'Publish price ticks to SignalLog through the ingestion gateway.'
Write-Ok "client ID $clientId (Application ID URI api://$clientId), app role $role"
Write-Ok "scope api://$clientId/user_impersonation, preauthorized for the Azure CLI"

Write-Step "App role $role"
$userId = "$(Invoke-AzCli @('ad', 'signed-in-user', 'show', '--query', 'id', '--output', 'tsv') |
    Select-Object -First 1)".Trim()
if (Add-AppRoleAssignment -ApiClientId $clientId -AppRole $role -PrincipalId $userId) {
    Write-Ok "$($account.UserName): added; a new Azure CLI token carries it"
}
else { Write-Skip "$($account.UserName): has it" }

$query = "[?starts_with(name, 'func-signallog-adapters-')].{name: name, principalId: identity.principalId}"
$json = (Invoke-AzCli @('functionapp', 'list', '--resource-group', $resourceGroup, '--query', $query,
        '--output', 'json')) -join "`n"
$adapters = @(if ($json.Trim()) { $json | ConvertFrom-Json })
if (-not $adapters) {
    Write-Skip "no adapter function app in $resourceGroup yet: run this script again after the deployment"
}
foreach ($app in $adapters) {
    if (Add-AppRoleAssignment -ApiClientId $clientId -AppRole $role -PrincipalId $app.principalId) {
        Write-Ok "$($app.name): added"
    }
    else { Write-Skip "$($app.name): has it" }
}

Write-Host ''
Write-Host "ingestionApiClientId = '$clientId'" -ForegroundColor Green
