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
