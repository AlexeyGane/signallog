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
        With -WhatIf it only shows what a subscription deployment of the same template would change.
    #>
    param(
        [Parameter(Mandatory)] [string] $TemplateFile,
        [Parameter(Mandatory)] [string] $ParametersFile,
        [Parameter(Mandatory)] [string] $Location,
        [Parameter(Mandatory)] [string] $StackName,
        [switch] $WhatIf
    )
    if ($WhatIf) {
        return Invoke-AzCli @('deployment', 'sub', 'what-if', '--location', $Location, '--name', $StackName,
            '--template-file', $TemplateFile, '--parameters', $ParametersFile)
    }
    return Invoke-AzCli @('stack', 'sub', 'create', '--name', $StackName, '--location', $Location,
        '--template-file', $TemplateFile, '--parameters', $ParametersFile,
        '--action-on-unmanage', 'detachAll', '--deny-settings-mode', 'none', '--yes', '--output', 'none')
}

function Get-StackOutput {
    <#
    .SYNOPSIS
        The value of one output of a deployment stack at subscription scope, parsed from JSON.
    #>
    param(
        [Parameter(Mandatory)] [string] $StackName,
        [Parameter(Mandatory)] [string] $Name
    )
    $json = (Invoke-AzCli @('stack', 'sub', 'show', '--name', $StackName, '--query', "outputs.$Name.value",
            '--output', 'json')) -join "`n"
    if (-not $json.Trim()) { throw "The deployment stack $StackName has no output $Name." }
    return $json | ConvertFrom-Json -NoEnumerate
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

Export-ModuleMember -Function @(
    'Invoke-AzCli', 'Get-AzureAccount', 'Resolve-BudgetContactEmail', 'Get-BudgetStartDate', 'Deploy-SubscriptionStack',
    'Get-StackOutput', 'Invoke-GhCli', 'Test-GitHubEnvironment', 'Set-GitHubEnvironmentSecret'
)
