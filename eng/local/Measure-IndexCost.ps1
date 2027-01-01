#Requires -Version 7.2
<#
.SYNOPSIS
    Measures in the Cosmos DB emulator what the index of price-ticks costs a read of the bars and a write (AB#119).
.DESCRIPTION
    Goal: find out whether the missing index on the partition key /pk makes the chart expensive, and which index to
    take. The question is the price of a month without ticks: does it grow when other contracts get more ticks?

    Course, for each index in turn: create a container, store the ticks of one month of one contract and a few ticks
    of other contracts, read; store many more ticks of the other contracts, read again; delete the container. Every
    index gets the same ticks. The last part changes the index of a filled container, as a deployment does.

    The indexes:
    Today      /instrumentId, /priceType, /eventTimeUtc: what prod had until AB#119
    Pk         the same and /pk
    PkOnly     Pk without /instrumentId, which no query of SignalLog filters on
    Composite  PkOnly and a composite index on pk, priceType, eventTimeUtc; its query names all three in ORDER BY

    What changes: only the database signallog-index-cost, which the script creates and deletes, also after an error or
    Ctrl+C. What stays: the database signallog with the data of the local app, and everything in Azure. The script
    refuses an endpoint that is not on this machine.

    Do not run it together with the local check of AB#115 (eng/load) or the AppHost: they share the emulator, so this
    script would spoil their times. It stops at the start when the function apps or k6 run.

    Request units of the emulator are those of Azure as documented [ms-cosmos-plan-costs]; its times are not. So the
    script compares request units and says nothing about seconds on prod. The emulator keeps to the 1,000 RU/s of a
    container, so the about 650,000 RU of the writes take at least 11 minutes: 4 indexes, 23,200 ticks, 7 RU each.
    [ms-cosmos-plan-costs]: https://learn.microsoft.com/azure/cosmos-db/plan-manage-costs

    Likely errors: "does not answer" means that the emulator is not running. HTTP 503 at the creation of a container
    means that the emulator has no partitions left: delete databases that nobody needs in the Data Explorer.
.PARAMETER Endpoint
    The emulator; an address on this machine only.
.PARAMETER ChartTicks
    Ticks of the contract of the chart, all in one month. The live contract had 3,187 on prod on 2027-01-01.
.PARAMETER FewTicks
    Ticks of other contracts at the first reading.
.PARAMETER ManyTicks
    Ticks of other contracts at the second reading. Prod had at least 22,000 ticks on 2027-01-01 (an estimate).
.PARAMETER OutputFolder
    Where the results are written, as Markdown and as JSON.
.EXAMPLE
    ./eng/local/Measure-IndexCost.ps1
#>
[CmdletBinding()]
param(
    [Uri] $Endpoint = 'https://localhost:8081/',
    [ValidateRange(400, 10000)] [int] $ChartTicks = 3200,
    [ValidateRange(100, 100000)] [int] $FewTicks = 4000,
    [ValidateRange(200, 200000)] [int] $ManyTicks = 20000,
    [string] $OutputFolder = [System.IO.Path]::GetTempPath()
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not $Endpoint.IsLoopback) {
    throw "Measure-IndexCost.ps1 measures the emulator on this machine only, not $Endpoint."
}
if ($ManyTicks -le $FewTicks) { throw '-ManyTicks must be more than -FewTicks: the script compares the two.' }

# [ms-cosmos-emulator]: https://learn.microsoft.com/azure/cosmos-db/emulator
# The well-known key of the emulator, the same on every machine [ms-cosmos-emulator]
$cosmosKey = 'C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw=='
$databaseId = 'signallog-index-cost'
$invariant = [System.Globalization.CultureInfo]::InvariantCulture

# The throughput of prod. Below 10,000 RU/s a new container has one physical partition, as a scan must see all ticks
$throughput = 1000
# The most operations of a transactional batch, as ITickStore.MaxGroupSize
$batchSize = 100
# As CosmosPriceStore.TicksPerPage
$ticksPerPage = 1000
# A chart reads the month of the newest price and up to three older ones (PriceQueries.MonthsKept is 4)
$emptyMonths = @('2026-12', '2026-11', '2026-10')
# 5 ticks per second for two instruments on prod: 2.5 per second for one
$tickInterval = [TimeSpan]::FromMilliseconds(400)
# A read for new bars only covers the running bar and the one before
$newBars = [TimeSpan]::FromMinutes(2)
# Single writes to average: prod stores almost every tick alone at 5 ticks per second (ADR 0026)
$singleWrites = 20
# Request units of the same query on the same data are always the same, so 1 % only forgives rounding
$tolerance = 1.01
$transformationLimit = [TimeSpan]::FromMinutes(10)

$chartInstrument = 'NDEX.TFM.2027-02'
$chartMonth = '2027-01'
# Partitions of other contracts and months, which the chart never reads
$otherPartitions = @(
    'NDEX.TFM.2027-01|2026-12', 'IFEU.BRN.2027-02|2026-12', 'NDEX.TFM.2027-01|2026-11'
    'IFEU.BRN.2027-01|2026-11', 'IFEU.BRN.2027-03|2027-01'
)
$writePartition = 'IFEU.BRN.2027-04|2027-01'

# The text of CosmosPriceStore.TicksQuery; SignalLog.IndexCost.Tests.ps1 fails when the two differ
$select = 'SELECT c.id, c.price, c.currency, c.unit, c.eventTimeUtc, c.sourceKind FROM c'
$storeQuery = @{
    Where = ' WHERE c.priceType = @priceType'
    Order = ' ORDER BY c.eventTimeUtc DESC'
}
# A composite index serves a filter with ORDER BY only when ORDER BY names the filtered paths first
# [ms-cosmos-index-policy]: https://learn.microsoft.com/azure/cosmos-db/index-policy
$compositeQuery = @{
    Where = ' WHERE c.pk = @pk AND c.priceType = @priceType'
    Order = ' ORDER BY c.pk DESC, c.priceType DESC, c.eventTimeUtc DESC'
}

$variants = @(
    @{ Name = 'Today'; Paths = @('/instrumentId/?', '/priceType/?', '/eventTimeUtc/?'); Query = $storeQuery }
    @{ Name = 'Pk'; Paths = @('/pk/?', '/instrumentId/?', '/priceType/?', '/eventTimeUtc/?'); Query = $storeQuery }
    @{ Name = 'PkOnly'; Paths = @('/pk/?', '/priceType/?', '/eventTimeUtc/?'); Query = $storeQuery }
    @{
        Name = 'Composite'; Paths = @('/pk/?', '/priceType/?', '/eventTimeUtc/?'); Query = $compositeQuery
        Composite = @('/pk', '/priceType', '/eventTimeUtc')
    }
)

function Write-Step([string] $Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Note([string] $Text) { Write-Host "    . $Text" -ForegroundColor DarkGray }
function Format-Number([double] $Value) { return $Value.ToString('#,##0.0#', $invariant) }

function Assert-EmulatorIsFree {
    # The ports of the function apps (eng/local/README.md): ingress, adapters, ingestion, api
    $appPorts = 7071, 7072, 7073, 7074
    $listeners = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
    $busy = @($listeners.Port | Where-Object { $_ -in $appPorts } | Sort-Object -Unique)
    if ($busy) {
        throw "The function apps run (ports $($busy -join ', ')). Stop the AppHost, and wait for the local check of " +
            'AB#115 to end: both use this emulator.'
    }
    if (Get-Process -Name 'k6' -ErrorAction SilentlyContinue) {
        throw 'k6 runs: wait until the local check of AB#115 has ended, because both use this emulator.'
    }
}

function Invoke-Emulator {
    <# One request to the emulator; repeats it after HTTP 429 and throws on any other error but the accepted ones. #>
    param(
        [Parameter(Mandatory)] [string] $Method,
        [Parameter(Mandatory)] [string] $ResourceType,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $ResourceLink,
        [Parameter(Mandatory)] [string] $Path,
        [object] $Body,
        [hashtable] $Headers = @{},
        [string] $ContentType = 'application/json; charset=utf-8',
        [int[]] $Accept = @()
    )

    $request = @{
        Endpoint = $Endpoint; Key = $cosmosKey; Method = $Method; ResourceType = $ResourceType
        ResourceLink = $ResourceLink; Path = $Path; Headers = $Headers; ContentType = $ContentType
    }
    if ($null -ne $Body) { $request.Body = $Body }
    # More than five minutes of HTTP 429 in a row is an error and not a busy moment
    $deadline = [DateTime]::UtcNow.AddMinutes(5)
    while ($true) {
        # In the scope of the module, which does not export the function. The branch of AB#115 changes that file
        $response = & $cosmosModule { param($Request) Send-CosmosRequest @Request } $request
        if ($response.StatusCode -ne 429 -or [DateTime]::UtcNow -gt $deadline) { break }
        $wait = @($response.Headers['x-ms-retry-after-ms'])[0]
        Start-Sleep -Milliseconds ($wait ? [int][double]::Parse($wait, $invariant) : 100)
    }
    if ($response.StatusCode -ge 400 -and $response.StatusCode -notin $Accept) {
        throw "The emulator answered HTTP $($response.StatusCode) to $Method $Path`: $($response.Content)"
    }

    return $response
}

function Get-RequestCharge([object] $Response) {
    $charge = @($Response.Headers['x-ms-request-charge'])[0]
    if (-not $charge) { throw 'The emulator sent no request charge, so there is nothing to measure.' }

    return [double]::Parse($charge, $invariant)
}

function Get-PartitionHeader([string] $PartitionKey) {
    return @{ 'x-ms-documentdb-partitionkey' = ConvertTo-Json -InputObject @($PartitionKey) -Compress }
}

function Get-IndexingPolicy([hashtable] $Variant) {
    $policy = [ordered] @{
        indexingMode  = 'consistent'
        automatic     = $true
        includedPaths = @($Variant.Paths | ForEach-Object { @{ path = $_ } })
        excludedPaths = @(@{ path = '/*' })
    }
    if ($Variant.ContainsKey('Composite')) {
        $policy.compositeIndexes = @(, @($Variant.Composite | ForEach-Object { @{ path = $_; order = 'ascending' } }))
    }

    return $policy
}

function Get-ContainerBody([hashtable] $Variant, [string] $Id) {
    return [ordered] @{
        id             = $Id
        partitionKey   = [ordered] @{ paths = @('/pk'); kind = 'Hash'; version = 2 }
        # 90 days, as price-ticks
        defaultTtl     = 7776000
        indexingPolicy = Get-IndexingPolicy -Variant $Variant
    }
}

function New-TickJson([string] $PartitionKey, [int] $Index, [System.Random] $Random) {
    # A document as PriceTickDocument writes it, with the same fields and lengths; the size decides the request units
    $instrument, $month = $PartitionKey.Split('|')
    $first = [DateTime]::ParseExact("$month-02", 'yyyy-MM-dd', $invariant)
    $time = $first.Add($tickInterval * $Index).ToString("yyyy-MM-ddTHH:mm:ss.fff'Z'", $invariant)
    $bytes = [byte[]]::new(16)
    $Random.NextBytes($bytes)
    $id = [Guid]::new($bytes).ToString()
    $hash = [byte[]]::new(32)
    $Random.NextBytes($hash)
    $envelope = [Convert]::ToHexString($hash).ToLowerInvariant()
    $price = (30 + ($Random.Next(0, 400) * 0.005)).ToString('0.000', $invariant)

    return '{"id":"' + $id + '","pk":"' + $PartitionKey + '","instrumentId":"' + $instrument + '","price":' + $price +
        ',"currency":"EUR","unit":"MWh","priceType":"LAST","eventTimeUtc":"' + $time +
        '","sourceKind":"REPLAY","source":"/adapters/replay","time":"' + $time +
        '","traceParent":"00-' + $envelope.Substring(0, 32) + '-' + $envelope.Substring(32, 16) +
        '-01","envelopeId":"' + $envelope + '"}'
}

function New-Batch([string] $PartitionKey, [int] $FirstIndex, [int] $Count, [System.Random] $Random) {
    <# The bodies of the transactional batches that store the ticks of one partition. #>
    for ($start = 0; $start -lt $Count; $start += $batchSize) {
        $size = [Math]::Min($batchSize, $Count - $start)
        $operations = for ($i = 0; $i -lt $size; $i++) {
            $tick = New-TickJson -PartitionKey $PartitionKey -Index ($FirstIndex + $start + $i) -Random $Random
            '{"operationType":"Create","resourceBody":' + $tick + '}'
        }
        [pscustomobject]@{ PartitionKey = $PartitionKey; Count = $size; Body = '[' + ($operations -join ',') + ']' }
    }
}

function Add-Batch([string] $Link, [object[]] $Batches) {
    <# Stores the batches; returns the request units of all of them. #>
    $charge = 0.0
    foreach ($batch in $Batches) {
        $headers = Get-PartitionHeader -PartitionKey $batch.PartitionKey
        # The headers of a transactional batch, as the SDKs of Azure Cosmos DB send them [cosmos-sdk-python-base]:
        # https://github.com/Azure/azure-sdk-for-python/blob/main/sdk/cosmos/azure-cosmos/azure/cosmos/_base.py
        $headers['x-ms-cosmos-is-batch-request'] = 'True'
        $headers['x-ms-cosmos-batch-atomic'] = 'True'
        $headers['x-ms-cosmos-batch-continue-on-error'] = 'False'
        $response = Invoke-Emulator -Method 'POST' -ResourceType 'docs' -ResourceLink $Link -Path "$Link/docs" `
            -Body $batch.Body -Headers $headers
        # A batch that failed can answer HTTP 207, with the reason in the operations
        $failed = @(($response.Content | ConvertFrom-Json) | Where-Object { $_.statusCode -ge 300 })
        if ($failed) { throw "The emulator refused a batch: HTTP $($failed[0].statusCode) for an operation." }
        $charge += Get-RequestCharge -Response $response
    }

    return $charge
}

function Read-Tick {
    <# All ticks of one partition, newest first, page by page: the number of ticks and the request units. #>
    param(
        [Parameter(Mandatory)] [string] $Link,
        [Parameter(Mandatory)] [hashtable] $Query,
        [Parameter(Mandatory)] [string] $PartitionKey,
        [string] $OldestTime
    )

    $text = $select + $Query.Where + ($OldestTime ? ' AND c.eventTimeUtc >= @oldestTime' : '') + $Query.Order
    $parameters = @(@{ name = '@priceType'; value = 'LAST' })
    if ($Query.Where.Contains('@pk')) { $parameters += @{ name = '@pk'; value = $PartitionKey } }
    if ($OldestTime) { $parameters += @{ name = '@oldestTime'; value = $OldestTime } }

    $charge = 0.0
    $count = 0
    $continuation = $null
    $index = $null
    do {
        $headers = Get-PartitionHeader -PartitionKey $PartitionKey
        $headers['x-ms-documentdb-isquery'] = 'True'
        $headers['x-ms-max-item-count'] = [string] $ticksPerPage
        $headers['x-ms-cosmos-populateindexmetrics'] = 'True'
        if ($continuation) { $headers['x-ms-continuation'] = $continuation }
        $response = Invoke-Emulator -Method 'POST' -ResourceType 'docs' -ResourceLink $Link -Path "$Link/docs" `
            -Body @{ query = $text; parameters = $parameters } -Headers $headers -ContentType 'application/query+json'
        $charge += Get-RequestCharge -Response $response
        $count += @(($response.Content | ConvertFrom-Json).Documents).Count
        if (-not $index) { $index = @($response.Headers['x-ms-cosmos-index-utilization'])[0] }
        $continuation = @($response.Headers['x-ms-continuation'])[0]
    } while ($continuation)

    return [pscustomobject]@{ Count = $count; Charge = $charge; Index = $index }
}

function ConvertFrom-IndexMetric([string] $Text) {
    # Base64 in the answers of the service; kept as it is when the emulator writes it in another way
    if (-not $Text) { return $null }
    try { return [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Text)) }
    catch [FormatException] { return $Text }
}

function Measure-Read([string] $Link, [hashtable] $Query) {
    <# The reads of a chart: the month with its ticks, the months without, and only the newest bars. #>
    $partition = "$chartInstrument|$chartMonth"
    $month = Read-Tick -Link $Link -Query $Query -PartitionKey $partition
    if ($month.Count -ne $ChartTicks) { throw "Read $($month.Count) ticks of the chart instead of $ChartTicks." }

    $empty = foreach ($name in $emptyMonths) {
        $read = Read-Tick -Link $Link -Query $Query -PartitionKey "$chartInstrument|$name"
        if ($read.Count -ne 0) { throw "The month $name should be empty and has $($read.Count) ticks." }
        $read.Charge
    }
    $emptySum = ($empty | Measure-Object -Sum).Sum

    $first = [DateTime]::ParseExact("$chartMonth-02", 'yyyy-MM-dd', $invariant)
    $oldest = $first.Add($tickInterval * ($ChartTicks - 1)).Subtract($newBars)
    $new = Read-Tick -Link $Link -Query $Query -PartitionKey $partition `
        -OldestTime $oldest.ToString("yyyy-MM-ddTHH:mm:ss.fff'Z'", $invariant)

    return [pscustomobject]@{
        Month = $month.Charge; EmptyMonth = $emptySum / $emptyMonths.Count; Chart = $month.Charge + $emptySum
        NewBars = $new.Charge; NewBarsTicks = $new.Count; Index = ConvertFrom-IndexMetric -Text $month.Index
    }
}

function Measure-SingleWrite([string] $Link) {
    <# The mean request units of a tick that is stored alone. #>
    $random = [System.Random]::new(119)
    $charge = 0.0
    for ($i = 0; $i -lt $singleWrites; $i++) {
        $tick = New-TickJson -PartitionKey $writePartition -Index $i -Random $random
        $response = Invoke-Emulator -Method 'POST' -ResourceType 'docs' -ResourceLink $Link -Path "$Link/docs" `
            -Body $tick -Headers (Get-PartitionHeader -PartitionKey $writePartition)
        $charge += Get-RequestCharge -Response $response
    }

    return $charge / $singleWrites
}

function Update-Index([string] $Link, [hashtable] $Variant, [hashtable] $Query) {
    <# Changes the index of a filled container and waits for it, while the chart goes on being read. #>
    $id = $Link.Split('/')[-1]
    $null = Invoke-Emulator -Method 'PUT' -ResourceType 'colls' -ResourceLink $Link -Path $Link `
        -Body (Get-ContainerBody -Variant $Variant -Id $id)
    $deadline = [DateTime]::UtcNow.Add($transformationLimit)
    $reads = 0
    do {
        # A read that failed or lost ticks throws and ends the script
        $null = Measure-Read -Link $Link -Query $Query
        $reads++
        $response = Invoke-Emulator -Method 'GET' -ResourceType 'colls' -ResourceLink $Link -Path $Link `
            -Headers @{ 'x-ms-documentdb-populatequotainfo' = 'True' }
        $progress = @($response.Headers['x-ms-documentdb-collection-index-transformation-progress'])[0]
        if ($null -eq $progress) { Write-Note 'the emulator reports no progress; the numbers decide'; break }
        Write-Note "index $progress %"
        if ([int] $progress -ge 100) { break }
        if ([DateTime]::UtcNow -gt $deadline) { throw "The index was at $progress % after $transformationLimit." }
        Start-Sleep -Seconds 1
    } while ($true)

    return [pscustomobject]@{
        Progress = $progress; ReadsMeanwhile = $reads; After = Measure-Read -Link $Link -Query $Query
    }
}

function Get-Verdict([object[]] $Rows) {
    <# What the numbers say about the questions of AB#119. #>
    $row = @{}
    foreach ($item in $Rows) { $row[$item.Name] = $item }
    $growth = $row.Today.Many.EmptyMonth / $row.Today.Few.EmptyMonth
    $pkGrowth = $row.Pk.Many.EmptyMonth / $row.Pk.Few.EmptyMonth
    $ticks = $ManyTicks / $FewTicks

    # Half of the growth of the ticks is a clear trend, whatever part of the price is fixed
    $confirmed = $growth -ge 1 + (($ticks - 1) / 2)
    if ($confirmed) {
        "Cause confirmed: today an empty month costs $(Format-Number $growth) times as much with " +
            "$(Format-Number $ticks) times as many ticks of other contracts."
    }
    else {
        "CAUSE NOT CONFIRMED: today an empty month costs only $(Format-Number $growth) times as much with " +
            "$(Format-Number $ticks) times as many ticks of other contracts."
    }
    if (-not $confirmed) { 'So these numbers do not show whether /pk repairs prod.' }
    elseif ($pkGrowth -le $tolerance) { 'Fixed with /pk: an empty month no longer depends on other contracts.' }
    else { "NOT FIXED with /pk: an empty month still grows $(Format-Number $pkGrowth) times." }

    $dearer = @('Month', 'EmptyMonth', 'NewBars' | Where-Object {
            $row.PkOnly.Many.$_ -gt $row.Pk.Many.$_ * $tolerance
        })
    if ($dearer) { "KEEP /instrumentId: without it these reads cost more: $($dearer -join ', ')." }
    else { 'Remove /instrumentId: no read costs more without it.' }

    $gain = 1 - ($row.Composite.Many.Chart / $row.PkOnly.Many.Chart)
    "Composite index: the chart costs $(Format-Number (100 * $gain)) % less than with /pk alone, and a single write " +
        "$(Format-Number ($row.Composite.SingleWrite - $row.PkOnly.SingleWrite)) RU more."
}

Assert-EmulatorIsFree
$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Cosmos.psm1'
$cosmosModule = Import-Module -Name $modulePath -Force -PassThru

Write-Step 'Plan'
Write-Note "$($variants.Count) indexes; $ChartTicks ticks of the chart; $FewTicks, then $ManyTicks of other contracts"
Write-Note "only the database $databaseId is created and deleted; the local data of SignalLog stays"
Write-Note 'leave the AppHost and the local check of AB#115 off until the end'

Write-Step 'Ticks'
# One fixed seed: the same ticks in every run and for every index
$random = [System.Random]::new(119)
$chartPartition = "$chartInstrument|$chartMonth"
$chartBatches = @(New-Batch -PartitionKey $chartPartition -FirstIndex 0 -Count $ChartTicks -Random $random)
$fewEach = [int][Math]::Ceiling($FewTicks / $otherPartitions.Count)
$manyEach = [int][Math]::Ceiling($ManyTicks / $otherPartitions.Count)
$fewBatches = @(foreach ($partition in $otherPartitions) {
        New-Batch -PartitionKey $partition -FirstIndex 0 -Count $fewEach -Random $random
    })
$moreBatches = @(foreach ($partition in $otherPartitions) {
        New-Batch -PartitionKey $partition -FirstIndex $fewEach -Count ($manyEach - $fewEach) -Random $random
    })
Write-Note 'prepared'

$databaseLink = "dbs/$databaseId"
try {
    $null = Invoke-Emulator -Method 'DELETE' -ResourceType 'dbs' -ResourceLink $databaseLink -Path $databaseLink `
        -Accept 404
}
catch [System.Net.Http.HttpRequestException] {
    throw "The emulator does not answer on $Endpoint. Run: pwsh -File eng/local/Start-LocalPlatform.ps1 -CosmosOnly"
}

$rows = [System.Collections.Generic.List[object]]::new()
$update = $null
try {
    $null = Invoke-Emulator -Method 'POST' -ResourceType 'dbs' -ResourceLink '' -Path 'dbs' -Body @{ id = $databaseId }
    foreach ($variant in $variants) {
        $suffix = $variant.ContainsKey('Composite') ? ' + composite' : ''
        Write-Step "Index $($variant.Name): $($variant.Paths -join ', ')$suffix"
        $id = $variant.Name.ToLowerInvariant()
        $link = "$databaseLink/colls/$id"
        $null = Invoke-Emulator -Method 'POST' -ResourceType 'colls' -ResourceLink $databaseLink `
            -Path "$databaseLink/colls" -Body (Get-ContainerBody -Variant $variant -Id $id) `
            -Headers @{ 'x-ms-offer-throughput' = [string] $throughput }
        $ranges = Invoke-Emulator -Method 'GET' -ResourceType 'pkranges' -ResourceLink $link -Path "$link/pkranges"
        $partitions = @(($ranges.Content | ConvertFrom-Json).PartitionKeyRanges).Count

        $batchCharge = Add-Batch -Link $link -Batches $chartBatches
        $null = Add-Batch -Link $link -Batches $fewBatches
        $few = Measure-Read -Link $link -Query $variant.Query
        Write-Note ("$FewTicks other ticks: chart $(Format-Number $few.Chart) RU, " +
            "empty month $(Format-Number $few.EmptyMonth) RU")
        $null = Add-Batch -Link $link -Batches $moreBatches
        $many = Measure-Read -Link $link -Query $variant.Query
        Write-Note ("$ManyTicks other ticks: chart $(Format-Number $many.Chart) RU, " +
            "empty month $(Format-Number $many.EmptyMonth) RU")
        $single = Measure-SingleWrite -Link $link
        Write-Note "a tick stored alone: $(Format-Number $single) RU"
        $rows.Add([pscustomobject]@{
                Name = $variant.Name; PhysicalPartitions = $partitions; Few = $few; Many = $many; SingleWrite = $single
                BatchWritePerTick = $batchCharge / $ChartTicks
            })

        if ($variant.Name -eq 'Today') {
            Write-Step 'Change the index of this container to PkOnly, as a deployment does'
            $target = $variants | Where-Object { $_.Name -eq 'PkOnly' }
            $update = Update-Index -Link $link -Variant $target -Query $variant.Query
            Write-Note "after the change: chart $(Format-Number $update.After.Chart) RU"
        }
        # One container at a time: the emulator has few partitions
        $null = Invoke-Emulator -Method 'DELETE' -ResourceType 'colls' -ResourceLink $link -Path $link
    }
}
finally {
    $null = Invoke-Emulator -Method 'DELETE' -ResourceType 'dbs' -ResourceLink $databaseLink -Path $databaseLink `
        -Accept 404
    Write-Host ''
    Write-Note "the database $databaseId is deleted"
}

$report = [System.Collections.Generic.List[string]]::new()
$report.Add("# AB#119 index cost, emulator, $([DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm', $invariant)) UTC")
$report.Add('')
$report.Add("Ticks of the chart: $ChartTicks. Of other contracts: $FewTicks, then $ManyTicks. All numbers are RU.")
$report.Add('')
$report.Add('| Index | Empty month, few | Empty month, many | Month with ticks | Whole chart | New bars only ' +
    '| Write alone | Write in batch, per tick | Physical partitions |')
$report.Add('|---|---|---|---|---|---|---|---|---|')
foreach ($row in $rows) {
    $values = @($row.Few.EmptyMonth, $row.Many.EmptyMonth, $row.Many.Month, $row.Many.Chart, $row.Many.NewBars,
        $row.SingleWrite, $row.BatchWritePerTick | ForEach-Object { Format-Number $_ })
    $report.Add("| $($row.Name) | $($values -join ' | ') | $($row.PhysicalPartitions) |")
}
$report.Add('')
$report.Add("Today changed to PkOnly in place: chart $(Format-Number $update.After.Chart) RU afterwards, progress " +
    "$($update.Progress ?? 'not reported') %, $($update.ReadsMeanwhile) complete readings meanwhile without an error.")
$report.Add('')
foreach ($line in Get-Verdict -Rows $rows) { $report.Add("- $line") }

$name = "signallog-index-cost-$([DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss', $invariant))"
$markdown = Join-Path -Path $OutputFolder -ChildPath "$name.md"
$json = Join-Path -Path $OutputFolder -ChildPath "$name.json"
Set-Content -LiteralPath $markdown -Value $report -Encoding utf8NoBOM
[pscustomobject]@{ Rows = $rows; Update = $update } | ConvertTo-Json -Depth 8 |
    Set-Content -LiteralPath $json -Encoding utf8NoBOM

Write-Step 'Result'
$report | ForEach-Object { Write-Host $_ }
Write-Host ''
Write-Note "written to $markdown and $json"
if ($IsWindows) {
    Set-Clipboard -Value $report
    Write-Host 'The result is on the clipboard: paste it into the chat of AB#119.' -ForegroundColor Green
}
