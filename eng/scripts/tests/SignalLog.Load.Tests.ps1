# Pester 5 tests for eng/load (AB#115), without k6, Azure or a running platform: the verdict on a level, the quotas of
# the live demo during a measurement, and that the numbers of the load agree with those of the system.
# Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeAll {
    $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $load = Join-Path -Path $root -ChildPath 'eng/load'
    Import-Module -Name (Join-Path -Path $load -ChildPath 'SignalLog.Load.psm1') -Force
    $settings = Get-LoadSetting
    $template = Get-Content -Raw -LiteralPath (Join-Path -Path $root -ChildPath 'infra/environment/main.bicep')
    $script = Get-Content -Raw -LiteralPath (Join-Path -Path $load -ChildPath 'Measure-Load.ps1')
}

Describe 'The verdict on a level (AB#115)' {
    BeforeAll {
        function New-Summary([double] $PricesOk, [double] $PricesP95, [object] $ChartP95) {
            $summary = @{
                prices_ok_share = @{ rate = $PricesOk }
                prices_ms       = @{ med = 1; 'p(95)' = $PricesP95; max = $PricesP95 }
                prices_http429  = @{ count = 7 }
                bars_http429    = @{ count = 3 }
            }
            if ($null -ne $ChartP95) {
                $summary.chart_refreshed_ms = @{ med = 1; 'p(95)' = $ChartP95; max = $ChartP95 }
            }
            ConvertTo-LoadRow -Summary ($summary | ConvertTo-Json -Depth 5 | ConvertFrom-Json)
        }
        $share = $settings.pass.pricesOkShare
        $prices = $settings.pass.pricesP95Milliseconds
        $bars = $settings.pass.barsP95Milliseconds
    }

    It 'passes at the limits and fails past any one of them' {
        Test-LoadLevel -Row (New-Summary $share $prices $bars) -Pass $settings.pass -WithChart | Should -BeTrue
        Test-LoadLevel -Row (New-Summary ($share - 0.01) $prices $bars) -Pass $settings.pass -WithChart |
            Should -BeFalse
        Test-LoadLevel -Row (New-Summary $share ($prices + 1) $bars) -Pass $settings.pass -WithChart | Should -BeFalse
        Test-LoadLevel -Row (New-Summary $share $prices ($bars + 1)) -Pass $settings.pass -WithChart | Should -BeFalse
    }

    It 'fails a chart that was never read, and ignores the chart when nobody opened one' {
        $row = New-Summary $share $prices $null
        Test-LoadLevel -Row $row -Pass $settings.pass -WithChart | Should -BeFalse
        Test-LoadLevel -Row $row -Pass $settings.pass | Should -BeTrue
    }

    It 'counts HTTP 429 apart for prices and bars' {
        $row = New-Summary $share $prices $bars
        $row.'prices-http429' | Should -Be 7
        $row.'bars-http429' | Should -Be 3
    }
}

Describe 'The quotas of the live demo during a measurement (AB#115)' {
    It 'sets both quotas and reads them back' {
        InModuleScope SignalLog.Load {
            $script:stored = '60'
            Mock Invoke-AzCli -ParameterFilter { $Arguments -contains 'set' } {
                $script:changed = $Arguments
                $script:stored = '120'
            }
            Mock Invoke-AzCli -ParameterFilter { $Arguments -contains 'list' } {
                "[{""name"":""Demo__LinkMinutesPerDay"",""value"":""$script:stored""}," +
                    "{""name"":""Demo__GlobalMinutesPerDay"",""value"":""$script:stored""}]"
            }
            Set-DemoQuota -AppName 'api' -Minutes 120
            $script:changed | Should -Contain 'Demo__LinkMinutesPerDay=120'
            $script:changed | Should -Contain 'Demo__GlobalMinutesPerDay=120'
            Should -Invoke Invoke-AzCli -ParameterFilter { $Arguments -contains 'list' } -Times 1 -Exactly
        }
    }

    It 'throws when Azure still has another value' {
        InModuleScope SignalLog.Load {
            Mock Invoke-AzCli -ParameterFilter { $Arguments -contains 'set' } {}
            Mock Invoke-AzCli -ParameterFilter { $Arguments -contains 'list' } {
                '[{"name":"Demo__LinkMinutesPerDay","value":"60"},{"name":"Demo__GlobalMinutesPerDay","value":"120"}]'
            }
            { Set-DemoQuota -AppName 'api' -Minutes 60 } | Should -Throw '*GlobalMinutesPerDay is 120*'
        }
    }

    It 'goes back to the quotas of the template' {
        foreach ($name in @('Demo__LinkMinutesPerDay', 'Demo__GlobalMinutesPerDay')) {
            $template | Should -Match "\{ name: '$name', value: '$($settings.demo.minutesPerDay)' \}"
        }
    }
}

Describe 'The count of the stored ticks (AB#115)' {
    BeforeAll {
        $last = [DateTime]::SpecifyKind([DateTime]'2027-01-01T12:01:00', 'Utc')
        $arguments = @{
            InstrumentIds = @('A', 'B')
            FromUtc       = $last.AddMinutes(-1)
            LastTickUtc   = $last
            EndedUtc      = [DateTime]::UtcNow
            Expected      = 10
            Limit         = [TimeSpan]::FromMinutes(1)
        }
    }

    It 'does not count while the newest tick is still in the queue' {
        InModuleScope SignalLog.Load -Parameters @{ last = $last; arguments = $arguments } {
            $script:asked = 0
            Mock Start-Sleep {}
            Mock Get-NewestStoredTime {
                $script:asked++
                [pscustomobject]@{ TimeUtc = $last.AddSeconds($script:asked - 4); RequestUnits = 2; Throttled = 0 }
            }
            Mock Get-StoredTickCount {
                if ($script:asked -lt 4) { throw 'counted too early' }
                [pscustomobject]@{ Count = 10; RequestUnits = 500; Throttled = 0 }
            }
            $result = Wait-StoredTick @arguments
            $result.Stored | Should -Be 10
            $result.WaitRequestUnits | Should -Be 8
            $result.CountRequestUnits | Should -Be 500
            Should -Invoke Get-StoredTickCount -Times 1 -Exactly
        }
    }

    It 'counts again, after growing pauses, when ticks are missing' {
        InModuleScope SignalLog.Load -Parameters @{ last = $last; arguments = $arguments } {
            $script:counts = @(7, 7, 10)
            $script:turn = 0
            Mock Start-Sleep {}
            Mock Get-NewestStoredTime { [pscustomobject]@{ TimeUtc = $last; RequestUnits = 2; Throttled = 0 } }
            Mock Get-StoredTickCount {
                [pscustomobject]@{ Count = $script:counts[$script:turn++]; RequestUnits = 1; Throttled = 0 }
            }
            (Wait-StoredTick @arguments).Counts | Should -Be 3
            Should -Invoke Start-Sleep -ParameterFilter { $Seconds -eq 5 } -Times 1 -Exactly
            Should -Invoke Start-Sleep -ParameterFilter { $Seconds -eq 10 } -Times 1 -Exactly
        }
    }
}

Describe 'The emulator at its limit (AB#115)' {
    It 'asks again after HTTP 429 and counts the refusals' {
        InModuleScope SignalLog.Load {
            $script:answers = @(429, 429, 200)
            $script:turn = 0
            Mock Start-Sleep {}
            Mock Send-CosmosRequest {
                [pscustomobject]@{
                    StatusCode = $script:answers[$script:turn++]
                    Headers    = @{ 'x-ms-request-charge' = @('1.5') }
                    Content    = '{"prices":{"LAST":{"eventTimeUtc":"2027-01-01T12:00:00.000Z"}}}'
                }
            }
            $newest = Get-NewestStoredTime -InstrumentIds @('A') -Until ([DateTime]::UtcNow.AddMinutes(1))
            $newest.Throttled | Should -Be 2
            $newest.TimeUtc | Should -Be ([DateTime]::SpecifyKind([DateTime]'2027-01-01T12:00:00', 'Utc'))
        }
    }

    It 'takes refusals up to the end for a queue that is not empty, and not for an error' {
        InModuleScope SignalLog.Load {
            Mock Start-Sleep {}
            Mock Send-CosmosRequest { [pscustomobject]@{ StatusCode = 429; Headers = @{}; Content = '' } }
            $newest = Get-NewestStoredTime -InstrumentIds @('A') -Until ([DateTime]::UtcNow.AddSeconds(-1))
            $newest.TimeUtc | Should -Be ([DateTime]::MinValue)
        }
    }

    It 'still stops on any other error' {
        InModuleScope SignalLog.Load {
            Mock Send-CosmosRequest { [pscustomobject]@{ StatusCode = 401; Headers = @{}; Content = 'no' } }
            { Get-NewestStoredTime -InstrumentIds @('A') -Until ([DateTime]::UtcNow) } | Should -Throw '*HTTP 401*'
        }
    }
}

Describe 'The load agrees with the system (AB#115)' {
    It 'sends envelopes as the adapter does' {
        $template | Should -Match "param envelopeMaxTicks int = $($settings.ticks.maxTicksPerEnvelope)\r?\n"
        $interval = [regex]::Match($template, "'Demo__EnvelopeInterval', value: '([^']+)'").Groups[1].Value
        $perSecond = [TimeSpan]::FromSeconds(1) / [TimeSpan]::Parse($interval)
        $settings.ticks.envelopesPerSecond | Should -Be $perSecond
    }

    It 'never writes ticks to the contracts whose bars the visitors read on prod' {
        $charted = $settings.targets.Prod.instruments
        # Few ticks and empty months, and a full chart: one of them alone would exaggerate or hide a change of the store
        $charted | Should -HaveCount 2
        foreach ($name in $charted) { $settings.ticks.instruments.instrumentId | Should -Not -Contain $name }
    }

    It 'asks before every run on prod, and keeps to the highest rate that ADR 0026 allows there' {
        $script | Should -Match ([regex]::Escape("-and (Read-Host 'Type PROD to start') -cne 'PROD'"))
        $script | Should -Match '\$highestProdRate = 25\r?\n'
    }

    It 'makes the calls of the page with the numbers of the page' {
        $viewers = Get-Content -Raw -LiteralPath (Join-Path -Path $load -ChildPath 'viewers.js')
        $page = Get-Content -Raw -LiteralPath (Join-Path -Path $root -ChildPath 'src/SignalLog.Web/.env')
        $names = [regex]::Matches($viewers, "read\('(VITE_\w+)'\)") | ForEach-Object { $_.Groups[1].Value }
        $names | Should -Not -BeNullOrEmpty
        foreach ($name in $names) { $page | Should -Match "(?m)^$name=\d+\r?$" }
    }
}
