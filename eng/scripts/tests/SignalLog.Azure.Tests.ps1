# Pester 5 tests for the subscription baseline (eng/azure, infra/subscription; ADR 0000, ADR 0004, ADR 0005, ADR 0016).
# The Azure CLI and the GitHub CLI are replaced by mocks: nothing here signs in to Azure or GitHub or deploys.
# Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeAll {
    # Tests run on Windows and on ubuntu-latest in CI, so paths are built without separators
    $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $azure = Join-Path -Path (Join-Path -Path $root -ChildPath 'eng') -ChildPath 'azure'
    $subscription = Join-Path -Path (Join-Path -Path $root -ChildPath 'infra') -ChildPath 'subscription'
    $template = Get-Content -Raw -LiteralPath (Join-Path -Path $subscription -ChildPath 'main.bicep')
    $parameters = Get-Content -Raw -LiteralPath (Join-Path -Path $subscription -ChildPath 'main.bicepparam')
    $modules = Join-Path -Path $subscription -ChildPath 'modules'
    $identityModule = Get-Content -Raw -LiteralPath (Join-Path -Path $modules -ChildPath 'github-identity.bicep')
    $roleModule = Get-Content -Raw -LiteralPath (Join-Path -Path $modules -ChildPath 'role-assignment.bicep')
    Import-Module -Name (Join-Path -Path $azure -ChildPath 'SignalLog.Azure.psm1') -Force

    function New-Account([string] $UserName, [string] $UserType) {
        [pscustomobject]@{
            SubscriptionId   = '00000000-0000-0000-0000-000000000001'
            SubscriptionName = 'Test'
            TenantId         = '00000000-0000-0000-0000-000000000002'
            UserName         = $UserName
            UserType         = $UserType
        }
    }
}

Describe 'Get-AzureAccount' {
    It 'reads the subscription and the user from az account show' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            '{ "id": "sub-id", "name": "Pay-As-You-Go", "tenantId": "tenant-id",' +
            ' "user": { "name": "a@example.com", "type": "user" } }'
        }

        $account = Get-AzureAccount

        $account.SubscriptionId | Should -Be 'sub-id'
        $account.SubscriptionName | Should -Be 'Pay-As-You-Go'
        $account.UserName | Should -Be 'a@example.com'
        $account.UserType | Should -Be 'user'
    }
}

Describe 'Resolve-BudgetContactEmail' {
    It 'takes the address that was given' {
        Resolve-BudgetContactEmail -Email 'b@example.com' -Account (New-Account 'a@example.com' 'user') |
            Should -Be 'b@example.com'
    }

    It 'falls back to the signed-in user' {
        Resolve-BudgetContactEmail -Account (New-Account 'a@example.com' 'user') | Should -Be 'a@example.com'
    }

    It 'asks for an address when a service principal is signed in' {
        $principal = New-Account '11111111-2222-3333-4444-555555555555' 'servicePrincipal'

        { Resolve-BudgetContactEmail -Account $principal } | Should -Throw '*-BudgetEmail*'
    }

    It 'refuses a value that is not an address' {
        { Resolve-BudgetContactEmail -Email 'not-an-address' -Account (New-Account 'a@example.com' 'user') } |
            Should -Throw '*not one*'
    }
}

Describe 'Get-BudgetStartDate' {
    It 'returns the first day of the budget that exists' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { '2026-11-01T00:00:00Z' }

        $start = Get-BudgetStartDate -SubscriptionId 'sub-id' -Name 'budget-signallog-monthly'

        $start | Should -Be '2026-11-01T00:00:00Z'
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'rest --method get' -and
            $Arguments[$Arguments.IndexOf('--url') + 1] -like '*/sub-id/providers/Microsoft.Consumption/budgets?*' -and
            $Arguments[$Arguments.IndexOf('--query') + 1] -like "*name=='budget-signallog-monthly'*"
        }
    }

    It 'returns an empty string when there is no such budget' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { }

        Get-BudgetStartDate -SubscriptionId 'sub-id' -Name 'budget-signallog-monthly' | Should -BeExactly ''
    }
}

Describe 'Deploy-SubscriptionStack' {
    BeforeEach {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { }
        $arguments = @{
            TemplateFile   = 'main.bicep'
            ParametersFile = 'main.bicepparam'
            Location       = 'swedencentral'
            StackName      = 'stack-signallog-subscription'
        }
    }

    It 'creates the stack so that a resource that leaves the template is detached, never deleted' {
        Deploy-SubscriptionStack @arguments

        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'stack sub create' -and
            $Arguments[$Arguments.IndexOf('--action-on-unmanage') + 1] -eq 'detachAll' -and
            $Arguments[$Arguments.IndexOf('--deny-settings-mode') + 1] -eq 'none' -and
            $Arguments[$Arguments.IndexOf('--name') + 1] -eq 'stack-signallog-subscription'
        }
    }

    It 'only runs what-if with -WhatIf' {
        Deploy-SubscriptionStack @arguments -WhatIf

        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'deployment sub what-if'
        }
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 0 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'stack'
        }
    }
}

Describe 'Get-StackOutput' {
    It 'reads one output of the stack as JSON' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            '[ { "environment": "prod", "clientId": "client-id", "subject": "repo:o@1/r@2:environment:prod" } ]'
        }

        $identities = @(Get-StackOutput -StackName 'stack-signallog-subscription' -Name 'githubIdentities')

        $identities.Count | Should -Be 1
        $identities[0].clientId | Should -Be 'client-id'
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'stack sub show' -and
            $Arguments[$Arguments.IndexOf('--query') + 1] -eq 'outputs.githubIdentities.value'
        }
    }

    It 'stops when the stack has no such output' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { }

        { Get-StackOutput -StackName 'stack-signallog-subscription' -Name 'githubIdentities' } |
            Should -Throw '*no output githubIdentities*'
    }
}

Describe 'GitHub Environments' {
    It 'finds an environment of the repository by its name' {
        Mock -ModuleName SignalLog.Azure Invoke-GhCli { 'github-pages'; 'prod' }

        Test-GitHubEnvironment -Repository 'AlexeyGane/signallog' -Environment 'prod' | Should -BeTrue
        Test-GitHubEnvironment -Repository 'AlexeyGane/signallog' -Environment 'dev' | Should -BeFalse
        Should -Invoke -ModuleName SignalLog.Azure Invoke-GhCli -Times 2 -Exactly -ParameterFilter {
            ($Arguments[0..1] -join ' ') -eq 'api repos/AlexeyGane/signallog/environments'
        }
    }

    It 'writes the three identifiers as secrets of the environment, through standard input' {
        Mock -ModuleName SignalLog.Azure Invoke-GhCli { }

        Set-GitHubEnvironmentSecret -Repository 'AlexeyGane/signallog' -Environment 'prod' -ClientId 'client-id' `
            -TenantId 'tenant-id' -SubscriptionId 'sub-id'

        foreach ($pair in @(('AZURE_CLIENT_ID', 'client-id'), ('AZURE_TENANT_ID', 'tenant-id'),
                ('AZURE_SUBSCRIPTION_ID', 'sub-id'))) {
            Should -Invoke -ModuleName SignalLog.Azure Invoke-GhCli -Times 1 -Exactly -ParameterFilter {
                ($Arguments[0..2] -join ' ') -eq "secret set $($pair[0])" -and
                $Arguments[$Arguments.IndexOf('--env') + 1] -eq 'prod' -and
                $InputText -eq $pair[1] -and $pair[1] -notin $Arguments -and
                $Arguments[$Arguments.IndexOf('--repo') + 1] -eq 'AlexeyGane/signallog'
            }
        }
        Should -Invoke -ModuleName SignalLog.Azure Invoke-GhCli -Times 0 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'variable'
        }
    }
}

Describe 'GitHub Actions identity' {
    It 'names the identity id-signallog-github- and the environment (ADR 0004)' {
        $identityModule | Should -Match "name: 'id-signallog-github-\$\{environment\}'"
    }

    It 'trusts only the GitHub Environment of the same name, by the immutable subject of the repository' {
        $identityModule | Should -Match "issuer: 'https://token.actions.githubusercontent.com'"
        $identityModule | Should -Match "'api://AzureADTokenExchange'"
        $identityModule | Should -Match ("var repository = '\$\{github.owner\}@\$\{github.ownerId\}/" +
            "\$\{github.repository\}@\$\{github.repositoryId\}'")
        $identityModule | Should -Match "var subject = 'repo:\$\{repository\}:environment:\$\{environment\}'"
    }

    It 'names the IDs of the owner and the repository on GitHub' {
        $parameters | Should -Match "(?s)param github = \{\s+owner: 'AlexeyGane'\s+ownerId: 30959257\s+" +
            "repository: 'signallog'\s+repositoryId: 1428019590\s+\}"
    }

    It 'keeps the identities out of the resource groups that they deploy' {
        $template | Should -Match "var pipelineGroupName = 'rg-\$\{workload\}-cicd'"
        $template | Should -Match '(?s)module pipelineIdentities .+?scope: pipelineGroup'
    }

    It 'makes each identity Contributor on the resource group of its environment only (ADR 0005)' {
        $template | Should -Match "var contributorRoleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c'"
        $template | Should -Match '(?s)module pipelineAccess .+?scope: resourceGroups\[i\]'
        $template | Should -Not -Match 'roleAssignments@'
        $roleModule | Should -Match "targetScope = 'resourceGroup'"
        $roleModule | Should -Match "principalType: 'ServicePrincipal'"
    }
}

Describe 'Subscription baseline template' {
    It 'names each resource group rg-signallog- and the environment (ADR 0016)' {
        $template | Should -Match "name: 'rg-\$\{workload\}-\$\{environment\}'"
        $template | Should -Match "var workload = 'signallog'"
    }

    It 'tags each resource group with app, env and repo' {
        $template | Should -Match '(?s)tags: \{\s+app: workload\s+env: environment\s+repo: repository\s+\}'
    }

    It 'alerts at 50, 80 and 100 % of actual cost and at 100 % of the forecast (ADR 0000)' {
        $template | Should -Match "name: 'actual_GreaterThan_50_Percent', type: 'Actual', threshold: 50"
        $template | Should -Match "name: 'actual_GreaterThan_80_Percent', type: 'Actual', threshold: 80"
        $template | Should -Match "name: 'actual_GreaterThan_100_Percent', type: 'Actual', threshold: 100"
        $template | Should -Match "name: 'forecasted_GreaterThan_100_Percent', type: 'Forecasted', threshold: 100"
        $template | Should -Match "operator: 'GreaterThan'\s"
    }

    It 'takes over the budget that the owner created by hand, under its name' {
        $template | Should -Match "name: 'budget-\$\{workload\}-monthly'"
    }

    It 'keeps the first day of an existing budget and starts a new one this month' {
        $template | Should -Match "var startDate = empty\(budgetStartDate\) \? currentMonthStart : budgetStartDate"
        $template | Should -Match "param currentMonthStart string = '\$\{utcNow\('yyyy-MM'\)\}-01T00:00:00Z'"
        $parameters | Should -Match "param budgetStartDate = readEnvironmentVariable\('SIGNALLOG_BUDGET_START', ''\)"
    }

    It 'deploys prod only, in Sweden Central, with a budget of USD 20' {
        $parameters | Should -Match "(?s)param environments = \[\s+'prod'\s+\]"
        $parameters | Should -Match "param location = 'swedencentral'"
        $parameters | Should -Match 'param budgetAmount = 20\b'
    }

    It 'reads the budget address from the environment, not from the repository' {
        $parameters | Should -Match "readEnvironmentVariable\('SIGNALLOG_BUDGET_EMAIL'"
        $parameters | Should -Not -Match '@[a-z0-9-]+\.[a-z]'
    }
}
