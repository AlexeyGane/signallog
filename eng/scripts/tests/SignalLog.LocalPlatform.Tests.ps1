# Pester 5 tests for the local platform files in eng/local (ADR 0016). Nothing here starts Docker or an emulator.
# Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeAll {
    # Tests run on Windows and on ubuntu-latest in CI, so paths are built without separators
    $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $local = Join-Path -Path (Join-Path -Path $root -ChildPath 'eng') -ChildPath 'local'
    $config = Get-Content -LiteralPath (Join-Path -Path $local -ChildPath 'servicebus-config.json') -Raw | ConvertFrom-Json
    $compose = Get-Content -LiteralPath (Join-Path -Path $local -ChildPath 'docker-compose.yml') -Raw
    $namespace = $config.UserConfig.Namespaces | Where-Object Name -EQ 'sbemulatorns'
    $topic = $namespace.Topics | Where-Object Name -EQ 'price-ticks'
    $cosmos = Get-Content -LiteralPath (Join-Path -Path $local -ChildPath 'cosmos-config.json') -Raw |
        ConvertFrom-Json
    $cosmosResources = Get-Content -Raw -LiteralPath (
        Join-Path -Path $root -ChildPath (Join-Path -Path 'src' -ChildPath (
            Join-Path -Path 'SignalLog.Ingestion.Core' -ChildPath 'CosmosResources.cs')))
    Import-Module -Name (Join-Path -Path $local -ChildPath 'SignalLog.Cosmos.psm1') -Force
}

Describe 'Service Bus emulator config' {
    It 'declares the price-ticks topic in the emulator namespace' {
        $topic | Should -Not -BeNullOrEmpty
    }

    # ADR 0009 sets 10 minutes in Azure; 5 minutes is the longest window the emulator starts with
    It 'turns on duplicate detection for 5 minutes, the emulator maximum' {
        $topic.Properties.RequiresDuplicateDetection | Should -BeTrue
        $topic.Properties.DuplicateDetectionHistoryTimeWindow | Should -Be 'PT5M'
    }

    It 'keeps message time to live within the 1 hour limit of the emulator' {
        $values = @($topic.Properties.DefaultMessageTimeToLive) + @($topic.Subscriptions.Properties.DefaultMessageTimeToLive)
        foreach ($value in $values) { [System.Xml.XmlConvert]::ToTimeSpan($value) | Should -BeLessOrEqual ([TimeSpan]::FromHours(1)) }
    }

    It 'declares the persist and live-push subscriptions' {
        ($topic.Subscriptions.Name | Sort-Object) | Should -Be @('live-push', 'persist')
    }

    It 'configures logging, which the emulator requires' {
        $config.UserConfig.Logging.Type | Should -BeIn @('File', 'Console')
    }
}

Describe 'Docker compose file' {
    It 'publishes the emulator ports on the loopback address only' {
        $compose | Should -Match '"127\.0\.0\.1:5672:5672"'
        $compose | Should -Match '"127\.0\.0\.1:5300:5300"'
    }

    It 'does not publish the SQL Server port' {
        $compose | Should -Not -Match '1433:1433'
    }

    It 'takes the SQL password and licence answer from .env' {
        $compose | Should -Match 'MSSQL_SA_PASSWORD: "\$\{SQL_PASSWORD\}"'
        $compose | Should -Match 'ACCEPT_EULA: "\$\{ACCEPT_EULA\}"'
    }
}

Describe 'Start-LocalPlatform.ps1' {
    It 'parses without errors' {
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile(
            (Join-Path -Path $local -ChildPath 'Start-LocalPlatform.ps1'), [ref] $null, [ref] $errors)
        $errors | Should -BeNullOrEmpty
    }

    It 'accepts the licence terms without waiting for input' {
        $script = Get-Content -LiteralPath (Join-Path -Path $local -ChildPath 'Start-LocalPlatform.ps1') -Raw
        $script | Should -Not -Match 'Read-Host'
        $script | Should -Match "'ACCEPT_EULA=Y'"
    }

    It 'keeps .env out of git' {
        Get-Content -LiteralPath (Join-Path -Path $root -ChildPath '.gitignore') | Should -Contain '*.env'
    }
}

Describe 'Cosmos DB config' {
    # The names the apps use are constants in CosmosResources.cs; the config must create exactly those
    It 'declares the database the apps use by default' {
        $cosmosResources | Should -Match ('DefaultDatabase = "{0}"' -f [regex]::Escape($cosmos.database.id))
    }

    It 'declares each container with the partition key the apps write' {
        $ticks = $cosmos.containers | Where-Object id -EQ 'price-ticks'
        $latest = $cosmos.containers | Where-Object id -EQ 'latest-prices'
        $cosmosResources | Should -Match 'PriceTicks = "price-ticks"'
        $cosmosResources | Should -Match 'LatestPrices = "latest-prices"'
        $cosmosResources | Should -Match ('PriceTicksPartitionKeyPath = "{0}"' -f $ticks.partitionKeyPath)
        $cosmosResources | Should -Match ('LatestPricesPartitionKeyPath = "{0}"' -f $latest.partitionKeyPath)
    }

    # ADR 0008: the history lives 90 days; the latest prices never expire
    It 'keeps ticks for 90 days and latest prices without a time to live' {
        $ticks = $cosmos.containers | Where-Object id -EQ 'price-ticks'
        $latest = $cosmos.containers | Where-Object id -EQ 'latest-prices'
        $ticks.defaultTtl | Should -Be ([TimeSpan]::FromDays(90).TotalSeconds)
        $latest.PSObject.Properties.Name | Should -Not -Contain 'defaultTtl'
    }

    # ADR 0008: a write pays for every indexed path, so each container indexes only what its queries filter on
    It 'indexes only the paths that the queries filter on' {
        $ticks = $cosmos.containers | Where-Object id -EQ 'price-ticks'
        $latest = $cosmos.containers | Where-Object id -EQ 'latest-prices'
        $ticks.indexingPolicy.includedPaths.path | Should -Be @('/instrumentId/?', '/priceType/?', '/eventTimeUtc/?')
        $latest.indexingPolicy.includedPaths.path | Should -Be @('/instrumentId/?')
        foreach ($container in $cosmos.containers) {
            $container.indexingPolicy.excludedPaths.path | Should -Be @('/*')
        }
    }

    It 'shares 1000 RU/s across the containers of the database' {
        $cosmos.database.throughput | Should -Be 1000
    }
}

Describe 'SignalLog.Cosmos module' {
    # The example of the access control page of the Cosmos DB REST API [cosmos-rest-auth]
    It 'signs a request as the REST API documents' {
        $authorization = Get-CosmosAuthorization -Verb 'GET' -ResourceType 'dbs' -ResourceLink 'dbs/ToDoList' `
            -Date 'Thu, 27 Apr 2017 00:51:12 GMT' `
            -Key 'dsZQi3KtZmCv1ljt3VNWNm7sQUF1y5rJfC6kv5JiwvW0EndXdDku/dkKBp8/ufDToSxLzR4y+O/0H/t4bQtVNw=='

        $expected = 'type=master&ver=1.0&sig=c09PEVJrgp2uQRkr934kFbTqhByc7TVr3OHyqlu+c+c='
        [Uri]::UnescapeDataString($authorization) | Should -BeExactly $expected
    }

    It 'builds a container body with a hash partition key, the indexing policy and the time to live where it is set' {
        $ticks = Get-CosmosContainerBody -Container ($cosmos.containers | Where-Object id -EQ 'price-ticks')
        $latest = Get-CosmosContainerBody -Container ($cosmos.containers | Where-Object id -EQ 'latest-prices')

        $ticks.partitionKey.paths | Should -Be @('/pk')
        $ticks.partitionKey.kind | Should -Be 'Hash'
        $ticks.defaultTtl | Should -Be 7776000
        $latest.Keys | Should -Not -Contain 'defaultTtl'
        $ticks.indexingPolicy.excludedPaths.path | Should -Be @('/*')
    }
}
