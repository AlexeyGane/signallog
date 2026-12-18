#Requires -Version 7.2
<#
.SYNOPSIS
    Loads contracts/reference into the reference containers of an environment (ADR 0025).
.DESCRIPTION
    Run by iac.yml after the template, signed in with the Azure CLI as the deploy identity, which has Cosmos DB Built-in
    Data Contributor on the reference containers only. Reads the account endpoint and the database from the outputs
    of the deployment stack, gets a Microsoft Entra token for the account and makes each reference container a copy of
    its folder: every file upserted, every document that no file holds deleted.
.PARAMETER Environment
    The environment, prod by default.
.EXAMPLE
    pwsh -File eng/azure/Import-ReferenceData.ps1
#>
[CmdletBinding()]
param(
    [ValidateSet('dev', 'prod')] [string] $Environment = 'prod'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$local = Join-Path -Path (Join-Path -Path $root -ChildPath 'eng') -ChildPath 'local'
Import-Module -Name (Join-Path -Path $local -ChildPath 'SignalLog.Cosmos.psm1') -Force

$resourceGroup = "rg-signallog-$Environment"
$stack = "stack-signallog-$Environment"
$endpoint = az stack group show --name $stack --resource-group $resourceGroup `
    --query 'outputs.cosmosEndpoint.value' --output tsv
if ($LASTEXITCODE -ne 0 -or -not $endpoint) { throw "The stack $stack has no output cosmosEndpoint." }
$database = az stack group show --name $stack --resource-group $resourceGroup `
    --query 'outputs.cosmosDatabaseName.value' --output tsv
if ($LASTEXITCODE -ne 0 -or -not $database) { throw "The stack $stack has no output cosmosDatabaseName." }

# The data plane of every Cosmos DB account takes a token for the resource https://cosmos.azure.com. The endpoint of
# the account is no resource of Microsoft Entra: its form https://<account>.documents.azure.com:443/ ends in the port,
# which no service principal names, so a token for it fails with AADSTS500011
$token = az account get-access-token --resource 'https://cosmos.azure.com' --query accessToken --output tsv
if ($LASTEXITCODE -ne 0 -or -not $token) { throw "No Microsoft Entra token for $endpoint." }

$folder = Join-Path -Path (Join-Path -Path $root -ChildPath 'contracts') -ChildPath 'reference'
Write-Host "Reference data from contracts/reference into $database at $endpoint"
# A new data-plane role can take a few minutes to apply after the deployment that creates it: retry an HTTP 403
$attempts = 10
for ($attempt = 1; ; $attempt++) {
    try {
        Sync-CosmosReferenceData -Endpoint $endpoint -AccessToken $token -Database $database -Folder $folder |
            ForEach-Object { Write-Host "    $_" }
        break
    }
    catch {
        if ($attempt -ge $attempts -or $_.Exception.Message -notmatch 'answered 403') { throw }
        Write-Host "    ! HTTP 403, the role may not apply yet; attempt $attempt of $attempts, again in 30 seconds"
        Start-Sleep -Seconds 30
    }
}
