#Requires -Version 7.2
<#
.SYNOPSIS
    Measures how many visitors and how many ticks SignalLog carries, locally or on prod (AB#115).
.DESCRIPTION
    Scenarios, described one by one in README.md:
    Open   all visitors open the page at the same moment; with -Cold after the API has been idle
    Watch  visitors watch the page for some minutes; with -LiveDemo while the live demo runs
    Ticks  ticks in envelopes at a fixed rate, past the generator

    The script first shows what it will do. On Prod it then waits for the word PROD. Each result is written to a file
    with its conditions as soon as it is there, so a run that is stopped keeps what it has measured.

    Only -RaiseQuota changes a setting: it raises the minutes per day of the live demo, sets them back at the end, also
    after an error or Ctrl+C, and reads them back. If the window was closed in between, run the script with
    -RestoreQuota.
.PARAMETER Scenario
    Open, Watch or Ticks.
.PARAMETER Environment
    Local, the chain of eng/local, or Prod.
.PARAMETER Viewers
    The numbers of visitors, one level each; load.settings.json has the defaults.
.PARAMETER Chart
    Whether the visitors open a chart: With, Without, or Both one after the other.
.PARAMETER Repeat
    How often each level is measured.
.PARAMETER Instrument
    The instruments of the chart, measured one after the other. Prod takes two expired contracts by default, whose
    history no longer grows; with -LiveDemo and on Local it is the one with the newest price.
.PARAMETER Cold
    With Open: waits before each opening until the API has had no request from this script for the idle time.
.PARAMETER LiveDemo
    With Watch: starts the live demo first. Spends its minutes.
.PARAMETER RaiseQuota
    With LiveDemo on Prod: raises the minutes per day for the time of the measurement.
.PARAMETER RestoreQuota
    Only sets the minutes per day back and reads them.
.PARAMETER Rates
    With Ticks: ticks per second, one level each.
.PARAMETER Seconds
    The length of one level of Watch or Ticks.
.PARAMETER Note
    A condition to keep with the results, such as the network.
.EXAMPLE
    ./eng/load/Measure-Load.ps1 -Scenario Open -Viewers 1, 5 -Repeat 1
.EXAMPLE
    ./eng/load/Measure-Load.ps1 -Scenario Watch -Environment Prod -Viewers 5, 10, 20 -Chart With -Repeat 1
.EXAMPLE
    ./eng/load/Measure-Load.ps1 -RestoreQuota
#>
[CmdletBinding(DefaultParameterSetName = 'Measure')]
param(
    [Parameter(ParameterSetName = 'Measure', Mandatory)] [ValidateSet('Open', 'Watch', 'Ticks')] [string] $Scenario,
    [Parameter(ParameterSetName = 'Measure')] [ValidateSet('Local', 'Prod')] [string] $Environment = 'Local',
    [Parameter(ParameterSetName = 'Measure')] [ValidateRange(1, 50)] [int[]] $Viewers,
    [Parameter(ParameterSetName = 'Measure')] [ValidateSet('With', 'Without', 'Both')] [string] $Chart = 'Both',
    [Parameter(ParameterSetName = 'Measure')] [ValidateRange(1, 10)] [int] $Repeat,
    [Parameter(ParameterSetName = 'Measure')] [string[]] $Instrument,
    [Parameter(ParameterSetName = 'Measure')] [switch] $Cold,
    [Parameter(ParameterSetName = 'Measure')] [switch] $LiveDemo,
    [Parameter(ParameterSetName = 'Measure')] [switch] $RaiseQuota,
    [Parameter(ParameterSetName = 'Measure')] [ValidateRange(1, 1000)] [int[]] $Rates = @(80),
    [Parameter(ParameterSetName = 'Measure')] [ValidateRange(10, 900)] [int] $Seconds,
    [Parameter(ParameterSetName = 'Measure')] [string] $Note = '',
    [Parameter(ParameterSetName = 'Restore', Mandatory)] [switch] $RestoreQuota
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Load.psm1') -Force
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../azure/SignalLog.Azure.psm1')

# The realistic mode of ADR 0026. A higher rate needs the peak mode, which prod does not have:
# https://alexeygane.github.io/signallog/adr/0026-market-activity-model-and-load-targets/#demo-modes
$highestProdRate = 25
# A level of Ticks is done when every tick is stored, and given up when the queue takes longer than this to empty
$drainLimit = [TimeSpan]::FromMinutes(5)
# After a start the first price takes up to 35 seconds (VITE_FIRST_PRICE_SECONDS), and a change of a setting restarts
# the API, which then needs about as long
$startLimit = [TimeSpan]::FromMinutes(3)

function Write-Step([string] $Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string] $Text) { Write-Host "    + $Text" -ForegroundColor Green }
function Write-Note([string] $Text) { Write-Host "    . $Text" -ForegroundColor DarkGray }

$settings = Get-LoadSetting

if ($RestoreQuota) {
    $app = Get-ApiAppName
    Set-DemoQuota -AppName $app -Minutes $settings.demo.minutesPerDay
    Write-Ok "$app`: both quotas of the live demo are $($settings.demo.minutesPerDay) minutes per day, read back"

    return
}

if ($Cold -and $Scenario -ne 'Open') { throw '-Cold goes with -Scenario Open.' }
if ($LiveDemo -and $Scenario -ne 'Watch') { throw '-LiveDemo goes with -Scenario Watch.' }
if ($RaiseQuota -and -not ($LiveDemo -and $Environment -eq 'Prod')) {
    throw '-RaiseQuota goes with -LiveDemo on Prod.'
}
if ($Scenario -eq 'Ticks' -and $Environment -eq 'Prod' -and ($Rates | Where-Object { $_ -gt $highestProdRate })) {
    throw "Prod takes at most $highestProdRate ticks per second (ADR 0026)."
}
if (-not (Get-Command -Name 'k6' -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'k6 is not installed: winget install --exact --id GrafanaLabs.k6, then open a new terminal.'
}

if (-not $Viewers) { $Viewers = $settings.viewers.($Scenario -eq 'Open' ? 'open' : 'watch') }
if (-not $Repeat) { $Repeat = $settings.viewers.repeat }
if (-not $Seconds) { $Seconds = $settings.viewers.watchSeconds }
$charts = @(switch ($Chart) { 'With' { $true } 'Without' { $false } 'Both' { $false, $true } })
$target = Get-LoadTarget -Environment $Environment -Settings $settings
if (-not $Instrument -and -not $LiveDemo) { $Instrument = $target.instruments }
# One series of levels without a chart, and one for each instrument of the chart; an empty name means the newest price
$charted = @($Instrument | Where-Object { $_ })
if (-not $charted) { $charted = @('') }
$series = @(foreach ($withChart in $charts) {
        if (-not $withChart) { [pscustomobject]@{ Chart = $false; Instrument = '' }; continue }
        foreach ($name in $charted) { [pscustomobject]@{ Chart = $true; Instrument = $name } }
    })

Write-Step 'What will run'
if ($Scenario -eq 'Ticks') {
    $total = ($Rates | Measure-Object -Sum).Sum * $Seconds * $Repeat
    Write-Note "$Environment, $($Rates -join ', ') ticks per second, $Seconds s each, $Repeat time(s): $total ticks"
    Write-Note "instruments: $($settings.ticks.instruments.instrumentId -join ', '); the ticks stay for 90 days"
}
else {
    $runs = $Viewers.Count * $series.Count * $Repeat
    Write-Note "$Environment, $Scenario, visitors: $($Viewers -join ', '), chart: $Chart, $Repeat time(s), $runs runs"
    Write-Note "instrument of the chart: $($charted[0] ? $charted -join ', ' : 'the one with the newest price')"
    if ($Cold) { Write-Note "before each run $($settings.viewers.coldIdleMinutes) minutes without a request" }
    if ($Scenario -eq 'Watch') {
        $minutes = [Math]::Ceiling($runs * ($Seconds + $settings.viewers.pauseSeconds) / 60)
        Write-Note "about $minutes minutes, less when a level fails: the higher ones are then left out"
        if ($LiveDemo) { Write-Note "the live demo runs for all of it, and about 3 minutes longer" }
    }
    if ($RaiseQuota) {
        Write-Note ("the quotas of the demo go from $($settings.demo.minutesPerDay) to " +
            "$($settings.demo.measurementMinutesPerDay) minutes per day and back")
    }
}
if ($Environment -eq 'Prod' -and (Read-Host 'Type PROD to start') -cne 'PROD') {
    Write-Note 'nothing was started'

    return
}

$conditions = [ordered]@{
    environment = $Environment
    scenario    = $Scenario
    commit      = "$(git -C $PSScriptRoot rev-parse HEAD)".Trim()
    k6          = "$(k6 version)".Trim()
    note        = $Note
}
$folder = Join-Path -Path $PSScriptRoot -ChildPath 'results'
New-Item -ItemType Directory -Path $folder -Force | Out-Null
$stamp = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss', [System.Globalization.CultureInfo]::InvariantCulture)
$resultFile = Join-Path -Path $folder -ChildPath "$stamp-$Environment-$Scenario.jsonl".ToLowerInvariant()

function Save-Result([System.Collections.IDictionary] $Values) {
    $line = [ordered]@{ startedUtc = $started.ToString('o') }
    foreach ($part in @($conditions, $Values)) { foreach ($name in $part.Keys) { $line[$name] = $part[$name] } }
    Add-Content -LiteralPath $resultFile -Value ($line | ConvertTo-Json -Depth 10 -Compress)
}

function Write-Row([pscustomobject] $Row) {
    foreach ($kind in @('prices', 'bars', 'status', 'heartbeat')) {
        $calls = @('ok', 'http429', 'http5xx', 'other' | ForEach-Object { $Row."$kind-$_" })
        if (($calls | Measure-Object -Sum).Sum -eq 0) { continue }
        Write-Note ("$($kind): $($calls[0]) answered, $($calls[1]) HTTP 429, $($calls[2]) HTTP 5xx, $($calls[3]) other")
    }
    foreach ($text in @('pages', 'charts')) {
        $share = $Row."$text-shown-share"
        # A page gives up after its tries, and a chart is read once: the rest of the visitors saw an error
        if ($null -ne $share) { Write-Note "$text shown to $([Math]::Round(100 * $share)) % of the visitors" }
    }
    $times = [ordered]@{
        'one read of the prices'   = 'prices_ms'
        'prices shown after'       = 'prices_shown_ms'
        'chart shown after'        = 'chart_shown_ms'
        'chart behind a new bar'   = 'chart_refreshed_ms'
        'age of the newest price'  = 'price_age_ms'
    }
    foreach ($text in $times.Keys) {
        $name = $times[$text]
        if ($null -eq $Row."$name-med") { continue }
        $values = @('med', 'p95', 'max' | ForEach-Object { [int]$Row."$name-$_" })
        Write-Note "$($text): median $($values[0]) ms, p95 $($values[1]) ms, longest $($values[2]) ms"
    }
}

function Get-DemoStatus {
    Invoke-RestMethod -Uri "$($target.demoUrl)/status" -Headers @{ Origin = $target.origin }
}

function Measure-Tick {
    $variables = @{ LOAD_TICKS_URL = $target.ticksUrl; LOAD_SECONDS = $Seconds }
    if ($Environment -eq 'Prod') {
        if ((Get-DemoStatus).running) { throw 'The live demo runs; its ticks would be in the measurement.' }
        $parameters = Get-Content -Raw -LiteralPath (
            Join-Path -Path $PSScriptRoot -ChildPath '../../infra/environment/prod.bicepparam')
        $clientId = [regex]::Match($parameters, "param ingestionApiClientId = '([^']+)'").Groups[1].Value
        $variables.LOAD_TOKEN = "$(Invoke-AzCli @('account', 'get-access-token', '--scope',
                "api://$clientId/user_impersonation", '--query', 'accessToken', '--output', 'tsv') |
                Select-Object -First 1)".Trim()
    }
    for ($pass = 1; $pass -le $Repeat; $pass++) {
        foreach ($rate in $Rates) {
            Write-Step "Pass $pass of $Repeat, $rate ticks per second"
            $script:started = [DateTime]::UtcNow
            $run = Invoke-K6 -Script 'ticks.js' -Variables ($variables + @{ LOAD_RATE = $rate })
            $ended = [DateTime]::UtcNow
            $accepted = [int]$run.Summary.ticks_accepted.count
            $row = [ordered]@{
                rate       = $rate
                stopped    = $run.Stopped
                sent       = [int]$run.Summary.ticks_sent.count
                accepted   = $accepted
                answerP95  = $run.Summary.envelope_ms.'p(95)'
                notSent    = $run.Summary.PSObject.Properties['dropped_iterations'] ?
                    [int]$run.Summary.dropped_iterations.count : 0
            }
            if ($Environment -eq 'Local') {
                # A second more on both sides: an event time is a little before the sending
                $span = @{
                    InstrumentIds = $settings.ticks.instruments.instrumentId
                    FromUtc       = $started.AddSeconds(-1)
                    ToUtc         = $ended.AddSeconds(1)
                }
                do {
                    $stored = Get-StoredTickCount @span
                    $waited = [DateTime]::UtcNow - $ended
                    if ($stored -ge $accepted) { break }
                    Write-Note "$stored of $accepted stored, $([int]$waited.TotalSeconds) s after the last tick"
                    Start-Sleep -Seconds 2
                } while ($waited -lt $drainLimit)
                $row.stored = $stored
                $row.storedAfterSeconds = [Math]::Round($waited.TotalSeconds, 1)
            }
            Save-Result $row
            [pscustomobject]$row | Format-List | Out-String -Width 200 | Write-Host
            if ($run.Stopped) { throw 'The ingress refused an envelope or a tick: its answer is above.' }
        }
    }
}

function Start-Demo {
    Write-Step 'Live demo'
    if ((Get-DemoStatus).running) { throw 'The live demo of somebody else runs already.' }
    $headers = @{ Origin = $target.origin }
    $status = Invoke-RestMethod -Uri "$($target.demoUrl)/start" -Method Post -Headers $headers
    Write-Ok "started, $([Math]::Floor($status.secondsLeftToday / 60)) minutes left today"
    $begin = [DateTime]::UtcNow
    do {
        Start-Sleep -Seconds 2
        $prices = (Invoke-RestMethod -Uri "$($target.queryUrl)/prices/latest" -Headers $headers).prices
        $newest = ($prices | ForEach-Object { ([DateTime]$_.eventTimeUtc).ToUniversalTime() } |
                Measure-Object -Maximum).Maximum
        if ($newest -gt $begin) { Write-Ok 'the first new price has arrived'; return }
    } while ([DateTime]::UtcNow - $begin -lt $startLimit)

    throw 'The live demo started, but no new price arrived.'
}

function Measure-Viewer {
    $mode = if ($Scenario -eq 'Watch') { 'watch' } elseif ($Cold) { 'cold' } else { 'open' }
    $rows = [System.Collections.Generic.List[object]]::new()
    for ($pass = 1; $pass -le $Repeat; $pass++) {
        foreach ($one in $series) {
            $withChart = $one.Chart
            if ($LiveDemo -and -not (Get-DemoStatus).running) { Start-Demo }
            foreach ($count in $Viewers) {
                $text = "$count visitor(s), $($withChart ? 'with' : 'without') a chart $($one.Instrument)".TrimEnd()
                Write-Step "Pass $pass of $Repeat, $text"
                if ($Cold) {
                    Write-Note "waiting until $([DateTime]::Now.AddMinutes($settings.viewers.coldIdleMinutes).ToString(
                            'HH:mm')); keep the page closed"
                    Start-Sleep -Seconds ($settings.viewers.coldIdleMinutes * 60)
                }
                $script:started = [DateTime]::UtcNow
                $run = Invoke-K6 -Script 'viewers.js' -Variables @{
                    LOAD_SCENARIO   = $mode
                    LOAD_VIEWERS    = $count
                    LOAD_CHART      = "$withChart".ToLowerInvariant()
                    LOAD_DEMO       = "$([bool]$LiveDemo)".ToLowerInvariant()
                    LOAD_SECONDS    = $Scenario -eq 'Watch' ? $Seconds : 0
                    LOAD_QUERY_URL  = $target.queryUrl
                    LOAD_DEMO_URL   = $target.demoUrl
                    LOAD_ORIGIN     = $target.origin
                    LOAD_INSTRUMENT = $one.Instrument
                }
                $row = ConvertTo-LoadRow -Summary $run.Summary
                $passed = $null
                if ($mode -eq 'watch') {
                    $served = Test-LoadLevel -Row $row -Pass $settings.pass -WithChart:$withChart
                    $passed = $served -and -not $run.Stopped
                }
                $values = [ordered]@{
                    start      = $mode -eq 'cold' ? 'cold' : 'warm'
                    liveDemo   = [bool]$LiveDemo
                    viewers    = $count
                    chart      = $withChart
                    instrument = $one.Instrument
                    pass       = $pass
                    stopped    = $run.Stopped
                    passed     = $passed
                }
                foreach ($property in $row.PSObject.Properties) { $values[$property.Name] = $property.Value }
                Save-Result $values
                $rows.Add([pscustomobject]$values)
                Write-Row $row
                if (-not $Cold) { Start-Sleep -Seconds $settings.viewers.pauseSeconds }
                # Every pass meets the first level that fails, so its spread is known; the ones above say nothing more
                if ($passed -eq $false) { Write-Note 'not passed: the higher levels of this pass are left out'; break }
            }
        }
    }
    $rows | Format-Table -Property viewers, chart, instrument, pass, passed, 'prices-ok', 'prices-http429',
        'prices-http5xx',
        'bars-ok', 'bars-http429', 'bars-http5xx', 'pages-shown-share', 'charts-shown-share', 'prices_ms-p95',
        'chart_refreshed_ms-p95', 'prices_shown_ms-max', 'chart_shown_ms-max' -AutoSize |
        Out-String -Width 280 | Write-Host
}

$started = [DateTime]::UtcNow
$app = $null
try {
    if ($RaiseQuota) {
        Write-Step 'Quotas of the live demo'
        $name = Get-ApiAppName
        $before = (Get-DemoQuota -AppName $name).Values | Select-Object -Unique
        if ("$before" -ne "$($settings.demo.minutesPerDay)") {
            throw "The quotas are $before minutes now, not $($settings.demo.minutesPerDay). Nothing was changed."
        }
        # From here on the finally sets them back, also when the change itself fails half way
        $app = $name
        Set-DemoQuota -AppName $app -Minutes $settings.demo.measurementMinutesPerDay
        Write-Ok "$app`: $($settings.demo.measurementMinutesPerDay) minutes per day, read back"
        # The change restarted the API. This comes before the measurement, whose first reads warm the API up again
        $limit = [DateTime]::UtcNow + $startLimit
        do { Start-Sleep -Seconds 5; $status = try { Get-DemoStatus } catch { $null } }
        until ($status -or [DateTime]::UtcNow -gt $limit)
        if (-not $status) { throw 'The API does not answer after the restart.' }
        Write-Ok "$([Math]::Floor($status.secondsLeftToday / 60)) minutes left today"
    }
    if ($Scenario -eq 'Ticks') { Measure-Tick } else { Measure-Viewer }
}
finally {
    if ($app) {
        try {
            Set-DemoQuota -AppName $app -Minutes $settings.demo.minutesPerDay
            # Not Write-Host: after Ctrl+C PowerShell no longer shows its output
            [Console]::WriteLine("    + $app`: both quotas are $($settings.demo.minutesPerDay) minutes, read back")
        }
        catch {
            [Console]::WriteLine("    ! THE QUOTAS ARE NOT SET BACK: $_")
            [Console]::WriteLine('    ! run ./eng/load/Measure-Load.ps1 -RestoreQuota')
        }
    }
    if (Test-Path -LiteralPath $resultFile) { [Console]::WriteLine("    . results: $resultFile") }
}
