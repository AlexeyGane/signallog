#Requires -Version 7.2
<#
.SYNOPSIS
    Sends one tick through the ingestion gateway in Azure with the owner's token and follows it into Cosmos DB
    through Application Insights (AB#66, AB#67).
.DESCRIPTION
    Run by the owner, signed in with the Azure CLI, after Initialize-IngestionApi.ps1 gave the owner the app role
    Prices.Publish. The script:
    1. reads the URL of the operation POST /v1/ticks of the gateway from the deployment stack and the client ID of
       SignalLog Ingestion API from infra/environment/<env>.bicepparam;
    2. checks that the ingress itself refuses a call that doesn't come from API Management (ADR 0005);
    3. checks that the gateway answers HTTP 401 without a token (ADR 0010);
    4. gets a token for api://<client ID>/user_impersonation, which the Azure CLI may request without consent;
    5. posts a tick without its source and expects HTTP 400 from the gateway, whose schema check names the body as
       not conforming;
    6. posts the sample tick of contracts/samples/price-tick/v1 with a new event ID, the current time and a new
       trace ID, in the body and in the traceparent header, and expects HTTP 202;
    7. asks Application Insights every 20 seconds, for up to 5 minutes, for the telemetry of that trace ID and stops
       when the successful requests of the ingress and the ingestion are in the trace, or when the ingestion logged
       that it dead-lettered the tick. The apps send their telemetry on their own, so one can arrive minutes after
       the other (AB#73). Azure keeps only a sample of the requests while many ticks arrive (ADR 0007), so run the
       script while the live demo is off.
    The query uses the Azure CLI extension application-insights; the script adds it when it is missing.
.PARAMETER Environment
    The environment, prod by default.
.EXAMPLE
    pwsh -File eng/azure/Send-TestTick.ps1
#>
[CmdletBinding()]
param(
    [ValidateSet('dev', 'prod')] [string] $Environment = 'prod'
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Azure.psm1') -Force

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$resourceGroup = "rg-signallog-$Environment"
$stack = "stack-signallog-$Environment"
$mediaType = 'application/cloudevents+json'

function Write-Step([string] $Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string] $Text) { Write-Host "    + $Text" -ForegroundColor Green }

function Send-Tick([string] $Body, [hashtable] $Headers = @{}) {
    Invoke-WebRequest -Uri $url -Method Post -Body $Body -ContentType $mediaType -Headers $Headers -SkipHttpErrorCheck
}

Write-Step '1. Gateway and app registration'
$outputs = (Invoke-AzCli @('stack', 'group', 'show', '--name', $stack, '--resource-group', $resourceGroup,
        '--query', 'outputs', '--output', 'json')) -join "`n" | ConvertFrom-Json
$url = $outputs.ticksUrl.value
$ingressHost = $outputs.ingressHostName.value
$insightsId = $outputs.insightsId.value
$parameterFile = Join-Path -Path (Join-Path -Path (Join-Path -Path $root -ChildPath 'infra') -ChildPath 'environment') `
    -ChildPath "$Environment.bicepparam"
$parameterText = Get-Content -Raw -LiteralPath $parameterFile
$clientId = [regex]::Match($parameterText, "param ingestionApiClientId = '([^']+)'").Groups[1].Value
Write-Ok "POST $url, audience api://$clientId"

Write-Step '2. The ingress refuses a direct call'
# host.json sets no route prefix, so the route is the whole path (IngressRoutes.TicksV1)
$direct = Invoke-WebRequest -Uri "https://$ingressHost/v1/ticks" -Method Post -Body '{}' -ContentType $mediaType `
    -SkipHttpErrorCheck
if ($direct.StatusCode -ne 401) { throw "Without a token the ingress answered HTTP $($direct.StatusCode), not 401." }
Write-Ok 'HTTP 401 from the ingress'

Write-Step '3. The gateway without a token'
$anonymous = Send-Tick -Body '{}'
if ($anonymous.StatusCode -ne 401) {
    throw "Without a token the gateway answered HTTP $($anonymous.StatusCode), not 401: $($anonymous.Content)"
}
Write-Ok 'HTTP 401 from the gateway'

Write-Step '4. The owner''s token'
$token = "$(Invoke-AzCli @('account', 'get-access-token', '--scope', "api://$clientId/user_impersonation",
        '--query', 'accessToken', '--output', 'tsv') | Select-Object -First 1)".Trim()
$authorization = @{ Authorization = "Bearer $token" }
Write-Ok 'token for SignalLog Ingestion API'

$sample = Join-Path -Path (Join-Path -Path (Join-Path -Path (Join-Path -Path $root -ChildPath 'contracts') `
                -ChildPath 'samples') -ChildPath 'price-tick') -ChildPath 'v1'
$sampleText = Get-Content -Raw -LiteralPath (Join-Path -Path $sample -ChildPath 'valid-ttf-last.json')

Write-Step '5. A tick without its source'
$invalid = $sampleText | ConvertFrom-Json
$invalid.PSObject.Properties.Remove('source')
$refused = Send-Tick -Body ($invalid | ConvertTo-Json -Depth 5) -Headers $authorization
if ($refused.StatusCode -eq 401) {
    throw 'The gateway refused the token: a token from before the owner got Prices.Publish has no role. ' +
        'Wait until the Azure CLI renews it (about an hour), or sign in again, and run this script again.'
}
# validate-content answers with "Body of the request does not conform to the definition ..."; the ingress, which
# checks the schema too, never uses these words
if ($refused.StatusCode -ne 400 -or "$($refused.Content)" -notmatch 'does not conform') {
    throw "The gateway answered HTTP $($refused.StatusCode) to a tick without its source: $($refused.Content)"
}
Write-Ok 'HTTP 400 from the schema check of the gateway'

Write-Step '6. A valid tick'
$tick = $sampleText | ConvertFrom-Json
$now = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$traceId = [Guid]::NewGuid().ToString('N')
$tick.id = [Guid]::CreateVersion7().ToString()
$tick.time = $now
$tick.traceparent = "00-$traceId-$([Guid]::NewGuid().ToString('N').Substring(0, 16))-01"
$tick.data.eventTimeUtc = $now
# The trace context in the header too, as the adapters send it, so the gateway and the ingress join the trace
$headers = $authorization + @{ traceparent = $tick.traceparent }
$response = Send-Tick -Body ($tick | ConvertTo-Json -Depth 5) -Headers $headers
if ($response.StatusCode -ne 202) {
    throw "The gateway answered HTTP $($response.StatusCode), not 202: $($response.Content)"
}
Write-Ok "HTTP 202 for tick $($tick.id), trace $traceId"

Write-Step '7. Application Insights'
$extension = "$(Invoke-AzCli @('extension', 'list', '--query', "[?name=='application-insights'].name",
        '--output', 'tsv') | Select-Object -First 1)".Trim()
if (-not $extension) { Invoke-AzCli @('extension', 'add', '--name', 'application-insights') | Out-Null }
$query = "union requests, dependencies, traces | where operation_Id == '$traceId' or message contains '$($tick.id)'" +
    ' | project timestamp, itemType, role = cloud_RoleName, operation_Id, success, what = coalesce(name, message)' +
    ' | order by timestamp asc'
$deadline = [DateTime]::UtcNow.AddMinutes(5)
$rows = @()
do {
    Start-Sleep -Seconds 20
    $result = (Invoke-AzCli @('monitor', 'app-insights', 'query', '--ids', $insightsId, '--analytics-query', $query,
            '--output', 'json')) -join "`n" | ConvertFrom-Json
    $columns = @($result.tables[0].columns.name)
    $rows = @($result.tables[0].rows | ForEach-Object {
            $row = $_
            $item = [ordered]@{}
            for ($i = 0; $i -lt $columns.Count; $i++) { $item[$columns[$i]] = $row[$i] }
            [pscustomobject]$item
        })
    $telemetry = Test-TickTelemetry -Rows $rows -TickId $tick.id -TraceId $traceId
    Write-Host "    . $($rows.Count) item(s) so far" -ForegroundColor DarkGray
} while (-not $telemetry.Complete -and -not $telemetry.DeadLettered -and [DateTime]::UtcNow -lt $deadline)

$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
if ($telemetry.DeadLettered) { throw "The ingestion dead-lettered the tick $($tick.id)." }
if (-not $telemetry.Stored) {
    throw "No successful request of the ingestion is in trace $traceId within 5 minutes. Is the live demo running?"
}
Write-Ok "stored in Cosmos DB in trace $traceId"
if (-not $telemetry.IngressRequest) { throw "The request of the ingress is not in trace $traceId within 5 minutes." }
Write-Ok "the request of the ingress is in trace $traceId too"
