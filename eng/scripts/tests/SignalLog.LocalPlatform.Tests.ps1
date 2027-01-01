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
            Join-Path -Path 'SignalLog.Store' -ChildPath 'CosmosResources.cs')))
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

    It 'declares only the subscription that has a consumer (ADR 0009)' {
        ($topic.Subscriptions.Name | Sort-Object) | Should -Be @('persist')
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

    # A query for one partition key filters on it, and without an index on it Cosmos DB reads the whole container
    # [ms-cosmos-index-policy]: https://learn.microsoft.com/azure/cosmos-db/index-policy
    # Only the id is always indexed. AB#119: a chart cost about 2,000 RU because /pk was missing here
    It 'indexes the partition key of every container that is not keyed by its id' {
        $keyed = @($cosmos.containers | Where-Object partitionKeyPath -NE '/id')
        $keyed.id | Should -Contain 'price-ticks'
        foreach ($container in $keyed) {
            $container.indexingPolicy.includedPaths.path | Should -Contain "$($container.partitionKeyPath)/?" `
                -Because "$($container.id) has the partition key $($container.partitionKeyPath)"
        }
    }

    It 'shares 1000 RU/s across the containers of the database' {
        $cosmos.database.throughput | Should -Be 1000
    }
}

Describe 'SignalLog.Cosmos module' {
    # The example of the access control page of the Cosmos DB REST API [ms-cosmos-rest-auth]:
    # https://learn.microsoft.com/rest/api/cosmos-db/access-control-on-cosmosdb-resources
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

Describe 'Reference data in the emulator (ADR 0025)' {
    BeforeAll {
        $reference = Join-Path -Path (Join-Path -Path $root -ChildPath 'contracts') -ChildPath 'reference'
    }

    It 'creates a container for every folder of contracts/reference, keyed and read by ID' {
        $folders = Get-ChildItem -LiteralPath $reference -Directory | Where-Object Name -NE 'schemas'
        $folders | Should -Not -BeNullOrEmpty
        foreach ($folder in $folders) {
            $container = $cosmos.containers | Where-Object id -EQ $folder.Name
            $container | Should -Not -BeNullOrEmpty -Because "contracts/reference/$($folder.Name) needs a container"
            $container.partitionKeyPath | Should -Be '/id'
            @($container.indexingPolicy.includedPaths).Count | Should -Be 0
        }
    }

    It 'loads it when the platform starts' {
        $script = Get-Content -LiteralPath (Join-Path -Path $local -ChildPath 'Start-LocalPlatform.ps1') -Raw
        $script | Should -Match 'Sync-CosmosReferenceData -Endpoint .https://localhost:8081/. -Key \$cosmosKey'
    }

    It 'reads one document per file, outside the folder of schemas' {
        $documents = @(Get-ReferenceDocument -Folder $reference)
        $documents.Container | Should -Not -Contain 'schemas'
        ($documents | Where-Object Id -EQ 'uk-business-days').Container | Should -Be 'business-calendars'
    }

    It 'refuses a file that is not named by the ID of its document' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'reference'
        $calendars = New-Item -ItemType Directory -Path (Join-Path -Path $folder -ChildPath 'business-calendars')
        Set-Content -LiteralPath (Join-Path -Path $calendars -ChildPath 'wrong.json') -Value '{ "id": "right" }'

        { Get-ReferenceDocument -Folder $folder } | Should -Throw '*name the file by its ID*'
    }

    It 'upserts every file and deletes the documents that no file holds' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'sync'
        $calendars = New-Item -ItemType Directory -Path (Join-Path -Path $folder -ChildPath 'business-calendars')
        Set-Content -LiteralPath (Join-Path -Path $calendars -ChildPath 'kept.json') -Value '{ "id": "kept" }'
        Mock -ModuleName SignalLog.Cosmos Invoke-WebRequest {
            $body = '{ "Documents": [ { "id": "kept" }, { "id": "stale" } ] }'
            [pscustomobject]@{ StatusCode = 200; Content = $body; Headers = @{} }
        }

        $lines = Sync-CosmosReferenceData -Endpoint 'https://localhost:8081/' -Key 'a2V5' -Database 'signallog' `
            -Folder $folder

        $lines | Should -Be @('business-calendars/kept: upserted', 'business-calendars/stale: deleted')
        Should -Invoke -ModuleName SignalLog.Cosmos Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and $Headers['x-ms-documentdb-is-upsert'] -eq 'True' -and
                $Headers['x-ms-documentdb-partitionkey'] -eq '["kept"]'
        }
        Should -Invoke -ModuleName SignalLog.Cosmos Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'DELETE' -and $Uri.AbsolutePath -eq '/dbs/signallog/colls/business-calendars/docs/stale'
        }
    }

    It 'signs with a Microsoft Entra token when it gets one instead of the key' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'token'
        $calendars = New-Item -ItemType Directory -Path (Join-Path -Path $folder -ChildPath 'business-calendars')
        Set-Content -LiteralPath (Join-Path -Path $calendars -ChildPath 'one.json') -Value '{ "id": "one" }'
        Mock -ModuleName SignalLog.Cosmos Invoke-WebRequest {
            [pscustomobject]@{ StatusCode = 200; Content = '{ "Documents": [ { "id": "one" } ] }'; Headers = @{} }
        }

        $null = Sync-CosmosReferenceData -Endpoint 'https://example.documents.azure.com/' -AccessToken 'token' `
            -Database 'signallog' -Folder $folder

        Should -Invoke -ModuleName SignalLog.Cosmos Invoke-WebRequest -ParameterFilter {
            [Uri]::UnescapeDataString($Headers['Authorization']) -eq 'type=aad&ver=1.0&sig=token'
        }
    }
}

Describe 'Reset-LiveDemo.ps1 (AB#97)' {
    BeforeAll {
        $resetScript = Join-Path -Path $local -ChildPath 'Reset-LiveDemo.ps1'
    }

    It 'parses without errors' {
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($resetScript, [ref] $null, [ref] $errors)
        $errors | Should -BeNullOrEmpty
    }

    It 'refuses an endpoint that is not on this machine' {
        { & $resetScript -Endpoint 'https://example.documents.azure.com/' } |
            Should -Throw '*emulator on this machine only*'
    }

    It 'deletes the document state of the container demo, keyed by its ID' {
        Mock -ModuleName SignalLog.Cosmos Invoke-WebRequest { [pscustomobject]@{ StatusCode = 204; Content = '' } }

        $deleted = Remove-CosmosDocument -Endpoint 'https://localhost:8081/' -Key 'a2V5' -Database 'signallog' `
            -Container 'demo' -Id 'state' -PartitionKey 'state'

        $deleted | Should -BeTrue
        Should -Invoke -ModuleName SignalLog.Cosmos Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'DELETE' -and $Uri.AbsolutePath -eq '/dbs/signallog/colls/demo/docs/state' -and
                $Headers['x-ms-documentdb-partitionkey'] -eq '["state"]'
        }
    }

    It 'answers false when there is no document, and throws on any other error' {
        Mock -ModuleName SignalLog.Cosmos Invoke-WebRequest { [pscustomobject]@{ StatusCode = 404; Content = '' } }
        Remove-CosmosDocument -Endpoint 'https://localhost:8081/' -Key 'a2V5' -Database 'signallog' `
            -Container 'demo' -Id 'state' -PartitionKey 'state' | Should -BeFalse

        Mock -ModuleName SignalLog.Cosmos Invoke-WebRequest { [pscustomobject]@{ StatusCode = 503; Content = 'down' } }
        { Remove-CosmosDocument -Endpoint 'https://localhost:8081/' -Key 'a2V5' -Database 'signallog' `
                -Container 'demo' -Id 'state' -PartitionKey 'state' } | Should -Throw '*503*'
    }
}

Describe 'Start-LocalPlatform.ps1 -CosmosOnly (ADR 0028)' {
    BeforeAll {
        $path = Join-Path -Path $local -ChildPath 'Start-LocalPlatform.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref] $null, [ref] $null)
        # The step that a call of Write-Step names, and whether it is inside "if (-not $CosmosOnly)"
        $steps = $ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Write-Step'
            }, $true) | ForEach-Object {
            $parent = $_.Parent
            $skipped = $false
            while ($parent) {
                if ($parent -is [System.Management.Automation.Language.IfStatementAst] -and
                    $parent.Clauses[0].Item1.Extent.Text -eq '-not $CosmosOnly') { $skipped = $true }
                $parent = $parent.Parent
            }
            [pscustomobject]@{ Name = $_.CommandElements[1].Value; Skipped = $skipped; Offset = $_.Extent.StartOffset }
        }
    }

    It 'skips Docker, .env and the Service Bus emulator' {
        ($steps | Where-Object Name -Match '^(Docker|\.env|Service Bus)').Skipped | Should -Be @($true, $true, $true)
    }

    It 'runs every step of Cosmos DB' {
        ($steps | Where-Object Name -Like 'Cosmos DB*').Skipped | Should -Be @($false, $false, $false)
    }

    It 'ends before Azurite' {
        $return = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.IfStatementAst] -and
                $node.Clauses[0].Item1.Extent.Text -eq '$CosmosOnly'
            }, $true)
        $return.Extent.Text | Should -Match '\breturn\b'
        $return.Extent.StartOffset | Should -BeLessThan ($steps | Where-Object Name -Like 'Azurite*').Offset
    }

    It 'accepts only one of -Stop, -DockerOnly and -CosmosOnly' {
        foreach ($set in (Get-Command -Name $path).ParameterSets) {
            @($set.Parameters.Name | Where-Object { $_ -in 'Stop', 'DockerOnly', 'CosmosOnly' }).Count |
                Should -BeLessOrEqual 1
        }
    }
}

# A stand-in for docker on the PATH: "docker info" answers only after "docker desktop start"
Describe 'Start-LocalPlatform.ps1 -DockerOnly (ADR 0028)' -Skip:$IsWindows {
    BeforeEach {
        $folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $folder
        $docker = Join-Path -Path $folder -ChildPath 'docker'
        Set-Content -LiteralPath $docker -NoNewline -Value (@(
                '#!/bin/sh'
                "echo `"`$*`" >> '$folder/calls'"
                "if [ `"`$1`" = info ]; then test -f '$folder/running'; exit `$?; fi"
                "if [ `"`$1 `$2`" = 'desktop start' ]; then touch '$folder/running'; fi"
            ) -join "`n")
        & chmod +x $docker
        $script = Join-Path -Path $local -ChildPath 'Start-LocalPlatform.ps1'
        $oldPath = $env:PATH
        $env:PATH = "${folder}:$oldPath"
    }
    AfterEach { $env:PATH = $oldPath }

    It 'starts Docker Desktop when the engine does not answer' {
        & $script -DockerOnly *> $null
        Get-Content -LiteralPath "$folder/calls" | Should -Contain 'desktop start --timeout 180'
    }

    It 'does nothing when the engine runs' {
        $null = New-Item -ItemType File -Path "$folder/running"
        & $script -DockerOnly *> $null
        Get-Content -LiteralPath "$folder/calls" | Should -Be @('info --format {{.ServerVersion}}')
    }

    It 'does not start Docker Desktop for -Stop' {
        & $script -Stop *> $null
        Get-Content -LiteralPath "$folder/calls" | Should -Be @('info --format {{.ServerVersion}}')
    }
}

Describe 'AppHost (ADR 0028)' {
    BeforeAll {
        $source = Join-Path -Path $root -ChildPath 'src'
        $appHost = Get-Content -Raw -LiteralPath (
            Join-Path -Path (Join-Path -Path $local -ChildPath 'SignalLog.AppHost') -ChildPath 'AppHost.cs')
    }

    # host.json is deployed; Aspire turns on the telemetry of the host with an environment variable instead
    It 'leaves the telemetry mode out of the host.json of <_>' -ForEach @('Adapters', 'Api', 'Ingestion', 'Ingress') {
        $folder = Join-Path -Path $source -ChildPath "SignalLog.$_"
        Get-Content -Raw -LiteralPath (Join-Path -Path $folder -ChildPath 'host.json') |
            Should -Not -Match 'telemetryMode'
    }

    It 'starts <App> on port <Port>, as func start does with the example settings' -ForEach @(
        @{ App = 'Ingress'; Port = 7071 }
        @{ App = 'Adapters'; Port = 7072 }
        @{ App = 'Ingestion'; Port = 7073 }
        @{ App = 'Api'; Port = 7074 }
    ) {
        $folder = Join-Path -Path $source -ChildPath "SignalLog.$App"
        $launch = Get-Content -Raw -LiteralPath (
            Join-Path -Path (Join-Path -Path $folder -ChildPath 'Properties') -ChildPath 'launchSettings.json') |
            ConvertFrom-Json
        $example = Get-Content -Raw -LiteralPath (
            Join-Path -Path $folder -ChildPath 'local.settings.example.json') | ConvertFrom-Json
        $arguments = $launch.profiles."SignalLog.$App".commandLineArgs

        $arguments | Should -Match "^--port $Port\b"
        $example.Host.LocalHttpPort | Should -Be $Port
        if ($App -eq 'Api') { $arguments | Should -Match "--cors $([regex]::Escape($example.Host.CORS))$" }
    }

    It 'takes the topology of Service Bus from servicebus-config.json and prepares Docker and Cosmos DB before Aspire' {
        $appHost | Should -Match '"servicebus-config\.json"'
        $build = $appHost.IndexOf('.Build().Run()')
        foreach ($step in 'PlatformScript.EnsureDocker(', 'PlatformScript.EnsureCosmos(') {
            $appHost.IndexOf($step) | Should -BeGreaterThan 0
            $appHost.IndexOf($step) | Should -BeLessThan $build
        }
        # A resource of its own can fail with "Access is denied" when PowerShell comes from the Microsoft Store
        $appHost | Should -Not -Match 'AddExecutable'
    }
}
