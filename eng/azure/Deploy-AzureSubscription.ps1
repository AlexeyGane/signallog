#Requires -Version 7.2
<#
.SYNOPSIS
    Prepares the Azure subscription of SignalLog: resource groups, tags, budget and the identities of GitHub Actions.
.DESCRIPTION
    Run by the subscription owner, signed in with the Azure CLI (az login, then az account set to the subscription)
    and with the GitHub CLI as an administrator of the repository (gh auth status).
    Deploys infra/subscription as the deployment stack stack-signallog-subscription: one resource group per environment
    of main.bicepparam, with the tags app, env and repo, and the monthly budget with alerts at 50, 80 and 100 % of
    actual cost and at 100 % of forecast cost (ADR 0000, ADR 0016). For each environment it also deploys the identity
    id-signallog-github-<env> in rg-signallog-cicd, which the jobs of the GitHub Environment <env> sign in with and
    which is Contributor on rg-signallog-<env> and may assign there the roles of the function apps, and the identity
    id-signallog-github-<env>-plan, which the jobs of <env>-plan sign in with and which may only read there and write
    the what-if results of stacks, and the identity id-signallog-github-<env>-code, which the jobs of <env>-code sign
    in with and which may only publish the code of the function apps there, list their functions and read the state of
    their hosts, and the identity id-signallog-github-<env>-web, which the jobs of <env>-web sign in with and which may
    only read the Static Web App there and its deployment token; then it writes AZURE_CLIENT_ID,
    AZURE_TENANT_ID and AZURE_SUBSCRIPTION_ID to each GitHub Environment as secrets (ADR 0004, ADR 0005, ADR 0016
    revisions 2 and 3, ADR 0023).
    The GitHub Environments must exist first: eng/github/Initialize-GitHubSettings.ps1 creates them. The script
    also registers the resource providers that infra/environment uses, and only those: GitHub Actions deploys that
    template with rights on a resource group, and registration is an action at subscription scope.
    The budget alerts go to -BudgetEmail, or else to the signed-in user; the address is passed in the environment
    variable SIGNALLOG_BUDGET_EMAIL, which main.bicepparam reads, and is not kept in the repository. When the budget
    exists already, its first day is passed in SIGNALLOG_BUDGET_START, so a later run never moves it. Safe to run
    again. With -WhatIf it changes nothing and shows what the deployment would change.
.PARAMETER BudgetEmail
    Address of the budget alerts. Defaults to the user the Azure CLI is signed in with.
.PARAMETER WhatIf
    Only shows the changes (az deployment sub what-if).
.EXAMPLE
    pwsh -File eng/azure/Deploy-AzureSubscription.ps1 -WhatIf
.EXAMPLE
    pwsh -File eng/azure/Deploy-AzureSubscription.ps1
#>
[CmdletBinding()]
param(
    [string] $BudgetEmail,
    [switch] $WhatIf
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SignalLog.Azure.psm1') -Force

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$infra = Join-Path -Path (Join-Path -Path $root -ChildPath 'infra') -ChildPath 'subscription'
$template = Join-Path -Path $infra -ChildPath 'main.bicep'
$parameters = Join-Path -Path $infra -ChildPath 'main.bicepparam'

# The stack's own metadata lives in the region of the environments (ADR 0016)
$location = 'swedencentral'
$stackName = 'stack-signallog-subscription'

# The name in infra/subscription/main.bicep; the owner created this budget by hand before the template existed
$budgetName = 'budget-signallog-monthly'

# The repository whose GitHub Environments get the identifiers of the identities
$repository = (Import-PowerShellDataFile -LiteralPath (
        Join-Path -Path (Join-Path -Path (Join-Path -Path $root -ChildPath 'eng') -ChildPath 'github') `
            -ChildPath 'repository.settings.psd1'))['Repository']
# The entries of the list environments in main.bicepparam, one per line
# The providers of the types in infra/environment, which GitHub Actions cannot register itself (ADR 0016 revision 3)
$environmentProviders = @(
    'Microsoft.ApiManagement'
    'Microsoft.DocumentDB'
    'Microsoft.Insights'
    'Microsoft.OperationalInsights'
    'Microsoft.ServiceBus'
    'Microsoft.Storage'
    'Microsoft.Web'
)
$environments = @(Select-String -LiteralPath $parameters -Pattern "^\s+'(dev|prod)'" |
        ForEach-Object { $_.Matches[0].Groups[1].Value })

function Write-Step([string] $Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string] $Text) { Write-Host "    + $Text" -ForegroundColor Green }

Write-Step '1. Sign-in to Azure and GitHub'
$account = Get-AzureAccount
Write-Ok "subscription '$($account.SubscriptionName)' ($($account.SubscriptionId)), user $($account.UserName)"
$env:SIGNALLOG_BUDGET_EMAIL = Resolve-BudgetContactEmail -Email $BudgetEmail -Account $account
Write-Ok "budget alerts go to $env:SIGNALLOG_BUDGET_EMAIL"
$env:SIGNALLOG_BUDGET_START = Get-BudgetStartDate -SubscriptionId $account.SubscriptionId -Name $budgetName
if ($env:SIGNALLOG_BUDGET_START) {
    Write-Ok "budget $budgetName exists since $env:SIGNALLOG_BUDGET_START and keeps that day"
}
else {
    Write-Ok "budget $budgetName is new and starts this month"
}
# Each environment deploys from the GitHub Environment <env>, previews pull requests from <env>-plan, gets the code
# of its function apps from <env>-code and its web UI from <env>-web (ADR 0023)
foreach ($environment in @($environments | ForEach-Object { $_; "$_-plan"; "$_-code"; "$_-web" })) {
    if (Test-GitHubEnvironment -Repository $repository -Environment $environment) {
        Write-Ok "GitHub Environment $environment exists in $repository"
    }
    elseif ($WhatIf) {
        Write-Host "    ! GitHub Environment $environment is missing; run eng/github/Initialize-GitHubSettings.ps1" `
            -ForegroundColor Yellow
    }
    else {
        throw "GitHub Environment $environment is missing in $repository; run eng/github/Initialize-GitHubSettings.ps1."
    }
}

if ($WhatIf) {
    $missing = @(Register-ResourceProvider -Namespace $environmentProviders -WhatIf)
    foreach ($name in $missing) {
        Write-Host "    ! resource provider $name would be registered" -ForegroundColor Yellow
    }
    Write-Step '2. What the deployment would change'
    Deploy-SubscriptionStack -TemplateFile $template -ParametersFile $parameters -Location $location `
        -StackName $stackName -SubscriptionId $account.SubscriptionId -WhatIf | Write-Host
    return
}

foreach ($name in @(Register-ResourceProvider -Namespace $environmentProviders)) {
    Write-Ok "resource provider $name registered"
}

Write-Step "2. Deployment stack $stackName"
Deploy-SubscriptionStack -TemplateFile $template -ParametersFile $parameters -Location $location `
    -StackName $stackName -SubscriptionId $account.SubscriptionId | Out-Null
# The stack lists what it manages: the resource groups and the budget
$resources = Invoke-AzCli @('stack', 'sub', 'show', '--name', $stackName, '--query', 'resources[].id',
    '--output', 'tsv')
foreach ($id in $resources) { Write-Ok "managed: $($id -replace '^/subscriptions/[^/]+', '')" }

Write-Step '3. Identifiers of the GitHub Actions identities in the GitHub Environments'
foreach ($identity in @(Get-StackOutput -StackName $stackName -Name 'githubIdentities')) {
    Set-GitHubEnvironmentSecret -Repository $repository -Environment $identity.environment `
        -ClientId $identity.clientId -TenantId $account.TenantId -SubscriptionId $account.SubscriptionId
    Write-Ok "$($identity.environment): secrets AZURE_*, subject $($identity.subject)"
}
