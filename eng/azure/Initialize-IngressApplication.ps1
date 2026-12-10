#Requires -Version 7.2
<#
.SYNOPSIS
    Creates or updates the app registration SignalLog Ingress and prints its client ID.
.DESCRIPTION
    Run by the owner of the directory, signed in with the Azure CLI (az login --tenant <directory>). App Service
    authentication on the ingress accepts only Microsoft Entra access tokens for this registration (ADR 0005
    revision 1); infra/environment/prod.bicepparam names its client ID in ingressClientId. A deployment stack cannot
    create an app registration: Microsoft Graph is outside Azure Resource Manager, so the owner runs this script once
    and again only when the registration changes. Safe to run again.
    The owner gets a token for the ingress with:
        az account get-access-token --scope api://<client ID>/user_impersonation
.EXAMPLE
    pwsh -File eng/azure/Initialize-IngressApplication.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Azure.psm1') -Force

$account = Get-AzureAccount
Write-Host ''
Write-Host '==> App registration SignalLog Ingress' -ForegroundColor Cyan
Write-Host "    directory $($account.TenantId), user $($account.UserName)"
$clientId = Set-ApiApplication -DisplayName 'SignalLog Ingress'
Write-Host "    + client ID $clientId (Application ID URI api://$clientId)" -ForegroundColor Green
Write-Host "    + scope api://$clientId/user_impersonation, preauthorized for the Azure CLI" -ForegroundColor Green
