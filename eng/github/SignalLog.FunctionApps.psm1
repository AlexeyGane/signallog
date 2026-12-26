#Requires -Version 7.2
<#
.SYNOPSIS
    Whether the function apps start: before the merge from their published files, and after a deployment in Azure
    (ADR 0023 revision 3).

.DESCRIPTION
    On 2026-12-25 a package update left the ingress on prod without an assembly that its worker needs. The build, the
    tests and the deployment were green, because none of them started the published app.

    Before the merge, Test-FunctionAppStart.ps1 publishes each app and starts its worker with the app settings of the
    Bicep template. A listener stands in for the Functions host: a worker that has loaded its assemblies, built its
    services and checked its settings connects to it, and a worker that cannot start ends before.

    After a deployment, Wait-FunctionAppStart.ps1 asks the Functions host of each app for its state through Azure
    Resource Manager. An app has started after several replies "Running" in a row from a host that did not restart in
    between: the host starts beside its worker, so the host of a broken app is up for moments.
#>

Set-StrictMode -Version Latest

# The variables of a developer machine that send the worker down another path than on prod: Aspire exports over OTLP
# (ADR 0028), and Azure Functions Core Tools set the environment Development
$script:LocalVariables = @('OTEL_EXPORTER_OTLP_ENDPOINT', 'AZURE_FUNCTIONS_ENVIRONMENT')

# --- The function apps in the Bicep template ---

function ConvertFrom-BicepSetting {
    <#
    .SYNOPSIS
        The name and the value of an app setting written as { name: '...', value: ... } on one line.
    .PARAMETER Text
        The line of the template.
    .PARAMETER Template
        The template that declares the variables in the name.
    .PARAMETER StandIn
        Values for the settings that Azure computes at the deployment, by the name of the setting.
    #>
    param(
        [Parameter(Mandatory)] [string] $Text,
        [Parameter(Mandatory)] [string] $Template,
        [Parameter(Mandatory)] [hashtable] $StandIn
    )
    $match = [regex]::Match($Text, "^\{ name: '(?<name>[^']+)', value: (?<value>.+) \}$")
    if (-not $match.Success) { throw "Cannot read the app setting: $Text" }

    $name = [regex]::Replace($match.Groups['name'].Value, '\$\{(\w+)\}', {
            param($part)
            $variable = [regex]::Match($Template, "(?m)^var $($part.Groups[1].Value) = '([^'`$]+)'\s*$")
            if (-not $variable.Success) { throw "Cannot read the variable $($part.Groups[1].Value) in: $Text" }
            return $variable.Groups[1].Value
        })

    # A literal is the value of prod. Anything else is an expression that only a deployment can compute
    $literal = [regex]::Match($match.Groups['value'].Value, "^'([^'`$]*)'$")
    if ($literal.Success) { return [pscustomobject]@{ Name = $name; Value = $literal.Groups[1].Value } }
    if (-not $StandIn.ContainsKey($name)) {
        throw ("The value of the app setting $name is computed at the deployment: " +
            'add a stand-in to eng/github/function-apps.settings.psd1')
    }
    return [pscustomobject]@{ Name = $name; Value = $StandIn[$name] }
}

function Get-FunctionAppDefinition {
    <#
    .SYNOPSIS
        The function apps of the environment: the project of each app and the app settings that it gets on prod.
    .DESCRIPTION
        Reads the text of the templates, so the check needs no sign-in to Azure and cannot drift from the settings of
        prod. A line that it does not understand is an error, never a setting that is left out in silence.
    .PARAMETER Environment
        The text of infra/environment/main.bicep.
    .PARAMETER Module
        The text of infra/environment/modules/function-app.bicep, with the settings that every app gets.
    .PARAMETER StandIn
        Values for the settings that Azure computes at the deployment, by the name of the setting.
    .OUTPUTS
        Name (the module of the app), Project and Settings.
    #>
    param(
        [Parameter(Mandatory)] [string] $Environment,
        [Parameter(Mandatory)] [string] $Module,
        [Parameter(Mandatory)] [hashtable] $StandIn
    )
    # A working copy on Windows has CRLF line ends
    $Environment = $Environment -replace "`r", ''
    $Module = $Module -replace "`r", ''

    $shared = @([regex]::Matches($Module, '(?m)^\s*(\{ name: .+\})$') | ForEach-Object {
            ConvertFrom-BicepSetting -Text $_.Groups[1].Value -Template $Module -StandIn $StandIn
        })
    if ($shared.Count -eq 0) { throw 'function-app.bicep has no app settings' }

    $output = [regex]::Match($Environment, '(?ms)^output functionApps .+?= \[$(.+?)^\]').Groups[1].Value
    $apps = @([regex]::Matches($output, "\{ name: (\w+)\.outputs\.name, project: '([^']+)' \}"))
    if ($apps.Count -eq 0) { throw 'main.bicep names no function apps in the output functionApps' }

    foreach ($app in $apps) {
        $name = $app.Groups[1].Value
        $call = [regex]::Match($Environment, "(?ms)^module $name 'modules/function-app\.bicep' = \{`$(.+?)^\}")
        $list = [regex]::Match($call.Groups[1].Value, '(?ms)^    appSettings: \[$(.+?)^    \]$')
        if (-not $list.Success) { throw "main.bicep has no list appSettings for the function app $name" }

        $settings = [ordered]@{}
        foreach ($setting in $shared) { $settings[$setting.Name] = $setting.Value }
        foreach ($line in $list.Groups[1].Value -split "`n") {
            $text = $line.Trim()
            if (-not $text -or $text.StartsWith('//')) { continue }
            if ($text -match '^\w+$') {
                # A setting that several apps share is a variable of the template
                $variable = [regex]::Match($Environment, "(?m)^var $text = (\{ name: .+\})$")
                if (-not $variable.Success) { throw "Cannot read the variable $text in main.bicep" }
                $text = $variable.Groups[1].Value
            }
            $setting = ConvertFrom-BicepSetting -Text $text -Template $Environment -StandIn $StandIn
            $settings[$setting.Name] = $setting.Value
        }
        [pscustomobject]@{ Name = $name; Project = $app.Groups[2].Value; Settings = $settings }
    }
}

# --- Before the merge: the worker of a published app ---

function Get-WorkerFailure {
    <# The line of the output of a worker that says why it ended: the unhandled exception, or else the last line. #>
    param([AllowEmptyString()] [AllowEmptyCollection()] [string[]] $Output)
    $lines = @($Output | Where-Object { $_ -and $_.Trim() } | ForEach-Object { $_.Trim() })
    $exception = $lines | Where-Object { $_ -like '*Unhandled exception*' } | Select-Object -First 1
    if ($exception) { return $exception }
    if ($lines.Count -gt 0) { return $lines[-1] }
    return 'it wrote no message'
}

function Test-WorkerStart {
    <#
    .SYNOPSIS
        Starts the worker of a published function app and waits until it connects to its Functions host.
    .DESCRIPTION
        A listener on a free local port takes the place of the host. The worker connects only after it has loaded its
        assemblies, built its services and checked the options with ValidateOnStart; then its process is ended. The
        connection is never answered, so no function runs and nothing leaves the machine.
    .PARAMETER Folder
        The published files of the app.
    .PARAMETER Settings
        The app settings, which the worker reads from its environment as on prod.
    .PARAMETER TimeoutSeconds
        How long the worker may take to connect.
    .PARAMETER PollMilliseconds
        How often to look for the connection.
    .OUTPUTS
        Started, Detail (the time, or why it did not start) and Output (what the worker wrote).
    #>
    param(
        [Parameter(Mandatory)] [string] $Folder,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Settings,
        [Parameter(Mandatory)] [int] $TimeoutSeconds,
        [Parameter(Mandatory)] [int] $PollMilliseconds
    )
    # The build writes the command of the worker there, and the host starts it from there
    $config = Get-Content -Raw -LiteralPath (Join-Path -Path $Folder -ChildPath 'worker.config.json') |
        ConvertFrom-Json

    # Port 0: the system picks a free one
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $process = $null
    try {
        $start = [System.Diagnostics.ProcessStartInfo]::new($config.description.defaultExecutablePath)
        $start.WorkingDirectory = $Folder
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        # The arguments of the host [azure-functions-host-worker-context]
        # https://github.com/Azure/azure-functions-host/blob/a737c7f/src/Functions.Rpc.Server/Rpc/RpcWorkerContext.cs
        foreach ($argument in @(
                $config.description.defaultWorkerPath
                '--functions-uri', "http://$($listener.LocalEndpoint)"
                '--functions-worker-id', [guid]::NewGuid().ToString()
                '--functions-request-id', [guid]::NewGuid().ToString()
                '--functions-grpc-max-message-length', [string] [int]::MaxValue
            )) { $start.ArgumentList.Add($argument) }
        foreach ($name in $script:LocalVariables) { $start.Environment.Remove($name) | Out-Null }
        foreach ($name in $Settings.Keys) { $start.Environment[$name] = [string] $Settings[$name] }

        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        $process = [System.Diagnostics.Process]::Start($start)
        # Read while the process runs: a full pipe would stop it
        $outputs = @($process.StandardOutput.ReadToEndAsync(), $process.StandardError.ReadToEndAsync())
        while (-not $listener.Pending() -and -not $process.HasExited -and
            $clock.Elapsed.TotalSeconds -lt $TimeoutSeconds) { Start-Sleep -Milliseconds $PollMilliseconds }
        $connected = $listener.Pending()
        $seconds = [math]::Round($clock.Elapsed.TotalSeconds, 1)

        $ended = $process.HasExited
        if (-not $ended) { $process.Kill($true) }
        $process.WaitForExit()
        $output = @($outputs | ForEach-Object { $_.GetAwaiter().GetResult() -split "`r?`n" })

        $detail = if ($connected) { "its worker connected after $seconds seconds" }
        elseif ($ended) { "its worker ended after $seconds seconds: $(Get-WorkerFailure -Output $output)" }
        else { "its worker did not connect within $TimeoutSeconds seconds" }
        return [pscustomobject]@{ Started = $connected; Detail = $detail; Output = $output }
    }
    finally {
        $listener.Stop()
        if ($process) { $process.Dispose() }
    }
}

# --- After a deployment: the host of an app in Azure ---

function Get-HostRuntimeUri {
    <# The address of an administrative endpoint of the Functions host behind Azure Resource Manager. #>
    param(
        [Parameter(Mandatory)] [string] $SubscriptionId,
        [Parameter(Mandatory)] [string] $ResourceGroup,
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Path
    )
    return "https://management.azure.com/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroup/providers/" +
        "Microsoft.Web/sites/$Name/hostruntime/$($Path)?api-version=2024-11-01"
}

function Get-HostAnswer {
    <#
    .SYNOPSIS
        Asks several addresses at the same time.
    .PARAMETER Uri
        The addresses by the name of the function app.
    .OUTPUTS
        By the name of the app: Code (0 without an answer) and Body.
    #>
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Uri,
        [Parameter(Mandatory)] [string] $Token,
        [Parameter(Mandatory)] [int] $TimeoutSeconds
    )
    $client = [System.Net.Http.HttpClient]::new()
    try {
        $client.Timeout = [timespan]::FromSeconds($TimeoutSeconds)
        $client.DefaultRequestHeaders.Authorization =
            [System.Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $Token)
        $requests = [ordered]@{}
        foreach ($name in $Uri.Keys) { $requests[$name] = $client.GetAsync([string] $Uri[$name]) }
        $answers = @{}
        foreach ($name in $requests.Keys) {
            $answers[$name] = try {
                $response = $requests[$name].GetAwaiter().GetResult()
                $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                [pscustomobject]@{ Code = [int] $response.StatusCode; Body = $body }
            }
            catch { [pscustomobject]@{ Code = 0; Body = $_.Exception.GetBaseException().Message } }
        }
        return $answers
    }
    finally { $client.Dispose() }
}

function ConvertFrom-HostAnswer {
    <#
    .SYNOPSIS
        What an answer of admin/host/status says about the host.
    .OUTPUTS
        Running, Instance, Uptime (milliseconds since the process of the host started) and Text for people.
    #>
    param([Parameter(Mandatory)] [object] $Answer)
    $result = [pscustomobject]@{ Running = $false; Instance = ''; Uptime = 0; Text = '' }
    if ($Answer.Code -eq 0) {
        $result.Text = "no answer: $($Answer.Body)"
        return $result
    }
    $status = try { $Answer.Body | ConvertFrom-Json -AsHashtable } catch { $null }
    if ($Answer.Code -ne 200 -or $status -isnot [System.Collections.IDictionary] -or -not $status['state']) {
        # An error of Azure Resource Manager is JSON with a code; a gateway answers with a page of HTML
        $code = if ($status -is [System.Collections.IDictionary] -and
            $status['error'] -is [System.Collections.IDictionary]) { " $($status['error']['code'])" }
        $result.Text = "HTTP $($Answer.Code)$code without a state of the host"
        return $result
    }
    $result.Running = $status['state'] -eq 'Running'
    $result.Instance = [string] $status['instanceId']
    $result.Uptime = [long] $status['processUptime']
    $errors = @($status['errors'] | Where-Object { $_ })
    $result.Text = "the host is $($status['state'])" + $(if ($errors) { ": $($errors -join ' ')" })
    return $result
}

function Wait-HostStart {
    <#
    .SYNOPSIS
        Waits until the host of every function app has answered "Running" several times in a row.
    .DESCRIPTION
        Asks all apps that have not started yet in one round, then pauses. Any other answer starts the count of an app
        again, and so does a host on the same instance that has been up for less time than at the last answer: it has
        restarted in between.
    .PARAMETER Name
        The function apps.
    .PARAMETER Settings
        RunningReplies, PauseSeconds and TimeoutSeconds.
    .PARAMETER GetAnswer
        Takes the names of the apps and returns their answers (Get-HostAnswer).
    .OUTPUTS
        Per app: Name, Started and Detail.
    #>
    param(
        [Parameter(Mandatory)] [string[]] $Name,
        [Parameter(Mandatory)] [hashtable] $Settings,
        [Parameter(Mandatory)] [scriptblock] $GetAnswer
    )
    $begin = Get-Date
    $apps = [ordered]@{}
    foreach ($app in $Name) {
        $apps[$app] = [pscustomobject]@{ Name = $app; Replies = 0; Last = $null; Started = $false; Detail = '' }
    }
    while ($true) {
        $waiting = @($apps.Values | Where-Object { -not $_.Started })
        $answers = & $GetAnswer $waiting.Name
        $seconds = [math]::Round(((Get-Date) - $begin).TotalSeconds)
        foreach ($app in $waiting) {
            $answer = ConvertFrom-HostAnswer -Answer $answers[$app.Name]
            $restarted = $app.Last -and $app.Last.Instance -eq $answer.Instance -and
                $answer.Uptime -lt $app.Last.Uptime
            $app.Replies = if (-not $answer.Running) { 0 } elseif ($restarted) { 1 } else { $app.Replies + 1 }
            $app.Last = if ($answer.Running) { $answer } else { $null }
            $app.Detail = $answer.Text + $(if ($answer.Running -and $restarted) { ', but it restarted' })
            Write-Host "$seconds s  $($app.Name): $($app.Detail) ($($app.Replies) of $($Settings.RunningReplies))"
            if ($app.Replies -ge $Settings.RunningReplies) {
                $app.Started = $true
                $app.Detail = "its host ran for $($app.Replies) replies in a row, after $seconds seconds"
            }
        }
        $open = @($apps.Values | Where-Object { -not $_.Started })
        if ($open.Count -eq 0 -or ((Get-Date) - $begin).TotalSeconds -ge $Settings.TimeoutSeconds) { break }
        Start-Sleep -Seconds $Settings.PauseSeconds
    }
    foreach ($app in $open) {
        $app.Detail = "its host did not stay up within $($Settings.TimeoutSeconds) seconds; last answer: $($app.Detail)"
    }
    return @($apps.Values | Select-Object -Property Name, Started, Detail)
}

function Get-DeploymentLogHint {
    <# The lines of a deployment log of Kudu that tell of a failed start, or nothing. Azure publishes a package that
       did not start on its test instance all the same and only the log says so; its wording is not documented. #>
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Json)
    $entries = try { @($Json | ConvertFrom-Json) } catch { @() }
    return @($entries | Where-Object { $_ -and $_.PSObject.Properties['message'] -and
            $_.message -match 'fallback|failed' } | ForEach-Object { ([string] $_.message).Trim() })
}

# --- The result of both checks ---

function Write-StartResult {
    <#
    .SYNOPSIS
        Writes one line per function app to the log and the summary of the run, and an error for each that did not
        start.
    .OUTPUTS
        True if every app started.
    #>
    param(
        [Parameter(Mandatory)] [string] $Title,
        [Parameter(Mandatory)] [object[]] $Result
    )
    $lines = @("### $Title", '', '| Function app | Started | Detail |', '|---|---|---|')
    foreach ($app in $Result) {
        # One line, and no character that ends a cell of the table
        $detail = ($app.Detail -replace '\s+', ' ').Trim()
        $lines += "| $($app.Name) | $(if ($app.Started) { 'yes' } else { '**no**' }) | $($detail -replace '\|', '\|') |"
        if ($app.Started) { Write-Host "$($app.Name) started: $detail" }
        else { Write-Host "::error::$($app.Name) does not start: $($detail -replace '%', '%25')" }
    }
    if ($env:GITHUB_STEP_SUMMARY) { Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value ($lines + '') }
    return @($Result | Where-Object { -not $_.Started }).Count -eq 0
}

Export-ModuleMember -Function Get-FunctionAppDefinition, Test-WorkerStart, Get-HostRuntimeUri, Get-HostAnswer,
    Wait-HostStart, Get-DeploymentLogHint, Write-StartResult
