#Requires -Version 7.2
<#
.SYNOPSIS
    Sends two test ticks through the ingestion gateway in Azure with the owner's token, reads them back through the
    Query API, and follows one of them through Application Insights (AB#66, AB#67, AB#112).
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
    6. posts a body that is no list with the media type of an envelope and expects the same HTTP 400 from the gateway,
       then an envelope with one good tick and expects HTTP 202 with the count 1 (ADR 0026), and the tick as the latest
       price of its instrument in the Query API within a minute. It never sends a bad tick
       in an envelope: that one would reach the dead-letter queue and raise the alert (ADR 0009);
    7. posts the sample tick of contracts/samples/price-tick/v1 with a new event ID, the current time and a new
       trace ID, in the body and in the traceparent header, and expects HTTP 202 and the tick in the Query API too;
    8. asks Application Insights every 20 seconds, for up to 5 minutes, for the telemetry of that trace ID and stops
       when it has the successful request of the ingress in the trace and that of the ingestion with a link to it, so
       the path of a tick can still be followed (ADR 0007). The apps send their telemetry on their own, so one
       can arrive minutes after the other (AB#73). Azure keeps only a sample of the requests while many ticks arrive
       (ADR 0007), so run the script while the live demo is off.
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
$envelopeMediaType = 'application/cloudevents-batch+json'

function Write-Step([string] $Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string] $Text) { Write-Host "    + $Text" -ForegroundColor Green }

function Send-Tick([string] $Body, [hashtable] $Headers = @{}, [string] $ContentType = $mediaType) {
    Invoke-WebRequest -Uri $url -Method Post -Body $Body -ContentType $ContentType -Headers $Headers -SkipHttpErrorCheck
}

# Waits until the Query API gives the tick as the latest price of its instrument. A cold start of the ingestion stores a
# tick within 10 seconds (p99 of NFR-PERF-02); the API can start cold too, so a minute leaves room for both
function Wait-StoredTick([object] $Tick) {
    $deadline = [DateTime]::UtcNow.AddMinutes(1)
    do {
        Start-Sleep -Seconds 2
        # Without an answer, such as during a cold start, ask again
        $latest = Invoke-RestMethod -Uri "$queryUrl/prices/latest" -SkipHttpErrorCheck -StatusCodeVariable status
        if ($status -eq 200 -and (Test-StoredTick -LatestPrices $latest -InstrumentId $Tick.data.instrumentId `
                    -EventTime $Tick.data.eventTimeUtc)) {
            Write-Ok "the Query API gives the tick $($Tick.id): it is stored in Cosmos DB"

            return
        }
    } while ([DateTime]::UtcNow -lt $deadline)

    throw ("The Query API does not give the tick $($Tick.id) within a minute (last answer: HTTP $status). Is the " +
        'live demo running? If not, look for the tick in the dead-letter queue: eng/messages/Get-TickMessage.ps1.')
}

# The sample tick with an ID, a time and a trace of its own
function New-TestTick {
    $tick = $sampleText | ConvertFrom-Json
    $now = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    $tick.id = [Guid]::CreateVersion7().ToString()
    $tick.time = $now
    $tick.traceparent = "00-$([Guid]::NewGuid().ToString('N'))-$([Guid]::NewGuid().ToString('N').Substring(0, 16))-01"
    $tick.data.eventTimeUtc = $now
    $tick
}

Write-Step '1. Gateway and app registration'
$outputs = (Invoke-AzCli @('stack', 'group', 'show', '--name', $stack, '--resource-group', $resourceGroup,
        '--query', 'outputs', '--output', 'json')) -join "`n" | ConvertFrom-Json
$url = $outputs.ticksUrl.value
$queryUrl = $outputs.queryUrl.value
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

Write-Step '6. An envelope'
$noList = Send-Tick -Body '{}' -Headers $authorization -ContentType $envelopeMediaType
if ($noList.StatusCode -ne 400 -or "$($noList.Content)" -notmatch 'does not conform') {
    throw "The gateway answered HTTP $($noList.StatusCode) to an envelope that is no list: $($noList.Content)"
}
Write-Ok 'HTTP 400 from the shape check of the gateway'
$envelopeTick = New-TestTick
$envelope = ConvertTo-Json -InputObject @($envelopeTick) -Depth 5
$envelopeHeaders = $authorization + @{ traceparent = $envelopeTick.traceparent }
$answer = Send-Tick -Body $envelope -Headers $envelopeHeaders -ContentType $envelopeMediaType
if ($answer.StatusCode -ne 202) {
    throw "The gateway answered HTTP $($answer.StatusCode) to an envelope, not 202: $($answer.Content)"
}
# PowerShell gives the content as bytes when it does not take the media type for text
$counts = [System.Text.Encoding]::UTF8.GetString($answer.RawContentStream.ToArray()) | ConvertFrom-Json
if ($counts.accepted -ne 1 -or $counts.rejected -ne 0) {
    throw "The ingress accepted $($counts.accepted) and rejected $($counts.rejected) ticks of an envelope with one."
}
Write-Ok "HTTP 202 for an envelope with the tick $($envelopeTick.id)"
Wait-StoredTick -Tick $envelopeTick

Write-Step '7. A valid tick'
$tick = New-TestTick
$traceId = $tick.traceparent.Split('-')[1]
# The trace context in the header too, as the adapters send it, so the gateway and the ingress join the trace
$headers = $authorization + @{ traceparent = $tick.traceparent }
$response = Send-Tick -Body ($tick | ConvertTo-Json -Depth 5) -Headers $headers
if ($response.StatusCode -ne 202) {
    throw "The gateway answered HTTP $($response.StatusCode), not 202: $($response.Content)"
}
Write-Ok "HTTP 202 for tick $($tick.id), trace $traceId"
Wait-StoredTick -Tick $tick

Write-Step '8. Application Insights'
$extension = "$(Invoke-AzCli @('extension', 'list', '--query', "[?name=='application-insights'].name",
        '--output', 'tsv') | Select-Object -First 1)".Trim()
if (-not $extension) { Invoke-AzCli @('extension', 'add', '--name', 'application-insights') | Out-Null }
# A run of the ingestion names the traces of its messages in _MS.links (infra/README.md, section Telemetry)
$query = "union requests, traces | extend links = tostring(customDimensions['_MS.links'])" +
    " | where operation_Id == '$traceId' or links has '$traceId' or message contains '$($tick.id)'" +
    ' | project timestamp, itemType, role = cloud_RoleName, operation_Id, success, what = coalesce(name, message),' +
    ' links | order by timestamp asc'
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

$rows | Format-Table -Property timestamp, itemType, role, operation_Id, success, what -AutoSize |
    Out-String -Width 200 | Write-Host
if ($telemetry.DeadLettered) { throw "The ingestion dead-lettered the tick $($tick.id)." }
if (-not $telemetry.IngestionRequest) {
    throw "No request of the ingestion links to trace $traceId within 5 minutes. Is the live demo running?"
}
Write-Ok "the request of the ingestion links to trace $traceId"
if (-not $telemetry.IngressRequest) { throw "The request of the ingress is not in trace $traceId within 5 minutes." }
Write-Ok "the request of the ingress is in trace $traceId"
