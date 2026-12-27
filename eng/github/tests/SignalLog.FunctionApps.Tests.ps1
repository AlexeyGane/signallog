# Pester 5 tests for the two checks that a function app starts (ADR 0023 revision 3): SignalLog.FunctionApps.psm1,
# Test-FunctionAppStart.ps1 and Wait-FunctionAppStart.ps1. No .NET SDK and no Azure: a small script takes the place of
# a worker, and prepared answers take the place of the Functions hosts.
# Run: Invoke-Pester -Path eng/github/tests -Output Detailed

BeforeAll {
    $scripts = Split-Path -Parent $PSScriptRoot
    $root = Split-Path -Parent (Split-Path -Parent $scripts)
    Import-Module (Join-Path -Path $scripts -ChildPath 'SignalLog.FunctionApps.psm1') -Force
    $settings = Import-PowerShellDataFile -LiteralPath (
        Join-Path -Path $scripts -ChildPath 'function-apps.settings.psd1')
    $infra = Join-Path -Path $root -ChildPath 'infra/environment'
    $environment = Get-Content -Raw -LiteralPath (Join-Path -Path $infra -ChildPath 'main.bicep')
    $module = Get-Content -Raw -LiteralPath (Join-Path -Path $infra -ChildPath 'modules/function-app.bicep')

    # The summary of a run of the tests in CI is not the place for the results of prepared apps
    $summary = $env:GITHUB_STEP_SUMMARY
    $env:GITHUB_STEP_SUMMARY = $null
}

AfterAll {
    $env:GITHUB_STEP_SUMMARY = $summary
    Remove-Module SignalLog.FunctionApps -Force -ErrorAction SilentlyContinue
}

Describe 'Get-FunctionAppDefinition' {
    BeforeAll {
        $apps = @(Get-FunctionAppDefinition -Environment $environment -Module $module `
                -StandIn $settings.Worker.StandIns)
    }

    It 'finds the four apps and their projects' {
        $apps.Name | Should -Be @('ingress', 'ingestion', 'adapters', 'api')
        foreach ($app in $apps) { Join-Path -Path $root -ChildPath $app.Project | Should -Exist }
    }

    It 'gives each app the settings that select the code paths of prod' {
        foreach ($app in $apps) {
            $app.Settings['APPLICATIONINSIGHTS_CONNECTION_STRING'] | Should -Match '^InstrumentationKey='
            $app.Settings['APPLICATIONINSIGHTS_AUTHENTICATION_STRING'] | Should -Be 'Authorization=AAD'
            $app.Settings['Logging__LogLevel__Default'] | Should -Be 'Warning'
        }
    }

    It 'takes the literal values of prod, and those of the variables that apps share' {
        ($apps | Where-Object Name -EQ 'ingestion').Settings['TickAge__BucketBounds'] | Should -Match '^0\.05, 0\.1'
        foreach ($name in @('adapters', 'api')) {
            ($apps | Where-Object Name -EQ $name).Settings['Demo__Enabled'] | Should -Be 'true'
        }
    }

    It 'resolves a variable in the name of a setting' {
        $name = 'AzureFunctionsJobHost__logging__applicationInsights__samplingSettings__includedTypes'
        $apps[0].Settings[$name] | Should -Be 'Request'
    }

    It 'reads a working copy with the line ends of Windows' {
        $crlf = @{
            Environment = $environment -replace "`r?`n", "`r`n"
            Module      = $module -replace "`r?`n", "`r`n"
            StandIn     = $settings.Worker.StandIns
        }
        (Get-FunctionAppDefinition @crlf).Name | Should -Be $apps.Name
    }

    It 'asks for a stand-in when a value is computed at the deployment' {
        $standIns = $settings.Worker.StandIns.Clone()
        $standIns.Remove('Cosmos__AccountEndpoint')
        { Get-FunctionAppDefinition -Environment $environment -Module $module -StandIn $standIns } |
            Should -Throw '*Cosmos__AccountEndpoint*stand-in*'
    }

    It 'fails on a line that it does not understand, and leaves no setting out in silence' {
        $changed = $environment -replace "(?m)^      demoEnabledSetting\s*$", '      ...demoSettings'
        $changed | Should -Not -Be $environment
        { Get-FunctionAppDefinition -Environment $changed -Module $module -StandIn $settings.Worker.StandIns } |
            Should -Throw '*...demoSettings*'
    }
}

Describe 'Test-WorkerStart' {
    BeforeAll {
        function New-Worker([string] $Script) {
            # A published app whose worker is a script; the parameters are those that the host gives a worker
            $folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())
            New-Item -ItemType Directory -Path $folder | Out-Null
            @{ description = @{ defaultExecutablePath = 'pwsh'; defaultWorkerPath = 'worker.ps1' } } |
                ConvertTo-Json | Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'worker.config.json')
            Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'worker.ps1') -Value $Script
            return $folder
        }

        $connect = '$uri = [uri] $args[$args.IndexOf("--functions-uri") + 1]; ' +
            '[System.Net.Sockets.TcpClient]::new($uri.Host, $uri.Port) | Out-Null; '
        $limit = $settings.Worker.TimeoutSeconds
        $poll = @{ PollMilliseconds = $settings.Worker.PollMilliseconds }
    }

    It 'has started when the worker connects to the host, and ends the worker' {
        $folder = New-Worker ($connect + '$PID | Set-Content pid.txt; Start-Sleep -Seconds 600')
        $result = Test-WorkerStart -Folder $folder -Settings @{} -TimeoutSeconds $limit @poll
        $result.Started | Should -BeTrue
        $result.Detail | Should -Match 'connected after'
        $id = Get-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'pid.txt') -ErrorAction SilentlyContinue
        if ($id) { Get-Process -Id $id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty }
    }

    It 'has not started when the worker ends first, and quotes the unhandled exception' {
        $folder = New-Worker (
            '[Console]::Error.WriteLine("Unhandled exception. FileNotFoundException: Some.Assembly");' +
            '[Console]::Error.WriteLine("   at Program.Main()"); exit 134')
        $result = Test-WorkerStart -Folder $folder -Settings @{} -TimeoutSeconds $limit @poll
        $result.Started | Should -BeFalse
        $result.Detail | Should -Match 'ended after .+Unhandled exception\. FileNotFoundException: Some\.Assembly$'
    }

    It 'has not started when the worker hangs' {
        $folder = New-Worker 'Start-Sleep -Seconds 600'
        $result = Test-WorkerStart -Folder $folder -Settings @{} -TimeoutSeconds 1 @poll
        $result.Started | Should -BeFalse
        $result.Detail | Should -Match 'did not connect within 1 seconds'
    }

    It 'passes the app settings, and none of the variables of a local run' {
        $env:OTEL_EXPORTER_OTLP_ENDPOINT = 'http://localhost:4317'
        try {
            $folder = New-Worker '"[$env:Demo__Enabled][$env:OTEL_EXPORTER_OTLP_ENDPOINT]"; exit 1'
            $app = @{ Folder = $folder; Settings = @{ Demo__Enabled = 'true' } }
            $result = Test-WorkerStart @app -TimeoutSeconds $limit @poll
            $result.Detail | Should -Match '\[true\]\[\]$'
        }
        finally { $env:OTEL_EXPORTER_OTLP_ENDPOINT = $null }
    }
}

Describe 'Wait-HostStart' {
    BeforeAll {
        function New-Answer([string] $State = 'Running', [long] $Uptime = 0, [string] $Instance = 'a', $Errors) {
            $status = @{ state = $State; instanceId = $Instance; processUptime = $Uptime }
            if ($Errors) { $status.errors = @($Errors) }
            [pscustomobject]@{ Code = 200; Body = $status | ConvertTo-Json }
        }
        $badGateway = [pscustomobject]@{ Code = 502; Body = '<html>Bad Gateway</html>' }

        function Invoke-Wait([hashtable] $Script) {
            # Each app answers with its list in turn; the last answer repeats
            $round = @{}
            Wait-HostStart -Name @($Script.Keys | Sort-Object) -Settings $settings.Host -GetAnswer {
                param([string[]] $Apps)
                $answers = @{}
                foreach ($app in $Apps) {
                    $round[$app] = 1 + [int] $round[$app]
                    $answers[$app] = $Script[$app][[math]::Min($round[$app], $Script[$app].Count) - 1]
                }
                $answers
            }.GetNewClosure()
        }
        $needed = $settings.Host.RunningReplies
        $pause = $settings.Host.PauseSeconds
    }

    BeforeEach {
        # The clock moves only when the check pauses
        $global:SignalLogTestClock = [datetime]::new(2026, 12, 26)
        Mock -ModuleName SignalLog.FunctionApps Get-Date { $global:SignalLogTestClock }
        Mock -ModuleName SignalLog.FunctionApps Start-Sleep {
            $global:SignalLogTestClock = $global:SignalLogTestClock.AddSeconds($Seconds)
        }
        Mock -ModuleName SignalLog.FunctionApps Write-Host { }
    }

    AfterAll { Remove-Variable -Name SignalLogTestClock -Scope Global -ErrorAction SilentlyContinue }

    It 'has started after the replies in a row, and not before' {
        $answers = foreach ($i in 1..9) { New-Answer -Uptime ($i * $pause * 1000) }
        $result = Invoke-Wait @{ api = $answers }
        $result.Started | Should -BeTrue
        Should -Invoke -ModuleName SignalLog.FunctionApps Start-Sleep -Times ($needed - 1) -Exactly
    }

    It 'does not take one moment of the host of a broken app for a start' {
        # The ingress on 2026-12-25: up for a moment between two restarts
        $result = Invoke-Wait @{ ingress = @($badGateway, (New-Answer), $badGateway) }
        $result.Started | Should -BeFalse
        $result.Detail | Should -Match "within $($settings.Host.TimeoutSeconds) seconds.+HTTP 502"
    }

    It 'starts the count again when the host has restarted between two replies' {
        $result = Invoke-Wait @{ ingress = @(New-Answer -Uptime 5000), (New-Answer -Uptime 4000),
            (New-Answer -Uptime 3000), (New-Answer -Uptime 2000), (New-Answer -Uptime 12000),
            (New-Answer -Uptime 22000) }
        $result.Started | Should -BeTrue
        # The fourth reply is the first of the host that stayed
        Should -Invoke -ModuleName SignalLog.FunctionApps Start-Sleep -Times (3 + $needed - 1) -Exactly
    }

    It 'counts the replies of two instances together' {
        $result = Invoke-Wait @{ api = @(
                (New-Answer -Uptime 90000 -Instance 'a'), (New-Answer -Uptime 1000 -Instance 'b'),
                (New-Answer -Uptime 110000 -Instance 'a')) }
        $result.Started | Should -BeTrue
    }

    It 'names the app that does not start, and lets the others pass' {
        $good = foreach ($i in 1..9) { New-Answer -Uptime ($i * $pause * 1000) }
        $bad = New-Answer -State 'Error' -Errors 'Could not load file or assembly'
        $results = Invoke-Wait @{ api = $good; ingress = @($bad) }
        ($results | Where-Object Started).Name | Should -Be 'api'
        ($results | Where-Object { -not $_.Started }).Detail |
            Should -Match 'the host is Error: Could not load file or assembly'
    }

    It 'says when there is no answer and when the identity may not ask' {
        $silent = [pscustomobject]@{ Code = 0; Body = 'The request timed out' }
        $forbidden = [pscustomobject]@{ Code = 403; Body = '{"error":{"code":"AuthorizationFailed","message":"m"}}' }
        $results = Invoke-Wait @{ a = @($silent); b = @($forbidden) }
        $results[0].Detail | Should -Match 'no answer: The request timed out'
        $results[1].Detail | Should -Match 'HTTP 403 AuthorizationFailed'
    }
}

Describe 'Get-HostRuntimeUri' {
    It 'is the address of the host behind Azure Resource Manager' {
        Get-HostRuntimeUri -SubscriptionId 's' -ResourceGroup 'rg' -Name 'app' -Path 'admin/host/status' |
            Should -Match ('^https://management\.azure\.com/subscriptions/s/resourceGroups/rg/providers/' +
                'Microsoft\.Web/sites/app/hostruntime/admin/host/status\?api-version=')
    }
}

Describe 'Get-DeploymentLogHint' {
    It 'quotes the fallback that Azure logged for the ingress on 2026-12-25' {
        $log = '[{"message":"Finished deployment pipeline."},{"message":"FDM fallback completed successfully."}]'
        Get-DeploymentLogHint -Json $log | Should -Be 'FDM fallback completed successfully.'
    }

    It 'is empty for a log without a failure, without content or without JSON' {
        foreach ($log in @('[{"message":"Finished deployment pipeline."}]', '', '[]', '<html></html>')) {
            Get-DeploymentLogHint -Json $log | Should -BeNullOrEmpty
        }
    }
}

Describe 'Write-StartResult' {
    BeforeEach {
        $env:GITHUB_STEP_SUMMARY = Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).md"
        Mock -ModuleName SignalLog.FunctionApps Write-Host { }
    }
    AfterEach { $env:GITHUB_STEP_SUMMARY = $null }

    It 'fails with the name of the app and the reason, on one line, and lists every app in the summary' {
        Write-StartResult -Title 'Start' -Result @(
            [pscustomobject]@{ Name = 'api'; Started = $true; Detail = 'connected' }
            [pscustomobject]@{ Name = 'ingress'; Started = $false; Detail = "Could not load`nSome.Assembly | 11" }
        ) | Should -BeFalse
        Should -Invoke -ModuleName SignalLog.FunctionApps Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -eq '::error::ingress does not start: Could not load Some.Assembly | 11'
        }
        $text = Get-Content -Raw -LiteralPath $env:GITHUB_STEP_SUMMARY
        $text | Should -Match '\| api \| yes \| connected \|'
        $text | Should -Match '\| ingress \| \*\*no\*\* \| Could not load Some\.Assembly \\\| 11 \|'
    }

    It 'passes when every app started' {
        Write-StartResult -Title 'Start' -Result @([pscustomobject]@{ Name = 'a'; Started = $true; Detail = '' }) |
            Should -BeTrue
    }
}

Describe 'Wait-FunctionAppStart.ps1' {
    BeforeAll {
        $path = Join-Path -Path $scripts -ChildPath 'Wait-FunctionAppStart.ps1'
        $script = Get-Content -Raw -LiteralPath $path
    }

    It 'only reads: it asks for the state and never for an operation of the host' {
        $script | Should -Match "admin/host/status"
        $script | Should -Not -CMatch 'POST|PUT|DELETE|synctriggers|listkeys'
        $module = Get-Content -Raw -LiteralPath (Join-Path -Path $scripts -ChildPath 'SignalLog.FunctionApps.psm1')
        $module | Should -Match '\$client\.GetAsync\('
        $module | Should -Not -Match 'PostAsync|PutAsync|DeleteAsync|SendAsync|Invoke-RestMethod|Invoke-WebRequest'
    }

    It 'fails the step that calls it when an app does not start' {
        # Azure CLI and Azure Resource Manager do not answer here, so no app can start
        $copy = Join-Path -Path $TestDrive -ChildPath 'github'
        New-Item -ItemType Directory -Path $copy | Out-Null
        Copy-Item -Path (Join-Path -Path $scripts -ChildPath '*.ps*1') -Destination $copy
        $module = Join-Path -Path $copy -ChildPath 'SignalLog.FunctionApps.psm1'
        # Port 1 of the own machine: nothing listens there, and nothing leaves the machine
        (Get-Content -Raw -LiteralPath $module).Replace('https://management.azure.com', 'http://127.0.0.1:1') |
            Set-Content -LiteralPath $module
        $numbers = Join-Path -Path $copy -ChildPath 'function-apps.settings.psd1'
        (Get-Content -Raw -LiteralPath $numbers) -replace '(TimeoutSeconds +=) 180', '$1 0' |
            Set-Content -LiteralPath $numbers
        function global:az { $global:LASTEXITCODE = 0; 'value' }
        try {
            $script = Join-Path -Path $copy -ChildPath 'Wait-FunctionAppStart.ps1'
            { & $script -Name 'app' -ResourceGroup 'rg' 6>$null } |
                Should -Throw '*check of the function apps failed*'
        }
        finally {
            Remove-Item -Path function:global:az
            Import-Module (Join-Path -Path $scripts -ChildPath 'SignalLog.FunctionApps.psm1') -Force
        }
    }

    It 'checks the keys by the status code alone, and only when the workflow asks for it' {
        $script | Should -Match '(?s)if \(\$CheckKeysRefused\).+admin/host/keys'
        $script | Should -Match '\(Get-HostAnswer -Uri \$uris @request\)\[\$app\.Name\]\.Code'
    }
}

Describe 'The check before the merge' {
    BeforeAll {
        $workflows = Join-Path -Path $root -ChildPath '.github/workflows'
        $ci = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'ci.yml')
        $functions = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'functions.yml')
        $script = Get-Content -Raw -LiteralPath (Join-Path -Path $scripts -ChildPath 'Test-FunctionAppStart.ps1')
    }

    It 'runs in the job build, which main requires, without a secret' {
        $build = [regex]::Match($ci, '(?ms)^  build:\s*$(.+?)(?=^  \S|\z)').Groups[1].Value
        $build | Should -Match 'Test-FunctionAppStart\.ps1'
        $build | Should -Not -Match 'secrets\.'
    }

    It 'publishes the apps with the command of functions.yml' {
        $functions | Should -Match 'dotnet publish "\$project" --configuration Release --output '
        $script | Should -Match 'dotnet publish \(.+\) --configuration Release --output '
    }

    It 'keeps its numbers and stand-ins in the settings file' {
        $script | Should -Match 'function-apps\.settings\.psd1'
        $settings.Worker.TimeoutSeconds | Should -BeGreaterThan 0
        $settings.Host.TimeoutSeconds |
            Should -BeGreaterThan ($settings.Host.RunningReplies * $settings.Host.PauseSeconds)
    }
}
