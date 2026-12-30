#Requires -Version 7.2
<#
.SYNOPSIS
    Steps that prepare the Azure subscription of SignalLog (ADR 0016), used by Deploy-AzureSubscription.ps1.
.DESCRIPTION
    Every call to Azure goes through Invoke-AzCli and every call to GitHub through Invoke-GhCli, so the Pester tests
    replace the Azure CLI and the GitHub CLI with mocks.
#>

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-AzCli {
    <#
    .SYNOPSIS
        Runs the Azure CLI and returns the lines it writes to standard output.
    .DESCRIPTION
        --only-show-errors keeps warnings such as "this command is in preview" out of the way; when the CLI fails,
        the exception carries its error output.
    #>
    param([Parameter(Mandatory)] [string[]] $Arguments)
    $lines = & az @Arguments '--only-show-errors' 2>&1
    $exitCode = $LASTEXITCODE
    # 2>&1 turns each line of standard error into an ErrorRecord; the other lines are standard output
    $isError = { $_ -is [System.Management.Automation.ErrorRecord] }
    $output = @($lines | Where-Object { -not (& $isError) } | ForEach-Object { "$_" })
    if ($exitCode -ne 0) {
        $errors = @($lines | Where-Object $isError | ForEach-Object { "$_" })
        throw "az $($Arguments[0..1] -join ' ') failed with exit code $($exitCode): $($errors -join "`n")"
    }
    return $output
}

function Get-AzureAccount {
    <# The subscription and the user that the Azure CLI is signed in with. #>
    $json = (Invoke-AzCli @('account', 'show', '--output', 'json')) -join "`n"
    $account = $json | ConvertFrom-Json
    return [pscustomobject]@{
        SubscriptionId   = [string] $account.id
        SubscriptionName = [string] $account.name
        TenantId         = [string] $account.tenantId
        UserName         = [string] $account.user.name
        UserType         = [string] $account.user.type
    }
}

function Resolve-BudgetContactEmail {
    <#
    .SYNOPSIS
        The address of the budget alerts: the one given, else the signed-in user, who owns the subscription.
    .DESCRIPTION
        The address is not kept in the repository (ADR 0000). A service principal has no mailbox, so the address
        must then be given.
    #>
    param([string] $Email, [Parameter(Mandatory)] [pscustomobject] $Account)
    $address = if ($Email) { $Email } elseif ($Account.UserType -eq 'user') { $Account.UserName } else { '' }
    if ($address -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
        throw "The budget alerts need an email address; '$address' is not one. Pass -BudgetEmail."
    }
    return $address
}

function Get-BudgetStartDate {
    <#
    .SYNOPSIS
        The first day of the named budget of the subscription, or an empty string when there is no such budget.
    .DESCRIPTION
        A deployment passes it back unchanged, so running the deployment again in a later month never moves the start
        of an existing budget. The list of budgets is read, rather than the budget itself, because a missing budget
        is a normal answer here and not an error.
    #>
    param(
        [Parameter(Mandatory)] [string] $SubscriptionId,
        [Parameter(Mandatory)] [string] $Name
    )
    $url = "https://management.azure.com/subscriptions/$SubscriptionId/providers/Microsoft.Consumption/budgets" +
        '?api-version=2024-08-01'
    $query = "value[?name=='$Name'].properties.timePeriod.startDate | [0]"
    $start = ((Invoke-AzCli @('rest', '--method', 'get', '--url', $url, '--query', $query, '--output', 'tsv')) -join '')
    return $start.Trim()
}

function Deploy-SubscriptionStack {
    <#
    .SYNOPSIS
        Creates or updates the deployment stack of the subscription baseline from infra/subscription.
    .DESCRIPTION
        detachAll: a resource that leaves the template stays in Azure and is only no longer managed, so removing an
        environment from the list never deletes its resource group. No deny settings: the owner keeps full control.
        With -WhatIf it only shows what updating the stack would change: a deployment stack what-if, which leaves out
        the properties that have not changed since the last deployment of the stack and names the resources that
        would be detached. Azure keeps the result as a resource for an hour and then deletes it (ADR 0016 revision 3).
        Without -WhatIf it starts the update and reports its progress until the stack succeeds (Wait-SubscriptionStack).
    #>
    param(
        [Parameter(Mandatory)] [string] $TemplateFile,
        [Parameter(Mandatory)] [string] $ParametersFile,
        [Parameter(Mandatory)] [string] $Location,
        [Parameter(Mandatory)] [string] $StackName,
        [Parameter(Mandatory)] [string] $SubscriptionId,
        [switch] $WhatIf
    )
    if ($WhatIf) {
        $stackId = "/subscriptions/$SubscriptionId/providers/Microsoft.Resources/deploymentStacks/$StackName"
        $resultName = "$StackName-what-if-$([DateTime]::UtcNow.ToString('yyyyMMddHHmmss'))"
        return Invoke-AzCli @('stack-whatif', 'sub', 'create', '--name', $resultName, '--location', $Location,
            '--stack-id', $stackId, '--template-file', $TemplateFile, '--parameters', $ParametersFile,
            '--action-on-unmanage', 'detachAll', '--deny-settings-mode', 'none', '--retention-interval', 'PT1H')
    }
    $previous = Get-StackCorrelationId -StackName $StackName
    # The clock starts before the template goes out: the Azure CLI first builds the Bicep file and sends it
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    Write-Host '    . 00:00 building and sending the template' -ForegroundColor DarkGray
    $null = Invoke-AzCli @('stack', 'sub', 'create', '--name', $StackName, '--location', $Location,
        '--template-file', $TemplateFile, '--parameters', $ParametersFile,
        '--action-on-unmanage', 'detachAll', '--deny-settings-mode', 'none', '--yes', '--no-wait', '--output', 'none')
    Wait-SubscriptionStack -StackName $StackName -PreviousCorrelationId $previous -Clock $clock
}

function Get-StackCorrelationId {
    <#
    .SYNOPSIS
        The correlation ID of the last update of a deployment stack at subscription scope, or an empty string when
        there is no such stack.
    .DESCRIPTION
        The stack is looked up in the list of stacks, rather than read, because a missing stack is a normal answer
        here and not an error.
    #>
    param([Parameter(Mandatory)] [string] $StackName)
    $query = "[?name=='$StackName'].correlationId | [0]"
    return ((Invoke-AzCli @('stack', 'sub', 'list', '--query', $query, '--output', 'tsv')) -join '').Trim()
}

function Wait-SubscriptionStack {
    <#
    .SYNOPSIS
        Waits for the update of a deployment stack at subscription scope and reports its progress.
    .DESCRIPTION
        Every PollSeconds it reads the stack. A state counts only once the correlation ID differs from the one of the
        previous update, so a stack that still shows the success of its last update is not taken as done. While the
        stack runs, it reads the operations of the deployment that the stack creates (deploymentId) and writes each
        resource whenever its state changes; a module shows as one deployment. When there is nothing new, it writes the
        state of the stack, so a long step still shows a line every PollSeconds. It returns when the stack succeeds and
        throws with the error of Azure when the stack fails or is canceled, or when TimeoutMinutes have passed.
        Each round is two read requests to Azure Resource Manager, far below its limits.
    #>
    param(
        [Parameter(Mandatory)] [string] $StackName,
        [AllowEmptyString()] [string] $PreviousCorrelationId = '',
        [int] $PollSeconds = 10,
        [int] $TimeoutMinutes = 30,

        # Started by the caller when the time before the wait should count too
        [System.Diagnostics.Stopwatch] $Clock
    )
    $clock = if ($Clock) { $Clock } else { [System.Diagnostics.Stopwatch]::StartNew() }
    $states = @{}
    $query = '{state: provisioningState, correlationId: correlationId, deploymentId: deploymentId, error: error}'
    while ($true) {
        $elapsed = $clock.Elapsed.ToString('mm\:ss')
        $stack = (Invoke-AzCli @('stack', 'sub', 'show', '--name', $StackName, '--query', $query,
                '--output', 'json')) -join "`n" | ConvertFrom-Json
        $reported = $false
        if ($stack.correlationId -and $stack.correlationId -ne $PreviousCorrelationId) {
            if ($stack.deploymentId) {
                foreach ($operation in @(Get-DeploymentOperation -DeploymentId $stack.deploymentId)) {
                    $key = "$($operation.type)/$($operation.name)"
                    if ($states[$key] -eq $operation.state) { continue }
                    $states[$key] = $operation.state
                    $shortType = ($operation.type -split '/')[-1]
                    $line = "    . $elapsed $shortType/$($operation.name): $($operation.state)"
                    Write-Host $line -ForegroundColor DarkGray
                    $reported = $true
                }
            }
            switch ($stack.state) {
                'succeeded' {
                    Write-Host "    . $elapsed stack succeeded" -ForegroundColor DarkGray
                    return
                }
                { $_ -in 'failed', 'canceled' } {
                    $details = @($stack.error) + @($stack.error.details | Where-Object { $_ }) |
                        Where-Object { $_ } | ForEach-Object { "$($_.code): $($_.message)" }
                    throw "The deployment stack $StackName is $($stack.state): $($details -join '; ')"
                }
            }
            if (-not $reported) { Write-Host "    . $elapsed stack $($stack.state)" -ForegroundColor DarkGray }
        }
        else {
            Write-Host "    . $elapsed waiting for Azure to start the update" -ForegroundColor DarkGray
        }
        if ($clock.Elapsed.TotalMinutes -ge $TimeoutMinutes) {
            throw "The deployment stack $StackName did not finish within $TimeoutMinutes minutes."
        }
        Start-Sleep -Seconds $PollSeconds
    }
}

function Get-DeploymentOperation {
    <#
    .SYNOPSIS
        The type, name and state of each resource that a deployment at subscription scope deploys.
    .DESCRIPTION
        Only for progress: while the stack is starting, its deployment may not exist yet, so a failed read returns
        nothing and the next round tries again. The stack itself reports whether the update failed.
    #>
    param([Parameter(Mandatory)] [string] $DeploymentId)
    $query = '[?properties.targetResource != null].{type: properties.targetResource.resourceType, ' +
        'name: properties.targetResource.resourceName, state: properties.provisioningState}'
    try {
        $json = (Invoke-AzCli @('deployment', 'operation', 'sub', 'list', '--name', ($DeploymentId -split '/')[-1],
                '--query', $query, '--output', 'json')) -join "`n"
    }
    catch {
        return
    }
    if ($json.Trim()) { return $json | ConvertFrom-Json }
}

function Register-ResourceProvider {
    <#
    .SYNOPSIS
        Registers the resource providers that are not registered yet and returns the namespace of each one it
        registers. With -WhatIf it registers nothing and returns the namespaces that it would register.
    .DESCRIPTION
        A deployment registers the providers of its template only when the deployer may register them, which is an
        action at subscription scope. GitHub Actions has rights on a resource group only, so the subscription owner
        registers the providers that the environment template uses (ADR 0016 revision 3).
    #>
    param(
        [Parameter(Mandatory)] [string[]] $Namespace,
        [switch] $WhatIf
    )
    foreach ($name in $Namespace) {
        $state = "$(Invoke-AzCli @('provider', 'show', '--namespace', $name, '--query', 'registrationState',
                '--output', 'tsv') | Select-Object -First 1)".Trim()
        if ($state -eq 'Registered') { continue }
        if (-not $WhatIf) {
            Invoke-AzCli @('provider', 'register', '--namespace', $name, '--wait') | Out-Null
        }
        $name
    }
}

function Get-StackOutput {
    <#
    .SYNOPSIS
        The value of one output of a deployment stack at subscription scope, parsed from JSON.
    .DESCRIPTION
        An array comes out item by item, so @(Get-StackOutput ...) holds one element per item of the output.
    #>
    param(
        [Parameter(Mandatory)] [string] $StackName,
        [Parameter(Mandatory)] [string] $Name
    )
    $json = (Invoke-AzCli @('stack', 'sub', 'show', '--name', $StackName, '--query', "outputs.$Name.value",
            '--output', 'json')) -join "`n"
    if (-not $json.Trim()) { throw "The deployment stack $StackName has no output $Name." }
    return $json | ConvertFrom-Json
}

function Invoke-GhCli {
    <#
    .SYNOPSIS
        Runs the GitHub CLI and returns the lines it writes to standard output; throws with its error output.
    #>
    param(
        [Parameter(Mandatory)] [string[]] $Arguments,

        # Written to standard input, for values that must not appear on the command line
        [string] $InputText
    )
    $lines = if ($PSBoundParameters.ContainsKey('InputText')) { $InputText | & gh @Arguments 2>&1 }
    else { & gh @Arguments 2>&1 }
    $exitCode = $LASTEXITCODE
    $isError = { $_ -is [System.Management.Automation.ErrorRecord] }
    $output = @($lines | Where-Object { -not (& $isError) } | ForEach-Object { "$_" })
    if ($exitCode -ne 0) {
        $errors = @($lines | Where-Object $isError | ForEach-Object { "$_" })
        throw "gh $($Arguments[0..1] -join ' ') failed with exit code $($exitCode): $($errors -join "`n")"
    }
    return $output
}

function Test-GitHubEnvironment {
    <#
    .SYNOPSIS
        True when the repository has the GitHub Environment. Initialize-GitHubSettings.ps1 creates it.
    #>
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Environment
    )
    $names = Invoke-GhCli @('api', "repos/$Repository/environments", '--jq', '.environments[].name')
    return $Environment -in @($names)
}

function Set-GitHubEnvironmentSecret {
    <#
    .SYNOPSIS
        Sets the secrets AZURE_CLIENT_ID, AZURE_TENANT_ID and AZURE_SUBSCRIPTION_ID of a GitHub Environment.
    .DESCRIPTION
        They are identifiers, not credentials: a workflow signs in only through the federated credential of the
        identity, which accepts the jobs of that GitHub Environment alone. The repository is public, and so are the
        logs of its workflows; GitHub masks secrets in the logs, so the identifiers stay out of them (ADR 0016
        revision 2). gh reads each value from standard input, so it never appears on a command line.
    #>
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Environment,
        [Parameter(Mandatory)] [string] $ClientId,
        [Parameter(Mandatory)] [string] $TenantId,
        [Parameter(Mandatory)] [string] $SubscriptionId
    )
    $values = [ordered]@{
        AZURE_CLIENT_ID       = $ClientId
        AZURE_TENANT_ID       = $TenantId
        AZURE_SUBSCRIPTION_ID = $SubscriptionId
    }
    foreach ($name in $values.Keys) {
        Invoke-GhCli -Arguments @('secret', 'set', $name, '--env', $Environment, '--repo', $Repository) `
            -InputText $values[$name] | Out-Null
    }
}

function Set-ApiApplication {
    <#
    .SYNOPSIS
        Creates or updates the app registration of an API that accepts Microsoft Entra access tokens, and returns its
        client ID.
    .DESCRIPTION
        The registration accepts accounts of this directory only. Its Application ID URI is api://<client ID>; it
        asks for access tokens of version 2, whose issuer is the one that App Service authentication checks; it has
        the delegated scope user_impersonation, which the Azure CLI may request without consent, so the owner can get
        a token with az account get-access-token --scope api://<client ID>/user_impersonation. The service principal
        lets Microsoft Entra ID issue tokens for the API in this directory. Safe to run again: an existing scope keeps
        its ID. Microsoft Graph takes a new scope and the client that it preauthorizes in two requests, because a
        client can be preauthorized only for a scope that exists.
    .PARAMETER AppRole
        Optional: the value of an app role of the API, which users and applications (managed identities too) can be
        given; Microsoft Entra ID puts it in the roles claim of their tokens. An existing role keeps its ID.
    .PARAMETER AppRoleDescription
        What the app role allows; shown in Microsoft Entra ID.
    #>
    param(
        [Parameter(Mandatory)] [string] $DisplayName,
        [string] $AppRole = '',
        [string] $AppRoleDescription = ''
    )
    # The first-party application of the Azure CLI
    $azureCliAppId = '04b07795-8ddb-461a-bbee-02f9e1bf7b46'
    $scopeValue = 'user_impersonation'

    $query = '[0].{appId: appId, id: id, scopes: api.oauth2PermissionScopes, roles: appRoles}'
    $json = (Invoke-AzCli @('ad', 'app', 'list', '--display-name', $DisplayName, '--query', $query,
            '--output', 'json')) -join "`n"
    $app = if ($json.Trim()) { $json | ConvertFrom-Json } else { $null }
    if (-not $app) {
        $json = (Invoke-AzCli @('ad', 'app', 'create', '--display-name', $DisplayName, '--sign-in-audience',
                'AzureADMyOrg', '--query', '{appId: appId, id: id}', '--output', 'json')) -join "`n"
        $app = $json | ConvertFrom-Json
    }
    $scope = @($app.PSObject.Properties['scopes'] ? $app.scopes : @()) | Where-Object { $_.value -eq $scopeValue }
    $scopeId = if ($scope) { $scope.id } else { [Guid]::NewGuid().ToString() }

    $api = @{
        requestedAccessTokenVersion = 2
        oauth2PermissionScopes      = @(
            @{
                id                      = $scopeId
                value                   = $scopeValue
                type                    = 'Admin'
                isEnabled               = $true
                adminConsentDisplayName = "Access $DisplayName"
                adminConsentDescription = "Call $DisplayName as the signed-in user."
            }
        )
    }
    $url = "https://graph.microsoft.com/v1.0/applications/$($app.id)"
    $body = @{ identifierUris = @("api://$($app.appId)"); api = $api }
    if ($AppRole) {
        $role = @($app.PSObject.Properties['roles'] ? $app.roles : @()) | Where-Object { $_.value -eq $AppRole }
        $body['appRoles'] = @(
            @{
                id                 = if ($role) { $role.id } else { [Guid]::NewGuid().ToString() }
                value              = $AppRole
                displayName        = $AppRole
                description        = $AppRoleDescription
                allowedMemberTypes = @('Application', 'User')
                isEnabled          = $true
            }
        )
    }
    Invoke-GraphRequest -Method 'patch' -Url $url -Body $body
    $api['preAuthorizedApplications'] = @(@{ appId = $azureCliAppId; delegatedPermissionIds = @($scopeId) })
    Invoke-GraphRequest -Method 'patch' -Url $url -Body @{ api = $api }

    $principal = "$(Invoke-AzCli @('ad', 'sp', 'list', '--filter', "appId eq '$($app.appId)'", '--query', '[0].id',
            '--output', 'tsv') | Select-Object -First 1)".Trim()
    if (-not $principal) {
        Invoke-AzCli @('ad', 'sp', 'create', '--id', $app.appId, '--output', 'none') | Out-Null
    }
    return $app.appId
}

function Add-AppRoleAssignment {
    <#
    .SYNOPSIS
        Gives a principal, a user or a managed identity, an app role of an API, unless it has the role already.
        Returns true when it added the assignment.
    .DESCRIPTION
        Microsoft Graph keeps the assignments of an API on its service principal (appRoleAssignedTo). Tokens issued
        before the assignment don't carry the role: a client gets one with the role when it asks for a new token.
    .PARAMETER ApiClientId
        Client ID of the app registration of the API.
    .PARAMETER AppRole
        Value of the app role, for example Prices.Publish.
    .PARAMETER PrincipalId
        Object ID of the user or of the service principal of the managed identity.
    #>
    param(
        [Parameter(Mandatory)] [string] $ApiClientId,
        [Parameter(Mandatory)] [string] $AppRole,
        [Parameter(Mandatory)] [string] $PrincipalId
    )
    $json = (Invoke-AzCli @('ad', 'sp', 'list', '--filter', "appId eq '$ApiClientId'", '--query',
            '[0].{id: id, roles: appRoles}', '--output', 'json')) -join "`n"
    $api = if ($json.Trim()) { $json | ConvertFrom-Json } else { $null }
    if (-not $api) { throw "The API $ApiClientId has no service principal; run Set-ApiApplication first." }
    $role = @($api.roles) | Where-Object { $_.value -eq $AppRole }
    if (-not $role) { throw "The API $ApiClientId has no app role $AppRole." }

    $url = "https://graph.microsoft.com/v1.0/servicePrincipals/$($api.id)/appRoleAssignedTo"
    $query = "value[?principalId=='$PrincipalId' && appRoleId=='$($role.id)'].id"
    $existing = "$(Invoke-AzCli @('rest', '--method', 'get', '--url', $url, '--query', $query, '--output', 'tsv') |
        Select-Object -First 1)".Trim()
    if ($existing) { return $false }

    Invoke-GraphRequest -Method 'post' -Url $url -Body @{
        principalId = $PrincipalId
        resourceId  = $api.id
        appRoleId   = $role.id
    }
    return $true
}

function Invoke-GraphRequest {
    <#
    .SYNOPSIS
        Sends a PATCH or a POST with a JSON body to Microsoft Graph through az rest, which signs in as the current
        user.
    .DESCRIPTION
        The body goes in a file, so no quoting of the command line can change it.
    #>
    param(
        [Parameter(Mandatory)] [ValidateSet('patch', 'post')] [string] $Method,
        [Parameter(Mandatory)] [string] $Url,
        [Parameter(Mandatory)] [hashtable] $Body
    )
    $file = New-TemporaryFile
    try {
        $Body | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $file.FullName -Encoding utf8NoBOM
        Invoke-AzCli @('rest', '--method', $Method, '--url', $Url, '--headers', 'Content-Type=application/json',
            '--body', "@$($file.FullName)") | Out-Null
    }
    finally {
        Remove-Item -LiteralPath $file.FullName -ErrorAction SilentlyContinue
    }
}

function Test-TickTelemetry {
    <#
    .SYNOPSIS
        Tells from the telemetry rows of a test tick whether the requests of the ingress and of the ingestion can be
        found from its trace, and whether the ingestion dead-lettered it (Send-TestTick.ps1).
    .DESCRIPTION
        The request of the ingress is in the trace of the tick. The ingestion takes several messages in one run, so its
        request has a trace of its own and names the traces of its messages as links (ADR 0007). Each app sends its
        telemetry on its own, so the row of the ingestion can come first; an app that has just started, after a
        deployment, sends later. Complete is true only when both rows are there, so the caller keeps asking until then
        (AB#73). The rows do not tell whether the tick is stored: a run succeeds also when one of its messages is not.
        Test-StoredTick tells it. The warning about a dead-lettered message has the ID of the tick.
    #>
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Rows,
        [Parameter(Mandatory)] [string] $TickId,
        [Parameter(Mandatory)] [string] $TraceId
    )
    $deadLettered = @($Rows | Where-Object { $_.what -like "Dead-lettered message $TickId*" })
    $requests = @($Rows | Where-Object { $_.itemType -eq 'request' -and "$($_.success)" -eq 'True' })
    $ingestion = @($requests | Where-Object { $_.role -like '*ingestion*' -and "$($_.links)" -like "*$TraceId*" })
    $ingress = @($requests | Where-Object { $_.role -like '*ingress*' -and $_.operation_Id -eq $TraceId })

    return [pscustomobject]@{
        DeadLettered     = $deadLettered.Count -gt 0
        IngressRequest   = $ingress.Count -gt 0
        IngestionRequest = $ingestion.Count -gt 0
        Complete         = $ingestion.Count -gt 0 -and $ingress.Count -gt 0
    }
}

function Test-StoredTick {
    <#
    .SYNOPSIS
        Tells from an answer of GET query/v1/prices/latest whether a test tick is stored (Send-TestTick.ps1).
    .DESCRIPTION
        The ingestion writes the latest price after the history (ADR 0008), so a latest price with the event time of
        the tick, to the millisecond, means that both are stored. ConvertFrom-Json turns a time into a DateTime, so
        times are compared and not texts.
    #>
    param(
        [Parameter(Mandatory)] [object] $LatestPrices,
        [Parameter(Mandatory)] [string] $InstrumentId,
        [Parameter(Mandatory)] [DateTimeOffset] $EventTime
    )
    $found = @($LatestPrices.prices | Where-Object {
            $_.instrumentId -eq $InstrumentId -and [DateTimeOffset]$_.eventTimeUtc -eq $EventTime })

    return $found.Count -gt 0
}

Export-ModuleMember -Function @(
    'Invoke-AzCli', 'Get-AzureAccount', 'Resolve-BudgetContactEmail', 'Get-BudgetStartDate', 'Deploy-SubscriptionStack',
    'Get-StackOutput', 'Invoke-GhCli', 'Test-GitHubEnvironment', 'Set-GitHubEnvironmentSecret',
    'Register-ResourceProvider', 'Wait-SubscriptionStack', 'Set-ApiApplication', 'Add-AppRoleAssignment',
    'Test-TickTelemetry', 'Test-StoredTick'
)
