# Pester 5 tests for eng/local/Measure-IndexCost.ps1 (AB#119) that need no emulator.
# Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeAll {
    $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $script = Join-Path -Path $root -ChildPath 'eng/local/Measure-IndexCost.ps1'
    $measure = Get-Content -Raw -LiteralPath $script
    $storePath = Join-Path -Path $root -ChildPath 'src/SignalLog.Api.Core/CosmosPriceStore.cs'
    $store = Get-Content -Raw -LiteralPath $storePath
}

Describe 'Measure-IndexCost.ps1 (AB#119)' {
    It 'measures the query of CosmosPriceStore' {
        foreach ($part in 'SELECT c.id, c.price, c.currency, c.unit, c.eventTimeUtc, c.sourceKind FROM c',
            ' ORDER BY c.eventTimeUtc DESC', ' WHERE c.priceType = ', ' AND c.eventTimeUtc >= ') {
            $store.Contains($part) | Should -BeTrue -Because "the store has '$part'"
            $measure.Contains($part) | Should -BeTrue -Because "the script has '$part'"
        }
    }

    It 'refuses an endpoint that is not on this machine' {
        { & $script -Endpoint 'https://example.documents.azure.com/' } | Should -Throw '*on this machine only*'
    }

    It 'deletes no database but its own' {
        $measure | Should -Match "databaseId = 'signallog-index-cost'"
        [regex]::Matches($measure, "'DELETE' -ResourceType 'dbs' -ResourceLink (\S+)").ForEach({ $_.Groups[1].Value }) |
            Select-Object -Unique | Should -Be '$databaseLink'
    }
}
