#Requires -Version 7.2
<#
.SYNOPSIS
    Creates or updates the app registration SignalLog Query and prints its client ID.
.DESCRIPTION
    Run by the owner of the directory, signed in with the Azure CLI (az login --tenant <directory>). App Service
    authentication on the function app of the Query API accepts only Microsoft Entra access tokens for this
    registration, and only from the identity of API Management (ADR 0005, ADR 0024); visitors of the web UI call the
    gateway without a token. infra/environment/prod.bicepparam names its client ID in queryClientId. A deployment
    stack cannot create an app registration: Microsoft Graph is outside Azure Resource Manager, so the owner runs this
    script once and again only when the registration changes. Safe to run again.
.EXAMPLE
    pwsh -File eng/azure/Initialize-QueryApplication.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Azure.psm1') -Force

$account = Get-AzureAccount
Write-Host ''
Write-Host '==> App registration SignalLog Query' -ForegroundColor Cyan
Write-Host "    directory $($account.TenantId), user $($account.UserName)"
$clientId = Set-ApiApplication -DisplayName 'SignalLog Query'
Write-Host "    + client ID $clientId (Application ID URI api://$clientId)" -ForegroundColor Green
Write-Host "    + scope api://$clientId/user_impersonation, preauthorized for the Azure CLI" -ForegroundColor Green
Write-Host ''
Write-Host "Put the client ID into infra/environment/prod.bicepparam: param queryClientId = '$clientId'"
