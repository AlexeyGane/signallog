#Requires -Version 7.2
<#
.SYNOPSIS
    Resets the live demo in the local Cosmos DB emulator: the quotas of the day and the lease (ADR 0024).
.DESCRIPTION
    Deletes the document state of the container demo, which holds the minutes used today and the lease. The next
    status shows full quotas and no running demo; a chain of replay messages that still runs stops at its next slot of
    10 seconds, as it finds no lease. Nothing else changes: prices, bars and the settings of the apps stay.
    The script talks only to the emulator on this machine and refuses any other endpoint, so it cannot reset the demo
    in Azure; there the quotas start again at midnight UTC.
.PARAMETER Endpoint
    The emulator; an address on this machine only.
.EXAMPLE
    pwsh -File eng/local/Reset-LiveDemo.ps1
#>
[CmdletBinding()]
param([Uri] $Endpoint = 'https://localhost:8081/')

$ErrorActionPreference = 'Stop'

if (-not $Endpoint.IsLoopback) {
    throw "Reset-LiveDemo.ps1 resets the emulator on this machine only, not $Endpoint."
}

# [ms-cosmos-emulator]: https://learn.microsoft.com/azure/cosmos-db/emulator
# The well-known key of the emulator, the same on every machine [ms-cosmos-emulator]
$cosmosKey = 'C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw=='
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Cosmos.psm1') -Force

# The container demo is keyed by ID, and its one document is state (DemoStateDocument.cs)
$deleted = Remove-CosmosDocument -Endpoint $Endpoint -Key $cosmosKey -Database 'signallog' -Container 'demo' `
    -Id 'state' -PartitionKey 'state'
if ($deleted) {
    Write-Host 'The live demo is reset: full quotas for today and no lease.' -ForegroundColor Green
}
else {
    Write-Host 'Nothing to reset: the emulator has no state of the live demo.' -ForegroundColor DarkGray
}
