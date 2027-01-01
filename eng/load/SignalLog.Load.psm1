#Requires -Version 7.2
<#
.SYNOPSIS
    The steps of Measure-Load.ps1 (AB#115): the plan of a run, the start of k6, the verdict on a level, the quota of the
    live demo during a measurement, and the count of the stored ticks.
.DESCRIPTION
    Azure is called only through Invoke-AzCli of SignalLog.Azure.psm1, so the Pester tests replace it with a mock.
#>

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../azure/SignalLog.Azure.psm1')
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../local/SignalLog.Cosmos.psm1')

# The quotas of the live demo on the function app api (ADR 0024): measurements change both together
$script:QuotaSettings = @('Demo__LinkMinutesPerDay', 'Demo__GlobalMinutesPerDay')

function Get-LoadSetting {
    <# The numbers of load.settings.json; README.md says why each has its value. #>
    Get-Content -Raw -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath 'load.settings.json') | ConvertFrom-Json
}

function Get-LoadTarget {
    <#
    .SYNOPSIS
        The addresses that a run calls: fixed for Local, from the outputs of the deployment stack for Prod.
    #>
    param(
        [Parameter(Mandatory)] [ValidateSet('Local', 'Prod')] [string] $Environment,
        [Parameter(Mandatory)] [object] $Settings
    )
    $target = $Settings.targets.$Environment
    if ($Environment -eq 'Local') { return $target }

    $outputs = (Invoke-AzCli @('stack', 'group', 'show', '--name', 'stack-signallog-prod', '--resource-group',
            'rg-signallog-prod', '--query', 'outputs', '--output', 'json')) -join "`n" | ConvertFrom-Json

    return [pscustomobject]@{
        queryUrl    = $outputs.queryUrl.value
        demoUrl     = $outputs.demoUrl.value
        ticksUrl    = $outputs.ticksUrl.value
        origin      = "https://$($outputs.webApp.value.hostName)"
        instruments = $target.instruments
    }
}

function Get-MetricValue {
    <# One value of a k6 summary; the default when nothing was measured, as k6 leaves such a metric out. #>
    param(
        [Parameter(Mandatory)] [object] $Summary,
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Value,
        [object] $Default = $null
    )
    $metric = $Summary.PSObject.Properties[$Name]
    if (-not $metric) { return $Default }
    $item = $metric.Value.PSObject.Properties[$Value]
    if (-not $item) { return $Default }

    return $item.Value
}

function ConvertTo-LoadRow {
    <#
    .SYNOPSIS
        One line of the result of viewers.js: what was refused, apart for prices and bars, and how long it took.
    #>
    param([Parameter(Mandatory)] [object] $Summary)

    $row = [ordered]@{}
    foreach ($kind in @('prices', 'bars', 'status', 'heartbeat')) {
        foreach ($outcome in @('ok', 'http429', 'http5xx')) {
            $row["$kind-$outcome"] = [int](Get-MetricValue $Summary "${kind}_$outcome" 'count' 0)
        }
        # No answer, a timeout and every other status code
        $row["$kind-other"] = [int](Get-MetricValue $Summary "${kind}_http4xx" 'count' 0) +
            [int](Get-MetricValue $Summary "${kind}_timeout" 'count' 0) +
            [int](Get-MetricValue $Summary "${kind}_none" 'count' 0)
    }
    $row['prices-ok-share'] = Get-MetricValue $Summary 'prices_ok_share' 'rate'
    foreach ($name in @('prices_ms', 'bars_ms', 'prices_shown_ms', 'chart_shown_ms', 'chart_refreshed_ms',
            'price_age_ms')) {
        $row["$name-med"] = Get-MetricValue $Summary $name 'med'
        $row["$name-p95"] = Get-MetricValue $Summary $name 'p(95)'
        $row["$name-max"] = Get-MetricValue $Summary $name 'max'
    }
    $row['pages-shown-share'] = Get-MetricValue $Summary 'pages_shown_share' 'rate'
    $row['charts-shown-share'] = Get-MetricValue $Summary 'charts_shown_share' 'rate'
    $row['clock-offset-ms'] = Get-MetricValue $Summary 'clock_offset_ms' 'med'

    return [pscustomobject]$row
}

function Test-LoadLevel {
    <#
    .SYNOPSIS
        Whether the visitors of a watch were served: nearly every read of the prices answered, in time, and the chart
        up to date in time, its repeated reads included.
    #>
    param(
        [Parameter(Mandatory)] [object] $Row,
        [Parameter(Mandatory)] [object] $Pass,
        [switch] $WithChart
    )
    if ($null -eq $Row.'prices-ok-share' -or $Row.'prices-ok-share' -lt $Pass.pricesOkShare) { return $false }
    if ($Row.'prices_ms-p95' -gt $Pass.pricesP95Milliseconds) { return $false }
    if (-not $WithChart) { return $true }

    # A chart that was never read has no time at all, which is the worst case and not a good one
    $chart = $Row.'chart_refreshed_ms-p95'

    return ($null -ne $chart) -and ($chart -le $Pass.barsP95Milliseconds)
}

function Get-DemoQuota {
    <# The minutes per day of both quotas, as Azure has them now. #>
    param([Parameter(Mandatory)] [string] $AppName)

    $json = (Invoke-AzCli @('functionapp', 'config', 'appsettings', 'list', '--resource-group', 'rg-signallog-prod',
            '--name', $AppName, '--output', 'json')) -join "`n"
    $values = $json | ConvertFrom-Json
    $quota = [ordered]@{}
    foreach ($name in $script:QuotaSettings) {
        $quota[$name] = [int]($values | Where-Object name -EQ $name | Select-Object -ExpandProperty value)
    }

    return $quota
}

function Set-DemoQuota {
    <#
    .SYNOPSIS
        Sets both quotas of the live demo and reads them back; throws when Azure has another value afterwards.
    .DESCRIPTION
        A change restarts the function app api. The minutes used today are in the database and are not touched.
    #>
    param(
        [Parameter(Mandatory)] [string] $AppName,
        [Parameter(Mandatory)] [int] $Minutes
    )
    $pairs = @($script:QuotaSettings | ForEach-Object { "$_=$Minutes" })
    Invoke-AzCli (@('functionapp', 'config', 'appsettings', 'set', '--resource-group', 'rg-signallog-prod', '--name',
            $AppName, '--output', 'none', '--settings') + $pairs) | Out-Null
    $quota = Get-DemoQuota -AppName $AppName
    foreach ($name in $script:QuotaSettings) {
        if ($quota[$name] -ne $Minutes) { throw "$name is $($quota[$name]) after the change and not $Minutes." }
    }
}

function Get-ApiAppName {
    <# The name of the function app api, with its suffix. #>
    $name = "$(Invoke-AzCli @('functionapp', 'list', '--resource-group', 'rg-signallog-prod', '--query',
            "[?starts_with(name, 'func-signallog-api-')].name | [0]", '--output', 'tsv') |
            Select-Object -First 1)".Trim()
    if (-not $name) { throw 'There is no function app api in rg-signallog-prod.' }

    return $name
}

function Invoke-K6 {
    <#
    .SYNOPSIS
        Runs one k6 script with the variables it reads and returns its summary and whether it stopped by itself.
    .DESCRIPTION
        The variables go through the environment of this process and are set back afterwards: a token on a command line
        could be read by other programs.
    #>
    param(
        [Parameter(Mandatory)] [string] $Script,
        [Parameter(Mandatory)] [hashtable] $Variables
    )
    # [k6-exit-codes]: https://grafana.com/docs/k6/latest/testing-guides/automated-performance-testing/
    # 99: a threshold was crossed, the limits of load.settings.json; 108: the script stopped the run itself
    $thresholdCrossed = 99
    $fileName = "signallog-load-$([Guid]::NewGuid()).json"
    $summaryFile = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath $fileName
    $all = $Variables + @{ LOAD_SUMMARY = $summaryFile }
    $before = @{}
    foreach ($name in $all.Keys) {
        $before[$name] = [System.Environment]::GetEnvironmentVariable($name)
        [System.Environment]::SetEnvironmentVariable($name, "$($all[$name])")
    }
    try {
        & k6 run --quiet --no-usage-report (Join-Path -Path $PSScriptRoot -ChildPath $Script) | Out-Host
        $exitCode = $LASTEXITCODE
        if ($exitCode -ne 0 -and $exitCode -ne $thresholdCrossed) {
            throw "k6 stopped with exit code $exitCode; its message is above."
        }

        return [pscustomobject]@{
            Summary = Get-Content -Raw -LiteralPath $summaryFile | ConvertFrom-Json
            Stopped = $exitCode -eq $thresholdCrossed
        }
    }
    finally {
        foreach ($name in $before.Keys) { [System.Environment]::SetEnvironmentVariable($name, $before[$name]) }
        Remove-Item -LiteralPath $summaryFile -ErrorAction SilentlyContinue
    }
}

function Get-StoredTickCount {
    <#
    .SYNOPSIS
        The number of ticks of the instruments in the emulator whose event time lies in a span, at most one day.
    .DESCRIPTION
        One query per partition, {instrument}|{yyyy-MM} (ADR 0008): the REST API counts only within one partition.
    #>
    param(
        [Parameter(Mandatory)] [string[]] $InstrumentIds,
        [Parameter(Mandatory)] [DateTime] $FromUtc,
        [Parameter(Mandatory)] [DateTime] $ToUtc
    )
    # [ms-cosmos-emulator]: https://learn.microsoft.com/azure/cosmos-db/emulator
    # The well-known key of the emulator, the same on every machine [ms-cosmos-emulator]
    $key = 'C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw=='
    $link = 'dbs/signallog/colls/price-ticks'
    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    $query = @{
        query      = 'SELECT VALUE COUNT(1) FROM c WHERE c.eventTimeUtc >= @from AND c.eventTimeUtc < @to'
        parameters = @(
            @{ name = '@from'; value = $FromUtc.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', $culture) }
            @{ name = '@to'; value = $ToUtc.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', $culture) }
        )
    }
    $months = @($FromUtc, $ToUtc | ForEach-Object { $_.ToString('yyyy-MM', $culture) } | Select-Object -Unique)
    $count = 0
    foreach ($instrument in $InstrumentIds) {
        foreach ($month in $months) {
            $headers = @{
                'x-ms-documentdb-isquery'      = 'True'
                'x-ms-documentdb-partitionkey' = ConvertTo-Json -InputObject @("$instrument|$month") -Compress
            }
            $continuation = $null
            do {
                if ($continuation) { $headers['x-ms-continuation'] = $continuation }
                $response = Send-CosmosRequest -Endpoint 'https://localhost:8081/' -Key $key -Method 'POST' `
                    -ResourceType 'docs' -ResourceLink $link -Path "$link/docs" -Body $query -Headers $headers `
                    -ContentType 'application/query+json'
                if ($response.StatusCode -ge 400) {
                    throw "The emulator answered HTTP $($response.StatusCode): $($response.Content)"
                }
                # A count over several pages comes in parts
                foreach ($part in ($response.Content | ConvertFrom-Json).Documents) { $count += $part }
                $continuation = @($response.Headers['x-ms-continuation'])[0]
            } while ($continuation)
        }
    }

    return $count
}

Export-ModuleMember -Function Get-LoadSetting, Get-LoadTarget, ConvertTo-LoadRow, Test-LoadLevel, Get-DemoQuota, `
    Set-DemoQuota, Get-ApiAppName, Invoke-K6, Get-StoredTickCount
