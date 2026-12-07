# Pester 5 tests for the subscription baseline (eng/azure, infra/subscription; ADR 0000, ADR 0016). The Azure CLI is
# replaced by a mock: nothing here signs in to Azure or deploys.
# Run: Invoke-Pester -Path eng/scripts/tests -Output Detailed

BeforeAll {
    # Tests run on Windows and on ubuntu-latest in CI, so paths are built without separators
    $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $azure = Join-Path -Path (Join-Path -Path $root -ChildPath 'eng') -ChildPath 'azure'
    $subscription = Join-Path -Path (Join-Path -Path $root -ChildPath 'infra') -ChildPath 'subscription'
    $template = Get-Content -Raw -LiteralPath (Join-Path -Path $subscription -ChildPath 'main.bicep')
    $parameters = Get-Content -Raw -LiteralPath (Join-Path -Path $subscription -ChildPath 'main.bicepparam')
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
