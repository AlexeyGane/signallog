#Requires -Version 7.2
<#
.SYNOPSIS
    Writes the token of the owner and a new event for eng/azure/gateway.http to eng/azure/.env (AB#69).
.DESCRIPTION
    Run by the owner, signed in with the Azure CLI, before sending the requests of gateway.http from Visual Studio
    or from REST Client of Visual Studio Code. The file .env is ignored by Git, so the token never reaches the
    repository; it expires after about an hour, then run the script again. The script writes:
    - TICKS_URL: the URL of the operation POST /v1/ticks of the gateway, from the deployment stack;
    - GATEWAY_TOKEN: a token for api://<client ID>/user_impersonation of SignalLog Ingestion API, as
      Send-TestTick.ps1 gets it;
    - EVENT_ID, EVENT_TIME and TRACEPARENT: a new UUID version 7, its time and a new trace context, which the
      schema of PriceTick v1 requires and an .http file can't generate. Run the script again for the next event.
.PARAMETER Environment
    The environment, prod by default.
.EXAMPLE
    pwsh -File eng/azure/Update-GatewayToken.ps1
#>
[CmdletBinding()]
param(
    [ValidateSet('dev', 'prod')] [string] $Environment = 'prod'
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Azure.psm1') -Force

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$outputs = (Invoke-AzCli @('stack', 'group', 'show', '--name', "stack-signallog-$Environment", '--resource-group',
        "rg-signallog-$Environment", '--query', 'outputs', '--output', 'json')) -join "`n" | ConvertFrom-Json
$url = $outputs.ticksUrl.value
$parameterFile = Join-Path -Path (Join-Path -Path (Join-Path -Path $root -ChildPath 'infra') -ChildPath 'environment') `
    -ChildPath "$Environment.bicepparam"
$clientId = [regex]::Match((Get-Content -Raw -LiteralPath $parameterFile),
    "param ingestionApiClientId = '([^']+)'").Groups[1].Value
$token = "$(Invoke-AzCli @('account', 'get-access-token', '--scope', "api://$clientId/user_impersonation",
        '--query', 'accessToken', '--output', 'tsv') | Select-Object -First 1)".Trim()

# The time in the ID and in the event must be the same instant (contracts/schemas/price-tick/v1.json)
$now = [DateTimeOffset]::UtcNow
$traceId = [Guid]::NewGuid().ToString('N')
$spanId = [Guid]::NewGuid().ToString('N').Substring(0, 16)
$lines = @(
    '# Written by eng/azure/Update-GatewayToken.ps1; ignored by Git. The token expires after about an hour.'
    "TICKS_URL=$url"
    "GATEWAY_TOKEN=$token"
    "EVENT_ID=$([Guid]::CreateVersion7($now).ToString())"
    "EVENT_TIME=$($now.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ'))"
    "TRACEPARENT=00-$traceId-$spanId-01"
)
$envFile = Join-Path -Path $PSScriptRoot -ChildPath '.env'
Set-Content -LiteralPath $envFile -Value $lines -Encoding utf8NoBOM
Write-Host "Wrote $envFile for POST $url, trace $traceId" -ForegroundColor Green
