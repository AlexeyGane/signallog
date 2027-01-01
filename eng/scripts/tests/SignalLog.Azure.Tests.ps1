# Pester 5 tests for the subscription baseline and the environment template (eng/azure, infra; ADR 0000, ADR 0004 to
# ADR 0009, ADR 0016, ADR 0023) and for the workflows iac.yml and functions.yml that deploy the environment and the
# code of its function apps.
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
    $environmentFolder = Join-Path -Path (Join-Path -Path $root -ChildPath 'infra') -ChildPath 'environment'
    $environmentModules = Join-Path -Path $environmentFolder -ChildPath 'modules'
    $environmentTemplate = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentFolder -ChildPath 'main.bicep')
    $prodParameters = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentFolder -ChildPath 'prod.bicepparam')
    $monitoring = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'monitoring.bicep')
    $storage = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'storage.bicep')
    $messaging = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'messaging.bicep')
    $alerts = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'alerts.bicep')
    $database = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'database.bicep')
    $functionApp = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'function-app.bicep')
    $apiManagement = Get-Content -Raw -LiteralPath (
        Join-Path -Path $environmentModules -ChildPath 'api-management.bicep')
    $ticksApi = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'ticks-api.bicep')
    $ticksPolicy = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'ticks-policy.xml')
    $queryApi = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'query-api.bicep')
    $queryPolicy = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'query-policy.xml')
    $staticWebApp = Get-Content -Raw -LiteralPath (
        Join-Path -Path $environmentModules -ChildPath 'static-web-app.bicep')
    $workflows = Join-Path -Path (Join-Path -Path $root -ChildPath '.github') -ChildPath 'workflows'
    $iac = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'iac.yml')
    $functions = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'functions.yml')
    $web = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'web.yml')
    $local = Join-Path -Path (Join-Path -Path $root -ChildPath 'eng') -ChildPath 'local'
    $localCosmos = Get-Content -Raw -LiteralPath (Join-Path -Path $local -ChildPath 'cosmos-config.json') |
        ConvertFrom-Json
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
            SubscriptionId = '00000000-0000-0000-0000-000000000001'
        }
    }

    It 'creates the stack so that a resource that leaves the template is detached, never deleted' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { 'old-update' } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'stack sub list'
        }
        Mock -ModuleName SignalLog.Azure Wait-SubscriptionStack { }
        Mock -ModuleName SignalLog.Azure Write-Host { }

        Deploy-SubscriptionStack @arguments

        Should -Invoke -ModuleName SignalLog.Azure Wait-SubscriptionStack -Times 1 -Exactly -ParameterFilter {
            $StackName -eq 'stack-signallog-subscription' -and $PreviousCorrelationId -eq 'old-update' -and
            $Clock.IsRunning
        }
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'stack sub create' -and
            $Arguments -contains '--no-wait' -and
            $Arguments[$Arguments.IndexOf('--action-on-unmanage') + 1] -eq 'detachAll' -and
            $Arguments[$Arguments.IndexOf('--deny-settings-mode') + 1] -eq 'none' -and
            $Arguments[$Arguments.IndexOf('--name') + 1] -eq 'stack-signallog-subscription'
        }
    }

    It 'only runs the what-if of the stack with -WhatIf, with the settings that the stack is created with' {
        Deploy-SubscriptionStack @arguments -WhatIf

        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            $stackId = '/subscriptions/00000000-0000-0000-0000-000000000001/providers/' +
                'Microsoft.Resources/deploymentStacks/stack-signallog-subscription'
            ($Arguments[0..2] -join ' ') -eq 'stack-whatif sub create' -and
            $Arguments[$Arguments.IndexOf('--stack-id') + 1] -eq $stackId -and
            $Arguments[$Arguments.IndexOf('--name') + 1] -like 'stack-signallog-subscription-what-if-*' -and
            $Arguments[$Arguments.IndexOf('--action-on-unmanage') + 1] -eq 'detachAll' -and
            $Arguments[$Arguments.IndexOf('--deny-settings-mode') + 1] -eq 'none' -and
            $Arguments[$Arguments.IndexOf('--retention-interval') + 1] -eq 'PT1H'
        }
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 0 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'stack'
        }
    }
}

Describe 'Wait-SubscriptionStack' {
    BeforeEach {
        Mock -ModuleName SignalLog.Azure Start-Sleep { }
        Mock -ModuleName SignalLog.Azure Write-Host { }
        $script:round = 0
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            $script:round++
            $id = '/subscriptions/1/providers/Microsoft.Resources/deployments/stack-signallog-subscription-123'
            switch ($script:round) {
                1 { '{ "state": "succeeded", "correlationId": "old-update", "deploymentId": null, "error": null }' }
                2 { "{ ""state"": ""deploying"", ""correlationId"": ""new-update"", ""deploymentId"": ""$id"" }" }
                default { "{ ""state"": ""succeeded"", ""correlationId"": ""new-update"", ""deploymentId"": ""$id"" }" }
            }
        } -ParameterFilter { ($Arguments[0..2] -join ' ') -eq 'stack sub show' }
        $script:listing = 0
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            $script:listing++
            $state = if ($script:listing -eq 1) { 'Running' } else { 'Succeeded' }
            '[ { "type": "Microsoft.ManagedIdentity/userAssignedIdentities", "name": "id-a",' +
            "    ""state"": ""$state"" }," +
            '  { "type": "Microsoft.Resources/resourceGroups", "name": "rg-a", "state": "Succeeded" } ]'
        } -ParameterFilter { ($Arguments[0..3] -join ' ') -eq 'deployment operation sub list' }
    }

    It 'ignores the state of the previous update and returns when the new one succeeds' {
        Wait-SubscriptionStack -StackName 'stack-signallog-subscription' -PreviousCorrelationId 'old-update'

        $script:round | Should -Be 3
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 2 -Exactly -ParameterFilter {
            ($Arguments[0..3] -join ' ') -eq 'deployment operation sub list' -and
            $Arguments[$Arguments.IndexOf('--name') + 1] -eq 'stack-signallog-subscription-123'
        }
    }

    It 'writes each resource once for every state that it reaches' {
        Wait-SubscriptionStack -StackName 'stack-signallog-subscription' -PreviousCorrelationId 'old-update'

        Should -Invoke -ModuleName SignalLog.Azure Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -like '*userAssignedIdentities/id-a: Running'
        }
        Should -Invoke -ModuleName SignalLog.Azure Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -like '*userAssignedIdentities/id-a: Succeeded'
        }
        Should -Invoke -ModuleName SignalLog.Azure Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -like '*resourceGroups/rg-a: Succeeded'
        }
    }

    It 'throws with the error of Azure when the update fails' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            '{ "state": "failed", "correlationId": "new-update", "deploymentId": null,' +
            '  "error": { "code": "DeploymentFailed",' +
            '    "message": "At least one resource deployment operation failed.",' +
            '    "details": [ { "code": "RoleAssignmentExists",' +
            '      "message": "The role assignment already exists." } ] } }'
        } -ParameterFilter { ($Arguments[0..2] -join ' ') -eq 'stack sub show' }

        { Wait-SubscriptionStack -StackName 'stack-signallog-subscription' -PreviousCorrelationId 'old-update' } |
            Should -Throw '*is failed: DeploymentFailed: *; RoleAssignmentExists: The role assignment already exists.'
    }

    It 'throws when the update takes longer than the timeout' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            '{ "state": "deploying", "correlationId": "new-update", "deploymentId": null }'
        } -ParameterFilter { ($Arguments[0..2] -join ' ') -eq 'stack sub show' }

        { Wait-SubscriptionStack -StackName 'stack-signallog-subscription' -TimeoutMinutes 0 } |
            Should -Throw '*did not finish within 0 minutes*'
    }
}

Describe 'Register-ResourceProvider' {
    BeforeEach {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { 'Registered' } -ParameterFilter {
            ($Arguments[0..1] -join ' ') -eq 'provider show' -and $Arguments[3] -eq 'Microsoft.Storage'
        }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { 'NotRegistered' } -ParameterFilter {
            ($Arguments[0..1] -join ' ') -eq 'provider show' -and $Arguments[3] -eq 'Microsoft.ServiceBus'
        }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { } -ParameterFilter { $Arguments[1] -eq 'register' }
    }

    It 'registers only the providers that are not registered yet' {
        $registered = @(Register-ResourceProvider -Namespace 'Microsoft.Storage', 'Microsoft.ServiceBus')

        $registered | Should -Be @('Microsoft.ServiceBus')
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'provider register --namespace Microsoft.ServiceBus --wait'
        }
    }

    It 'registers nothing with -WhatIf and names what it would register' {
        $missing = @(Register-ResourceProvider -Namespace 'Microsoft.Storage', 'Microsoft.ServiceBus' -WhatIf)

        $missing | Should -Be @('Microsoft.ServiceBus')
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 0 -Exactly -ParameterFilter {
            $Arguments[1] -eq 'register'
        }
    }

    It 'registers every provider of the environment template, and no other' {
        $script = Get-Content -Raw -LiteralPath (Join-Path -Path $azure -ChildPath 'Deploy-AzureSubscription.ps1')
        $listed = [regex]::Match($script, '(?s)\$environmentProviders = @\((.+?)\)').Groups[1].Value
        $names = @([regex]::Matches($listed, "'([A-Za-z.]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
        $text = $environmentTemplate + $monitoring + $storage + $messaging + $database + $functionApp +
            $apiManagement + $ticksApi + $staticWebApp
        # Microsoft.Authorization (role assignments) is registered in every subscription and cannot be unregistered
        $used = @([regex]::Matches($text, "'(Microsoft\.[A-Za-z]+)/") | ForEach-Object { $_.Groups[1].Value } |
                Where-Object { $_ -ne 'Microsoft.Authorization' } | Sort-Object -Unique)

        $names | Should -Be $used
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

    It 'returns an output of two items as two elements' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            '[ { "environment": "prod", "clientId": "deploy-id" },'
            '  { "environment": "prod-plan", "clientId": "plan-id" } ]'
        }

        $identities = @(Get-StackOutput -StackName 'stack-signallog-subscription' -Name 'githubIdentities')

        $identities.Count | Should -Be 2
        $identities.environment | Should -Be @('prod', 'prod-plan')
        $identities[1].clientId | Should -Be 'plan-id'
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

    It 'makes the deploying identity Contributor on the resource group of its environment only (ADR 0005)' {
        $template | Should -Match "var contributorRoleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c'"
        $template | Should -Match ("(?s)var deployIdentitySpecs = .+?githubEnvironment: environment\s+" +
            "assignmentName: 'github-contributor-\$\{environment\}'\s+roleId: contributorRoleId")
        $scope = "scope: resourceGroup\('rg-\$\{workload\}-\$\{identity.environment\}'\)"
        $template | Should -Match "(?s)module pipelineAccess .+?$scope"
        $template | Should -Not -Match 'roleAssignments@'
        $roleModule | Should -Match "targetScope = 'resourceGroup'"
        $roleModule | Should -Match "principalType: 'ServicePrincipal'"
    }
}

Describe 'What-if identity (ADR 0016 revision 3)' {
    It 'gives each environment a second identity, trusted by <env>-plan, that may only read and preview stacks' {
        $template | Should -Match ("(?s)var previewIdentitySpecs = .+?githubEnvironment: '\$\{environment\}-plan'\s+" +
            "assignmentName: 'github-stack-what-if-\$\{environment\}'\s+roleId: stackWhatIfRole.name")
        $role = [regex]::Match($template, "(?s)resource stackWhatIfRole .+?actions: \[(.+?)\]").Groups[1].Value
        $actions = @([regex]::Matches($role, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
        $actions | Should -Be @(
            '*/read'
            'Microsoft.Resources/deployments/whatIf/action'
            'Microsoft.Resources/deploymentStacksWhatIfResults/write'
            'Microsoft.Resources/deploymentStacksWhatIfResults/whatIf/action'
        )
        $template | Should -Match '(?s)assignableScopes: \[\s+subscription\(\).id\s+\]'
        $template | Should -Match ('var pipelineIdentitySpecs = ' +
            'concat\(deployIdentitySpecs, previewIdentitySpecs, codeIdentitySpecs, webIdentitySpecs\)')
    }

    It 'checks and fills the GitHub Environments <env>, <env>-plan, <env>-code and <env>-web' {
        $script = Get-Content -Raw -LiteralPath (Join-Path -Path $azure -ChildPath 'Deploy-AzureSubscription.ps1')
        $script | Should -Match 'ForEach-Object \{ \$_; "\$_-plan"; "\$_-code"; "\$_-web" \}'
    }
}

Describe 'Function code identity (ADR 0023)' {
    It 'gives each environment a third identity, trusted by <env>-code, with the role of the code publisher' {
        $template | Should -Match ("(?s)var codeIdentitySpecs = .+?githubEnvironment: '\$\{environment\}-code'\s+" +
            "assignmentName: 'github-function-code-\$\{environment\}'\s+roleId: functionCodePublisherRole.name")
    }

    It 'may read the apps, their hosts and the stack, publish code and list functions, and nothing else' {
        $pattern = '(?s)resource functionCodePublisherRole .+?actions: \[(.+?)\]'
        $role = [regex]::Match($template, $pattern).Groups[1].Value
        $actions = @([regex]::Matches($role, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
        $actions | Should -Be @(
            'Microsoft.Resources/subscriptions/resourceGroups/read'
            'Microsoft.Resources/deploymentStacks/read'
            'Microsoft.Web/sites/read'
            'Microsoft.Web/sites/publish/Action'
            'Microsoft.Web/sites/functions/read'
            'Microsoft.Web/sites/hostruntime/host/read'
        )
        # The keys of the host and its operations (invoke, delete, sync) have actions of their own
        $role | Should -Not -Match 'listkeys|config|write|_master|/keys/|host/action|\*'
    }

    It 'keeps the deploying identities first, where pipelineDelegation finds them by index' {
        $template | Should -Match "(?s)module pipelineDelegation .+?for \(identity, i\) in deployIdentitySpecs"
        $template | Should -Match 'concat\(deployIdentitySpecs, '
    }
}

Describe 'Workflow functions.yml (ADR 0023)' {
    It 'runs only when deploy.yml calls it, for the commit that deploy.yml names (revision 2)' {
        $functions | Should -Match '(?s)on:\s+(?:#[^\n]*\n\s+)*workflow_call:\s+inputs:\s+ref:'
        $functions | Should -Not -Match '(?m)^  (push|pull_request|workflow_dispatch|workflow_run):'
        $functions | Should -Match 'ref: \$\{\{ inputs.ref \}\}'
    }

    It 'signs in from prod-code and publishes one merge at a time' {
        $functions | Should -Match '(?m)^    environment: prod-code\s*$'
        $functions | Should -Match '(?m)^      group: functions-prod\s*$'
        $functions | Should -Match '(?m)^      cancel-in-progress: false\s*$'
        $functions | Should -Match 'id-token: write'
    }

    It 'publishes to the publish API of each app with a token for App Service, without the host keys' {
        # The comments name config-zip to say why the workflow does not use it
        $commands = ($functions -split '\n' | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
        $commands | Should -Match "outputs.functionApps.value\[\]\.\[name, project\]"
        $commands | Should -Match 'az account get-access-token --resource https://appservice.azure.com'
        $commands | Should -Match 'api/publish\?RemoteBuild=false'
        $commands | Should -Match 'api/deployments/latest'
        $commands | Should -Not -Match 'config-zip|listkeys|host-key|keys list'
    }

    It 'checks after the deployment that each app lists the functions of its package' {
        $functions | Should -Match 'functions.metadata'
        $functions | Should -Match 'az functionapp function list'
    }

    It 'checks after the list of functions that the host of each app stays up, also when it rolls back (revision 3)' {
        $functions | Should -Match ('(?s)Check that each app lists the functions of its package.+' +
            'Check that each app runs with its package.+Wait-FunctionAppStart\.ps1 .+-CheckKeysRefused')
        # The commit that a rollback deploys may be older than the script, so the script has a checkout of its own
        $functions | Should -Match '(?s)ref: \$\{\{ github\.sha \}\}\s+path: \.workflow\s+sparse-checkout: eng/github'
        $functions | Should -Match '\./\.workflow/eng/github/Wait-FunctionAppStart\.ps1'
    }

    It 'keeps the deployment log of each app, which Azure drops with the instance' {
        $functions | Should -Match 'publish/\$name\.log\.json'
        $functions | Should -Match '-LogFolder publish'
    }

    It 'runs bash with pipefail' {
        $functions | Should -Match '(?s)defaults:\s+run:\s+.*?shell: bash'
    }
}

Describe 'Web identity (AB#77)' {
    It 'gives each environment a fourth identity, trusted by <env>-web, with the role of the web publisher' {
        $template | Should -Match ("(?s)var webIdentitySpecs = .+?githubEnvironment: '\$\{environment\}-web'\s+" +
            "assignmentName: 'github-web-\$\{environment\}'\s+roleId: webPublisherRole.name")
    }

    It 'may read the Static Web Apps and the stack and list the secrets of an app, and nothing else' {
        $role = [regex]::Match($template, '(?s)resource webPublisherRole .+?actions: \[(.+?)\]').Groups[1].Value
        $actions = @([regex]::Matches($role, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
        $actions | Should -Be @(
            'Microsoft.Resources/subscriptions/resourceGroups/read'
            'Microsoft.Resources/deploymentStacks/read'
            'Microsoft.Web/staticSites/read'
            'Microsoft.Web/staticSites/listsecrets/action'
        )
        $role | Should -Not -Match 'write|resetapikey|zipdeploy|\*'
    }
}

Describe 'Workflow web.yml (ADR 0023)' {
    It 'runs only when deploy.yml calls it, for the commit that deploy.yml names (revision 2)' {
        $web | Should -Match '(?s)on:\s+(?:#[^\n]*\n\s+)*workflow_call:\s+inputs:\s+ref:'
        $web | Should -Not -Match '(?m)^  (push|pull_request|workflow_dispatch|workflow_run):'
        $web | Should -Match 'ref: \$\{\{ inputs.ref \}\}'
    }

    It 'stops when the stack lacks an output, which az prints as None in a list (AB#105)' {
        $web | Should -Match '(?s)for value in name host query demo; do\s+if \[\[ "\$\{!value\}" == None \]\]'
        $web | Should -Match '"\$token" == None'
    }

    It 'signs in from prod-web and uploads one merge at a time' {
        $web | Should -Match '(?m)^    environment: prod-web\s*$'
        $web | Should -Match '(?m)^      group: web-prod\s*$'
        $web | Should -Match '(?m)^      cancel-in-progress: false\s*$'
        $web | Should -Match 'id-token: write'
    }

    It 'reads the deployment token when it runs, masks it and keeps it out of the secrets of GitHub' {
        $web | Should -Match 'az staticwebapp secrets list --name "\$WEB_APP_NAME"'
        $web | Should -Match '::add-mask::\$token'
        $web | Should -Match 'azure_static_web_apps_api_token: \$\{\{ steps.token.outputs.token \}\}'
        $web | Should -Not -Match 'secrets\.AZURE_STATIC_WEB_APPS'
    }

    It 'uploads the build of the job with the action locked to a commit, without building again' {
        # The branch v1-self-hosted: the action has a tag v1 and a branch v1, so the runner refuses v1 (ADR 0004)
        $web | Should -Match '(?m)uses: Azure/static-web-apps-deploy@v1-self-hosted\s*$'
        $lock = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'actions.lock')
        $lock | Should -Match "'azure/static-web-apps-deploy@v1-self-hosted':\s+ref: 'v1-self-hosted'\s+commit: 'sha1-[0-9a-f]{40}'"
        $lock | Should -Not -Match "ref: 'v1'"
        $web | Should -Match '(?m)^          app_location: src/SignalLog.Web/dist\s*$'
        $web | Should -Match '(?m)^          skip_app_build: true\s*$'
        $web | Should -Match '(?m)^          production_branch: main\s*$'
    }

    It 'builds with the commit as its version and checks that the site serves that version' {
        # Not github.sha: a rollback builds an earlier commit than the one that the run started from
        $web | Should -Match '(?m)^  BUILD_SHA: \$\{\{ inputs.ref \}\}\s*$'
        $web | Should -Match 'VITE_BUILD_COMMIT: \$\{\{ env.BUILD_SHA \}\}'
        $web | Should -Match 'version.json\?run='
        $web | Should -Match '"\$served" != "\$BUILD_SHA"'
    }

    It 'reads the app from the output webApp of the stack' {
        $web | Should -Match 'outputs.webApp.value.name, outputs.webApp.value.hostName'
    }

    It 'builds the page with the Query API of the stack and checks that the API answers the site (AB#95)' {
        $web | Should -Match 'outputs.webApp.value.hostName, outputs.queryUrl.value'
        $web | Should -Match 'VITE_QUERY_URL: \$\{\{ env.QUERY_URL \}\}'
        $web | Should -Match '--header "Origin: \$origin"'
        $web | Should -Match '"\$allowed" != "\$origin"'
    }

    It 'runs bash with pipefail' {
        $web | Should -Match '(?s)defaults:\s+run:\s+.*?shell: bash'
    }
}

Describe 'Environment template (AB#65)' {
    It 'names the resources by the abbreviations of the Cloud Adoption Framework' {
        $environmentTemplate | Should -Match "workspaceName: 'log-\$\{workload\}-\$\{environment\}'"
        $environmentTemplate | Should -Match "insightsName: 'appi-\$\{workload\}-\$\{environment\}'"
        $environmentTemplate | Should -Match "name: 'st\$\{workload\}\$\{environment\}\$\{suffix\}'"
        $environmentTemplate | Should -Match "name: 'sbns-\$\{workload\}-\$\{environment\}-\$\{suffix\}'"
        $environmentTemplate | Should -Match "name: 'cosmos-\$\{workload\}-\$\{environment\}-\$\{suffix\}'"
    }

    It 'caps the ingestion of the workspace every day (ADR 0007)' {
        $monitoring | Should -Match '(?s)workspaceCapping: \{\s+dailyQuotaGb: json\(dailyCapGb\)'
        $monitoring | Should -Match 'WorkspaceResourceId: workspace.id'
        $prodParameters | Should -Match "param logDailyCapGb = '0.1'"
    }

    It 'lets only Microsoft Entra ID sign in to storage, Service Bus and Cosmos DB (ADR 0005)' {
        $storage | Should -Match 'allowSharedKeyAccess: false'
        $storage | Should -Match 'allowBlobPublicAccess: false'
        $messaging | Should -Match 'disableLocalAuth: true'
        $database | Should -Match 'disableLocalAuth: true'
        $database | Should -Match 'disableKeyBasedMetadataWriteAccess: true'
    }

    It 'creates the topic price-ticks with duplicate detection and the subscription persist (ADR 0009)' {
        $messaging | Should -Match "(?s)sku: \{\s+name: 'Standard'"
        $messaging | Should -Match "name: 'price-ticks'"
        $messaging | Should -Match "(?s)requiresDuplicateDetection: true\s+duplicateDetectionHistoryTimeWindow: 'PT10M'"
        $messaging | Should -Match "(?s)var subscriptions = \[\s+'persist'\s+\]"
    }

    It 'keeps Cosmos DB on the free tier and never above 1000 RU/s (ADR 0000, ADR 0008)' {
        $database | Should -Match 'enableFreeTier: true'
        $database | Should -Match '(?s)capacity: \{\s+totalThroughputLimit: 1000'
        $database | Should -Match "(?s)name: 'signallog'.+?throughput: throughput"
        $environmentTemplate | Should -Match '(?s)@maxValue\(1000\)\s+param cosmosThroughput int = 1000'
    }

    It 'creates exactly the containers of the local emulator, with the same keys, time to live and indexes' {
        # One line per container, so a failure shows what differs; the order of the paths has no meaning
        function Format-Container([string] $Id, [string] $Key, [string] $Ttl, [string[]] $Paths) {
            "$Id key=$Key ttl=$($Ttl ? $Ttl : 'none') paths=$(($Paths | Sort-Object) -join ',')"
        }

        $block = [regex]::Match($database, '(?ms)^var containers containerSpec\[\] = \[\s*$(.+?)^\]').Groups[1].Value
        $block = $block -replace '(?m)^\s*//.*$', ''
        $entry = "\{\s+name: '(?<id>[^']+)'\s+partitionKeyPath: '(?<key>[^']+)'\s+(defaultTtl: (?<ttl>\d+)\s+)?" +
            'includedPaths: \[(?<paths>[^\]]*)\]\s+\}'
        $found = [regex]::Matches($block, $entry)
        # Nothing but the entries is left, so none was skipped because it is written in another way
        [regex]::Replace($block, $entry, '').Trim() | Should -BeNullOrEmpty
        $azure = foreach ($match in $found) {
            $paths = [regex]::Matches($match.Groups['paths'].Value, "path: '([^']+)'").ForEach({ $_.Groups[1].Value })
            Format-Container $match.Groups['id'].Value $match.Groups['key'].Value $match.Groups['ttl'].Value $paths
        }
        $local = foreach ($container in $localCosmos.containers) {
            $ttl = $container.PSObject.Properties.Name -contains 'defaultTtl' ? $container.defaultTtl : ''
            Format-Container $container.id $container.partitionKeyPath $ttl $container.indexingPolicy.includedPaths.path
        }

        $azure | Sort-Object | Should -Be ($local | Sort-Object)
    }

    It 'gives every container the rest of the indexing policy of the local emulator' {
        $template = "(?s)indexingPolicy: \{\s+indexingMode: 'consistent'\s+automatic: true\s+" +
            'includedPaths: container\.includedPaths\s+' +
            "excludedPaths: \[\s+\{\s+path: '/\*'\s+\}\s+\]\s+\}"
        $database | Should -Match $template
        foreach ($container in $localCosmos.containers) {
            $policy = $container.indexingPolicy
            # Another part, such as compositeIndexes, needs its place in the template and in this test first
            $policy.PSObject.Properties.Name | Sort-Object |
                Should -Be @('automatic', 'excludedPaths', 'includedPaths', 'indexingMode')
            $policy.indexingMode | Should -Be 'consistent'
            $policy.automatic | Should -BeTrue
            $policy.excludedPaths.path | Should -Be @('/*')
        }
    }

    It 'leaves the time to live out for a container without one, since Cosmos DB refuses null' {
        $optional = 'container.?defaultTtl == null ? {} : { defaultTtl: container.?defaultTtl }'
        $database | Should -Match ([regex]::Escape($optional))
        $database | Should -Not -Match '(?m)^\s+defaultTtl: container\.\?defaultTtl\s*$'
    }
}

Describe 'Alerts on Service Bus (AB#112)' {
    BeforeAll {
        $alertsCall = [regex]::Match($environmentTemplate, "(?s)module alerts 'modules/alerts.bicep' = \{.+?\n\}").Value
    }

    It 'watches <Metric> of <Entities> (ADR 0009)' -ForEach @(
        @{ Metric = 'DeadletteredMessages'; Entities = 'topicName\s+replayDemoQueueName'; Threshold = '0'
            Aggregation = 'Maximum' }
        @{ Metric = 'Size'; Entities = 'topicName'; Threshold = 'topicSizeThresholdBytes'; Aggregation = 'Maximum' }
        # The smallest number in the window, so a burst that is worked off raises nothing
        @{ Metric = 'ActiveMessages'; Entities = 'topicName'; Threshold = 'waitingMessagesThreshold'
            Aggregation = 'Minimum' }
    ) {
        $rule = "(?s)metricName: '$Metric'\s+timeAggregation: '$Aggregation'\s+threshold: $Threshold\s+" +
            "entityNames: \[\s+$Entities\s+\]"
        $alerts | Should -Match $rule
    }

    It 'raises an alert at 5 MB and at 10 waiting messages' {
        $alertsCall | Should -Match 'topicSizeThresholdBytes: 5242880\r?\n'
        $alertsCall | Should -Match 'waitingMessagesThreshold: 10\r?\n'
    }

    It 'sends mail to the role Owner, so no address stands in the public repository' {
        $alerts | Should -Match "roleId: ownerRoleId"
        $alerts | Should -Match "var ownerRoleId = '8e3af657-a8ff-443c-a75c-2fe8c4bcb635'"
        $alerts | Should -Not -Match 'emailReceivers|emailAddress'
    }
}

Describe 'Limits of one run of the ingestion (AB#112)' {
    # A run that outlives the lock would write what another delivery writes too (ADR 0009, ADR 0026)
    It 'ends before the lock of the subscription' {
        $call = [regex]::Match(
            $environmentTemplate, "(?s)module ingestion 'modules/function-app.bicep' = \{.+?\n\}").Value
        $history = [timespan][regex]::Match($call, "'Persist__HistoryTimeLimit', value: '([\d:]+)'").Groups[1].Value
        $total = [timespan][regex]::Match($call, "'Persist__TotalTimeLimit', value: '([\d:]+)'").Groups[1].Value
        $lock = [System.Xml.XmlConvert]::ToTimeSpan(
            [regex]::Match($messaging, "(?s)priceTickSubscriptions .+?lockDuration: '(\w+)'").Groups[1].Value)
        $history | Should -BeGreaterThan ([timespan]::Zero)
        $total | Should -BeGreaterThan $history
        $lock | Should -BeGreaterThan $total
    }

    It 'takes at most 32 messages, as the time limits assume' {
        $path = Join-Path -Path $root -ChildPath 'src/SignalLog.Ingestion/host.json'
        $serviceBus = (Get-Content -Raw -LiteralPath $path | ConvertFrom-Json).extensions.serviceBus
        $serviceBus.maxMessageBatchSize | Should -Be 32
        $serviceBus.minMessageBatchSize | Should -Be 1
    }
}

Describe 'Static Web App (AB#76)' {
    BeforeAll {
        $webCall = [regex]::Match(
            $environmentTemplate, "(?s)module web 'modules/static-web-app.bicep' = \{.+?\n\}").Value
    }

    It 'hosts the web UI on the Free plan (ADR 0000, ADR 0015)' {
        $staticWebApp | Should -Match "(?s)sku: \{\s+name: 'Free'\s+tier: 'Free'"
        $webCall | Should -Match "name: 'stapp-\$\{workload\}-\$\{environment\}-\$\{suffix\}'"
        $webCall | Should -Match 'tags: tags'
    }

    It 'places the app in East US 2, apart from the other resources (ADR 0016 revision 6)' {
        $environmentTemplate | Should -Match "param webLocation string = 'eastus2'"
        $webCall | Should -Match 'location: webLocation'
    }

    It 'links no repository and turns the preview environments of pull requests off' {
        $staticWebApp | Should -Match "stagingEnvironmentPolicy: 'Disabled'"
        $staticWebApp | Should -Not -Match 'repositoryUrl|repositoryToken|branch:'
    }

    It 'outputs the name and the host name for web.yml, and never the deployment token' {
        $output = '(?s)output webApp \{ name: string, hostName: string \} = \{\s+name: web\.outputs\.name'
        $environmentTemplate | Should -Match $output
        $staticWebApp | Should -Match 'output hostName string = site\.properties\.defaultHostname'
        $staticWebApp + $environmentTemplate | Should -Not -Match 'listSecrets|apiKey'
    }
}

Describe 'Workflow iac.yml' {
    BeforeAll {
        # The text of a job: from its key under jobs to the next key at the same depth. The working copy on Windows
        # has CRLF, and $ in multiline mode matches only before \n, so \s* takes the \r (AB#66)
        function Get-WorkflowJob([string] $Name) {
            $pattern = '(?ms)^  ' + [regex]::Escape($Name) + ':\s*$(.+?)(?=^  \S|\z)'
            $match = [regex]::Match($iac, $pattern)
            $match.Success | Should -BeTrue -Because "iac.yml has the job $Name"

            return $match.Groups[1].Value
        }

        $whatIfJob = Get-WorkflowJob -Name 'what-if'
        $deployJob = Get-WorkflowJob -Name 'deploy'
    }

    It 'previews the stack of prod from prod-plan, with read rights on the resources' {
        $iac | Should -Match '(?s)what-if:.+?environment: prod-plan'
        $iac | Should -Match 'az stack-whatif group create'
        $iac | Should -Match '--validation-level ProviderNoRbac'
        $iac | Should -Match '--retention-interval PT1H'
        $iac | Should -Not -Match 'az deployment group what-if'
    }

    It 'deploys from main as a deployment stack after the approval on prod' {
        $iac | Should -Match '(?s)deploy:.+?environment: prod'
        $iac | Should -Match 'az stack group create'
        $iac | Should -Match '--action-on-unmanage detachAll'
    }

    It 'runs on a pull request by itself and on main only when deploy.yml calls it (ADR 0023 revision 2)' {
        $iac | Should -Match '(?s)^.*?on:\s+pull_request:\s+branches:\s+- main'
        $iac | Should -Match '(?m)^  workflow_call:\s*$'
        $iac | Should -Not -Match '(?m)^  (push|workflow_dispatch|workflow_run):'
        $whatIfJob | Should -Match 'ref: \$\{\{ inputs.ref \}\}'
        $deployJob | Should -Match 'ref: \$\{\{ inputs.ref \}\}'
    }

    It 'previews prod on every run, not only on a pull request (AB#68)' {
        $whatIfJob | Should -Not -Match '(?m)^    if:'
        $whatIfJob | Should -Match '(?m)^    environment: prod-plan\s*$'
    }

    It 'asks for the approval of prod only after the what-if of the same run (AB#68)' {
        $deployJob | Should -Match '(?m)^    needs: what-if\s*$'
        $deployJob | Should -Match "(?m)^    if: github.event_name != 'pull_request'\s*$"
        $because = 'a failed what-if must stop the run before the approval'
        $deployJob | Should -Not -Match 'always\(\)|failure\(\)|cancelled\(\)' -Because $because
    }

    It 'writes the what-if to the summary on every run and comments only on a pull request (AB#68)' {
        $summary = '(?s)- name: Write the what-if to the summary\s+(?:#[^\n]*\n\s+)?env:.+?GITHUB_STEP_SUMMARY'
        $whatIfJob | Should -Match $summary
        $whatIfJob | Should -Match 'HEAD_SHA: \$\{\{ github.event.pull_request.head.sha \|\| inputs.ref \}\}'
        $comment = "(?s)- name: Comment the what-if on the pull request\s+if: github.event_name == 'pull_request'"
        $whatIfJob | Should -Match $comment
    }

    It 'names the what-if result after the pull request or the branch (AB#68)' {
        $whatIfJob | Should -Match '--name "\$STACK-what-if-\$source-\$GITHUB_RUN_ID-\$GITHUB_RUN_ATTEMPT"'
        $whatIfJob | Should -Match 'source="\$\{source:-\$GITHUB_REF_NAME\}"'
    }

    It 'previews main in the concurrency group of the deployment and cancels only an older pull request run (AB#68)' {
        $whatIfJob | Should -Match "\|\| 'prod' \}\}"
        $whatIfJob | Should -Match "cancel-in-progress: \$\{\{ github.event_name == 'pull_request' \}\}"
        $deployJob | Should -Match '(?m)^      group: iac-prod\s*$'
        $deployJob | Should -Match '(?m)^      cancel-in-progress: false\s*$'
    }

    It 'runs bash with pipefail, so a failed az before tee fails the step' {
        $iac | Should -Match '(?s)defaults:\s+run:\s+.*?shell: bash'
    }

    It 'deploys the resources only; the code of the function apps goes with functions.yml (ADR 0023)' {
        $iac | Should -Not -Match "- 'src/\*\*'"
        $iac | Should -Not -Match 'config-zip|dotnet publish|setup-dotnet'
        $iac | Should -Match "(?s)pull_request:.+?- 'contracts/schemas/\*\*'"
    }

    It 'compiles with the Bicep version of ci.yml' {
        $ci = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'ci.yml')
        $version = [regex]::Match($ci, 'BICEP_VERSION: (v[0-9.]+)').Groups[1].Value
        $version | Should -Not -BeNullOrEmpty
        $iac | Should -Match "BICEP_VERSION: $([regex]::Escape($version))"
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

Describe 'Function apps (AB#66)' {
    BeforeAll {
        # The body of one module call of main.bicep, from its line to the next blank line followed by a comment
        function Get-ModuleCall([string] $Name) {
            [regex]::Match($environmentTemplate, "(?s)module $Name 'modules/function-app.bicep' = \{.+?\n\}").Value
        }
        $ingressCall = Get-ModuleCall 'ingress'
        $ingestionCall = Get-ModuleCall 'ingestion'
        $adaptersCall = Get-ModuleCall 'adapters'
        $roleIds = [ordered]@{}
        foreach ($match in [regex]::Matches($functionApp, "var (\w+RoleId) = '([0-9a-f-]{36})'")) {
            $roleIds[$match.Groups[1].Value] = $match.Groups[2].Value
        }
    }

    It 'runs each app on its own Flex Consumption plan with .NET 10 and a system-assigned identity (ADR 0006)' {
        $functionApp | Should -Match "(?s)sku: \{\s+name: 'FC1'\s+tier: 'FlexConsumption'"
        $functionApp | Should -Match "(?s)runtime: \{\s+name: 'dotnet-isolated'\s+version: '10.0'"
        $functionApp | Should -Match "(?s)identity: \{\s+type: 'SystemAssigned'"
        $functionApp | Should -Match "(?s)authentication: \{\s+type: 'SystemAssignedIdentity'"
        $functionApp | Should -Match "var deploymentContainerName = 'deploy-\$\{name\}'"
    }

    It 'signs the host in to storage and to Application Insights with the identity, never with a key (ADR 0005)' {
        $functionApp | Should -Match "name: 'AzureWebJobsStorage__accountName'"
        $functionApp | Should -Match "name: 'APPLICATIONINSIGHTS_AUTHENTICATION_STRING', value: 'Authorization=AAD'"
        $functionApp | Should -Not -Match 'AccountKey|listKeys|DEPLOYMENT_STORAGE_CONNECTION_STRING'
    }

    It 'names each role assignment after the app, so what-if can show it before the identity exists' {
        # \s* before the end of the line also takes the carriage return of a file with CRLF line endings
        $names = [regex]::Matches($functionApp, '(?m)^\s+name: guid\((.+)\)\s*$') |
            ForEach-Object { $_.Groups[1].Value }
        $names.Count | Should -Be 9
        foreach ($name in $names) {
            $name | Should -Match 'site\.id'
            $name | Should -Not -Match 'principalId'
        }
    }

    It 'gives each app only the roles that it needs (ADR 0005)' {
        $ingressCall | Should -Match 'serviceBusSenderTopic: messaging.outputs.topicName'
        $ingressCall | Should -Not -Match 'serviceBusReceiverSubscription|cosmosAccountName'
        $ingestionCall | Should -Match "serviceBusReceiverSubscription: '\$\{messaging.outputs.topicName\}/persist'"
        $ingestionCall | Should -Match 'cosmosAccountName: database.outputs.name'
        $ingestionCall | Should -Not -Match 'serviceBusSenderTopic'
        # The adapters receive and schedule the slots of the live demo on its queue, and nothing else of Service Bus
        # (ADR 0024)
        $adaptersCall | Should -Match 'serviceBusReceiverQueue: messaging.outputs.replayDemoQueueName'
        $adaptersCall | Should -Match 'serviceBusSenderQueue: messaging.outputs.replayDemoQueueName'
        $adaptersCall | Should -Not -Match 'serviceBusSenderTopic|serviceBusReceiverSubscription'
        # The adapters read the business day calendars and the state of the live demo, and no other container
        # (ADR 0025, ADR 0024)
        $adaptersCall | Should -Match "cosmosDataRole: 'reader'"
        $adaptersCall | Should -Match "(?s)cosmosContainerNames: \[\s+'business-calendars'\s+'demo'\s+\]"
        $adaptersCall | Should -Not -Match 'cosmosWriterContainerName'
        $functionApp | Should -Match "scope: '\$\{cosmosAccount.id\}/dbs/\$\{cosmosDatabaseName\}'"
        $containerScope = "'\$\{cosmosAccount.id\}/dbs/\$\{cosmosDatabaseName\}/colls/\$\{containerName\}'"
        $functionApp | Should -Match "scope: $containerScope"
        $functionApp | Should -Match '(?s)if \(!empty\(\s+cosmosAccountName\s+\) && empty\(cosmosContainerNames\)\)' 
    }

    It 'admits only Microsoft Entra tokens for SignalLog Ingress at the ingress' {
        $ingressCall | Should -Match 'authenticationClientId: ingressClientId'
        $ingestionCall | Should -Not -Match 'authenticationClientId'
        $adaptersCall | Should -Not -Match 'authenticationClientId'
        $functionApp | Should -Match "(?s)if \(!empty\(authenticationClientId\)\).+?name: 'authsettingsV2'"
        $functionApp | Should -Match "(?s)requireAuthentication: true\s+unauthenticatedClientAction: 'Return401'"
        $functionApp | Should -Match 'environment\(\)\.authentication\.loginEndpoint'
        $prodParameters | Should -Match "param ingressClientId = '[0-9a-f-]{36}'"
    }

    It 'deploys the replay adapter with its function disabled, so the owner turns it on for a test window (AB#67)' {
        $adaptersCall | Should -Match "name: 'AzureWebJobs.ReplayAdapter.Disabled', value: 'true'"
    }

    It 'lets GitHub Actions assign exactly the roles of the function apps to service principals' {
        $delegated = [regex]::Match($template, '(?s)var appRoleIds = \[(.+?)\]').Groups[1].Value
        $allowed = @([regex]::Matches($delegated, "'([0-9a-f-]{36})'") | ForEach-Object { $_.Groups[1].Value })
        # Cosmos DB roles are data-plane roles of the account, not Azure roles: Contributor creates them
        $needed = @($roleIds.GetEnumerator() | Where-Object { $_.Key -notlike 'cosmosData*RoleId' } |
                ForEach-Object { $_.Value })
        ($allowed | Sort-Object) | Should -Be ($needed | Sort-Object)
        $administrator = "var roleBasedAccessControlAdministratorRoleId = 'f58310d9-a9f6-439a-9e8d-f62e7b41a168'"
        $template | Should -Match ([regex]::Escape($administrator))
        $template | Should -Match "\{ principalType: 'ServicePrincipal', roleIds: appRoleIds \}"
        $template | Should -Match "(?s)module pipelineDelegation .+?for \(identity, i\) in deployIdentitySpecs"
        $roleModule | Should -Match "empty\(condition\) \? \{\} : \{ condition: condition, conditionVersion: '2.0' \}"
    }

    It 'names the project of each app in the stack, for functions.yml (ADR 0023)' {
        $environmentTemplate | Should -Match 'functions.yml publishes to them'
        $environmentTemplate | Should -Match "project: 'src/SignalLog.Ingress'"
        $environmentTemplate | Should -Match "project: 'src/SignalLog.Ingestion'"
        $environmentTemplate | Should -Match "project: 'src/SignalLog.Adapters'"
    }
}

Describe 'Query API (AB#80)' {
    BeforeAll {
        function Get-ModuleCall([string] $Name, [string] $File) {
            [regex]::Match($environmentTemplate, "(?s)module $Name 'modules/$File' = \{.+?\n\}").Value
        }
        $apiCall = Get-ModuleCall 'api' 'function-app.bicep'
        $queryCall = Get-ModuleCall 'queryApi' 'query-api.bicep'
    }

    It 'sets the instance memory of each app: 512 MB (ADR 0024)' {
        $functionApp | Should -Match '(?s)@allowed\(\[\s+512\s+2048\s+4096\s+\]\)\s+param instanceMemoryMB int'
        $functionApp | Should -Match 'instanceMemoryMB: instanceMemoryMB'
        $functionApp | Should -Not -Match 'instanceMemoryMB: \d'
        foreach ($name in @('ingress', 'adapters')) {
            Get-ModuleCall $name 'function-app.bicep' | Should -Match 'instanceMemoryMB: 512'
        }
        Get-ModuleCall 'ingestion' 'function-app.bicep' | Should -Match 'instanceMemoryMB: 512'
        $apiCall | Should -Match 'instanceMemoryMB: 512'
    }

    It 'sets the targets and the buckets of the age of a tick as app settings of the ingestion (ADR 0007)' {
        $ingestionCall = Get-ModuleCall 'ingestion' 'function-app.bicep'
        foreach ($name in @('WarmTarget', 'ColdStartTarget')) {
            $ingestionCall | Should -Match "name: 'TickAge__$name', value: '\d{2}:\d{2}:\d{2}'"
        }
        $ingestionCall | Should -Match "name: 'TickAge__BucketBounds', value: '[\d., ]+'"
    }

    It 'runs the ingestion on one instance, so the demo costs no more than its estimate (ADR 0024)' {
        Get-ModuleCall 'ingestion' 'function-app.bicep' | Should -Match 'maximumInstanceCount: 1\r?\n'
    }

    It 'runs the API on at most two instances, with only the reader role on the database (ADR 0005)' {
        $apiCall | Should -Match "name: apiName"
        $name = "var apiName = 'func-\$\{workload\}-api-\$\{environment\}-\$\{suffix\}'"
        $environmentTemplate | Should -Match $name
        $apiCall | Should -Match 'maximumInstanceCount: 2'
        $apiCall | Should -Match "cosmosDataRole: 'reader'"
        # Besides reading, it writes the state of the live demo and schedules its slots, nothing else (ADR 0024)
        $apiCall | Should -Match "cosmosWriterContainerName: 'demo'"
        $apiCall | Should -Match 'serviceBusSenderQueue: messaging.outputs.replayDemoQueueName'
        $apiCall | Should -Not -Match 'serviceBusReceiver|serviceBusSenderTopic|cosmosContainerNames'
        $writerScope = "'\$\{cosmosAccount.id\}/dbs/\$\{cosmosDatabaseName\}/colls/\$\{cosmosWriterContainerName\}'"
        $functionApp | Should -Match "(?s)resource cosmosWriter .+?cosmosDataContributorRoleId.+?scope: $writerScope"
        $functionApp | Should -Match "var cosmosDataReaderRoleId = '00000000-0000-0000-0000-000000000001'"
        $choice = "cosmosDataRole == 'reader' \? cosmosDataReaderRoleId : cosmosDataContributorRoleId"
        $functionApp | Should -Match $choice
        Get-ModuleCall 'ingestion' 'function-app.bicep' | Should -Not -Match 'cosmosDataRole'
    }

    It 'lets only the identity of the gateway call the API, with a token for SignalLog Query' {
        $apiCall | Should -Match 'authenticationClientId: queryClientId'
        $apiCall | Should -Match '(?s)authenticationAllowedPrincipalIds: \[\s+apiManagement.outputs.principalId'
        $queryPolicy | Should -Match '<authentication-managed-identity resource="__QUERY_CLIENT_ID__" />'
        $prodParameters | Should -Match "param queryClientId = '[0-9a-f-]{36}'"
        $prodParameters | Should -Not -Match "param queryClientId = '00000000-0000-0000-0000-000000000000'"
    }

    It 'publishes three anonymous GET operations under query/v1, without a subscription key' {
        $queryApi | Should -Match "path: 'query/v1'"
        $queryApi | Should -Match 'subscriptionRequired: false'
        $queryApi | Should -Match "serviceUrl: 'https://\$\{apiHostName\}/v1'"
        # The operations come from the OpenAPI document of the contract, imported whole (AB#83)
        $queryApi | Should -Match "format: 'openapi\+json'"
        $queryApi | Should -Match "value: loadTextContent\('\.\./\.\./\.\./contracts/openapi/query-v1\.json'\)"
        $queryApi | Should -Not -Match "apis/operations@"
        # A request without a required query parameter gets HTTP 400 and not HTTP 404 (AB#104)
        $queryApi | Should -Match "translateRequiredQueryParameters: 'query'"
        $document = Get-Content -Raw -LiteralPath (Join-Path $root 'contracts/openapi/query-v1.json') | ConvertFrom-Json
        $document.openapi | Should -Be '3.0.3'
        @($document.paths.PSObject.Properties.Name) | Should -Be @('/prices/latest', '/instruments/{instrumentId}/bars', '/bars')
        foreach ($path in $document.paths.PSObject.Properties) {
            @($path.Value.PSObject.Properties.Name) | Should -Be @('get') -Because "$($path.Name) only reads"
        }
        $environmentTemplate | Should -Match 'output queryUrl string = queryApi.outputs.queryUrl'
    }

    It 'allows CORS only for the web UI and the local Vite server, as the first policy' {
        $origins = "(?s)allowedOrigins: \[\s+'https://\$\{web.outputs.hostName\}'\s+'http://localhost:5173'\s+\]"
        $queryCall | Should -Match $origins
        $queryPolicy | Should -Not -Match '<origin>\*</origin>'
        $queryPolicy | Should -Match '<cors allow-credentials="false" terminate-unmatched-request="true">'
        $cors = $queryPolicy.IndexOf('<cors ')
        $cors | Should -BeGreaterThan 0
        $cors | Should -BeLessThan $queryPolicy.IndexOf('<authentication-managed-identity')
        $methods = '(?s)<allowed-methods preflight-result-max-age="3600">\s+<method>GET</method>\s+</allowed-methods>'
        $queryPolicy | Should -Match $methods
    }

    It 'refuses a request with bad parameters at the gateway, after CORS and before the backend (AB#83)' {
        $validate = '<validate-parameters specified-parameter-action="prevent" unspecified-parameter-action="ignore" />'
        $queryPolicy | Should -Match ([regex]::Escape($validate))
        $at = $queryPolicy.IndexOf('<validate-parameters')
        $at | Should -BeGreaterThan $queryPolicy.IndexOf('</cors>')
        $at | Should -BeLessThan $queryPolicy.IndexOf('<authentication-managed-identity')
    }

    It 'caps the calls in flight to the backend, since Consumption counts no key per caller (ADR 0024)' {
        $limit = '(?s)<limit-concurrency key="query-v1" max-count="__MAX_CONCURRENCY__">\s+<forward-request'
        $queryPolicy | Should -Match $limit
        foreach ($placeholder in @('__ORIGINS__', '__QUERY_CLIENT_ID__', '__MAX_CONCURRENCY__')) {
            $queryApi | Should -Match "'$placeholder'"
        }
    }

    It 'has functions.yml publish the code of the API to its app (AB#81)' {
        $environmentTemplate | Should -Match "\{ name: api\.outputs\.name, project: 'src/SignalLog\.Api' \}"
    }

    It 'has a script that creates the app registration SignalLog Query' {
        $script = Get-Content -Raw -LiteralPath (Join-Path -Path $azure -ChildPath 'Initialize-QueryApplication.ps1')
        $script | Should -Match "Set-ApiApplication -DisplayName 'SignalLog Query'"
        $script | Should -Match 'param queryClientId'
    }
}

Describe 'API Management (AB#67)' {
    BeforeAll {
        function Get-ModuleCall([string] $Name, [string] $File) {
            [regex]::Match($environmentTemplate, "(?s)module $Name 'modules/$File' = \{.+?\n\}").Value
        }
        $ingressCall = Get-ModuleCall 'ingress' 'function-app.bicep'
        $ingestionCall = Get-ModuleCall 'ingestion' 'function-app.bicep'
        $adaptersCall = Get-ModuleCall 'adapters' 'function-app.bicep'
        $gatewayCall = Get-ModuleCall 'apiManagement' 'api-management.bicep'
        $apiCall = Get-ModuleCall 'ticksApi' 'ticks-api.bicep'
    }

    It 'runs the gateway on the Consumption tier with a system-assigned identity (ADR 0000, ADR 0010)' {
        $apiManagement | Should -Match "(?s)sku: \{\s+name: 'Consumption'\s+capacity: 0"
        $apiManagement | Should -Match "(?s)identity: \{\s+type: 'SystemAssigned'"
        $gatewayCall | Should -Match "name: 'apim-\$\{workload\}-\$\{environment\}-\$\{suffix\}'"
    }

    It 'validates ticks against the schema file of the contract, which the ingress embeds too' {
        $apiManagement | Should -Match "schemaType: 'json'"
        $schemaFile = "'\.\./\.\./\.\./contracts/schemas/price-tick/v1\.json'"
        $apiManagement | Should -Match "document: loadJsonContent\($schemaFile\)"
        $schema = Join-Path -Path (Join-Path -Path (Join-Path -Path (Join-Path -Path $root -ChildPath 'contracts') `
                        -ChildPath 'schemas') -ChildPath 'price-tick') -ChildPath 'v1.json'
        Test-Path -LiteralPath $schema | Should -BeTrue
    }

    It 'checks an envelope only as a list with the most ticks that the adapters pack (ADR 0026)' {
        $schemaFile = "'\.\./\.\./\.\./contracts/schemas/price-tick-envelope/v1\.json'"
        $document = "(?s)document: union\(loadJsonContent\($schemaFile\), \{\s+maxItems: envelopeMaxTicks"
        $apiManagement | Should -Match $document
        $contracts = Join-Path -Path (Join-Path -Path $root -ChildPath 'contracts') -ChildPath 'schemas'
        $file = Join-Path -Path (Join-Path -Path $contracts -ChildPath 'price-tick-envelope') -ChildPath 'v1.json'
        $schema = Get-Content -Raw -LiteralPath $file | ConvertFrom-Json
        $schema.type | Should -Be 'array'
        $schema.minItems | Should -Be 1
        # Nothing about the ticks themselves: one bad tick would refuse its neighbours
        $schema.items.PSObject.Properties.Name | Should -Be @('type')

        $environmentTemplate | Should -Match 'param envelopeMaxTicks int = 100'
        $gatewayCall | Should -Match 'envelopeMaxTicks: envelopeMaxTicks'
        $adaptersCall | Should -Match "\{ name: 'Demo__EnvelopeMaxTicks', value: string\(envelopeMaxTicks\) \}"
        $adaptersCall | Should -Match "\{ name: 'Demo__EnvelopeInterval', value: '00:00:00.250' \}"
    }

    It 'lets no larger body through the gateway than the ingestion takes' {
        $environmentTemplate | Should -Match '(?s)@maxValue\(102400\)\s+param maxRequestBytes int = 65536'
        $environmentTemplate | Should -Match "name: 'Persist__MaxBodyBytes', value: '102400'"
        $ticksApi | Should -Match '__MAX_REQUEST_BYTES__: string\(maxRequestBytes\)'
    }

    It 'publishes the readers of an envelope before its senders' {
        $order = [regex]::Matches(
            [regex]::Match($environmentTemplate, '(?s)output functionApps .+?\n\]').Value,
            "project: 'src/SignalLog\.(\w+)'").ForEach({ $_.Groups[1].Value })
        $order.IndexOf('Ingress') | Should -BeLessThan $order.IndexOf('Adapters')
        $order.IndexOf('Ingestion') | Should -BeLessThan $order.IndexOf('Adapters')
    }

    It 'publishes POST /v1/ticks without a subscription key, which would be a shared secret (ADR 0005)' {
        $ticksApi | Should -Match "path: 'v1'"
        $ticksApi | Should -Match 'subscriptionRequired: false'
        $ticksApi | Should -Match "(?s)method: 'POST'\s+urlTemplate: '/ticks'"
        $ticksApi | Should -Match "serviceUrl: 'https://\$\{ingressHostName\}/v1'"
        $ticksApi | Should -Match "contentType: 'application/cloudevents\+json'"
        $ticksApi | Should -Match "contentType: 'application/cloudevents-batch\+json'"
        $ticksApi | Should -Match "loadTextContent\('ticks-policy.xml'\)"
    }

    It 'checks the token and its app role, then the body, then signs in to the ingress, in this order' {
        $token = $ticksPolicy.IndexOf('<validate-azure-ad-token tenant-id="__TENANT_ID__">')
        $content = $ticksPolicy.IndexOf('<validate-content unspecified-content-type-action="prevent"')
        $identity = $ticksPolicy.IndexOf('<authentication-managed-identity resource="__INGRESS_CLIENT_ID__" />')
        $token | Should -BeGreaterThan 0
        $content | Should -BeGreaterThan $token
        $identity | Should -BeGreaterThan $content
        $ticksPolicy | Should -Match '(?s)<claim name="roles" match="any">\s+<value>Prices.Publish</value>'
        $ticksPolicy | Should -Match '<audience>api://__API_CLIENT_ID__</audience>'
        $ticksPolicy | Should -Match 'max-size="__MAX_REQUEST_BYTES__"'
        $tick = 'type="application/cloudevents\+json" validate-as="json" schema-id="__SCHEMA_ID__" action="prevent"'
        $envelope = 'type="application/cloudevents-batch\+json" validate-as="json" ' +
            'schema-id="__ENVELOPE_SCHEMA_ID__" action="prevent"'
        $ticksPolicy | Should -Match $tick
        $ticksPolicy | Should -Match $envelope
        # The template gives a value to every placeholder of the policy, and to nothing else
        $used = [regex]::Matches($ticksPolicy, '__[A-Z_]+?__').Value | Sort-Object -Unique
        $given = [regex]::Matches($ticksApi, '(?m)^  (__[A-Z_]+?__): ').ForEach({ $_.Groups[1].Value }) | Sort-Object
        $given | Should -Be $used
    }

    It 'lets only the identity of the gateway call the ingress (ADR 0005)' {
        $ingressCall | Should -Match '(?s)authenticationAllowedPrincipalIds: \[\s+apiManagement.outputs.principalId'
        $functionApp | Should -Match '(?s)defaultAuthorizationPolicy: \{\s+allowedPrincipals: \{\s+identities:'
        $apiCall | Should -Match 'ingressHostName: ingress.outputs.hostName'
        $apiCall | Should -Match 'ingressClientId: ingressClientId'
    }

    It 'sends the adapters through the gateway with a token for SignalLog Ingestion API' {
        $adaptersCall | Should -Match "name: 'Ingress__BaseAddress', value: '\$\{apiManagement.outputs.gatewayUrl\}/'"
        $adaptersCall | Should -Match "name: 'Ingress__Audience', value: 'api://\$\{ingestionApiClientId\}'"
        $environmentTemplate | Should -Match 'output ticksUrl string = ticksApi.outputs.ticksUrl'
    }

    It 'names the real client ID of SignalLog Ingestion API in prod' {
        $prodParameters | Should -Match "param ingestionApiClientId = '[0-9a-f-]{36}'"
        $prodParameters | Should -Not -Match "param ingestionApiClientId = '00000000-0000-0000-0000-000000000000'"
    }
}

Describe 'Telemetry of the function apps in Azure (ADR 0007 revision 1)' {
    BeforeAll {
        # Name and value of each app setting in a piece of Bicep
        function Get-Setting([string] $Text) {
            $settings = @{}
            [regex]::Matches($Text, "name: '([^']+)', value: '([^']*)'") |
                ForEach-Object { $settings[$_.Groups[1].Value] = $_.Groups[2].Value }

            return $settings
        }
        $telemetry = Get-Setting ([regex]::Match($functionApp, '(?s)var telemetrySettings = \[.+?\n\]').Value)
        $hostLevel = 'AzureFunctionsJobHost__logging__logLevel__'
        $sampling = '${samplingSettings}__'
        $apps = @{}
        foreach ($name in @('ingress', 'ingestion', 'adapters', 'api')) {
            $apps[$name] = [regex]::Match($environmentTemplate,
                "(?s)module $name 'modules/function-app.bicep' = \{.+?\n\}").Value
        }
    }

    It 'gives the settings to every function app' {
        $functionApp | Should -Match '(?s)appSettings: concat\(.+?\],\s+telemetrySettings,\s+appSettings\s+\)'
        $functionApp |
            Should -Match "samplingSettings = 'AzureFunctionsJobHost__logging__applicationInsights__samplingSettings'"
    }

    It 'gives no app setting a name over 100 characters, with which App Service refuses later changes' {
        $prefix = [regex]::Match($functionApp, "var samplingSettings = '([^']+)'").Groups[1].Value
        $names = [regex]::Matches("$functionApp`n$environmentTemplate", "\{ name: '([^']+)', value: ") |
            ForEach-Object { $_.Groups[1].Value.Replace('${samplingSettings}', $prefix) }
        $names | Should -Contain "${prefix}__maxTelemetryItemsPerSecond"
        $names | Where-Object { $_.Length -gt 100 } | Should -BeNullOrEmpty
    }

    It 'writes warnings and errors only, apart from the requests and the counts of the host' {
        $telemetry['Logging__LogLevel__Default'] | Should -Be 'Warning'
        $telemetry["${hostLevel}default"] | Should -Be 'Warning'
        $telemetry["${hostLevel}Host.Results"] | Should -Be 'Information'
        $telemetry["${hostLevel}Host.Aggregator"] | Should -Be 'Information'
    }

    It 'samples only requests, so exceptions, warnings and dead-letter events are never dropped' {
        $telemetry["${sampling}includedTypes"] | Should -BeExactly 'Request'
        $telemetry.Keys | Should -Not -Contain "${sampling}excludedTypes"
        [double]::Parse($telemetry["${sampling}maxTelemetryItemsPerSecond"], [cultureinfo]::InvariantCulture) |
            Should -BeLessOrEqual 1
        [timespan]$telemetry["${sampling}evaluationInterval"] | Should -BeLessOrEqual ([timespan]'00:01:00')
    }

    It 'sets no lower level for <_>, which would log a record per tick' -ForEach @('ingress', 'ingestion', 'adapters') {
        $apps[$_] | Should -Match 'instanceMemoryMB'
        $apps[$_] | Should -Not -Match 'LogLevel'
    }

    It 'keeps the request units of the reads of bars in the logs of the API, and nothing of each poll of prices' {
        $levels = @((Get-Setting $apps['api']).Keys | Where-Object { $_ -match 'LogLevel' })
        $levels.Count | Should -Be 3
        $levels | Should -Contain "${hostLevel}Function.GetBars.User"
        $levels | Should -Contain "${hostLevel}Function.GetBarSeries.User"
        $levels | Should -Contain 'Logging__LogLevel__SignalLog.Api'
    }

    It 'leaves host.json alone, so a local run under Aspire keeps all its telemetry (ADR 0028)' {
        foreach ($app in @('Ingress', 'Ingestion', 'Adapters', 'Api')) {
            $hostFile = Get-Content -Raw -LiteralPath (Join-Path -Path $root -ChildPath "src/SignalLog.$app/host.json")
            $names = ($hostFile | ConvertFrom-Json).PSObject.Properties.Name
            $names | Should -Not -Contain 'logging'
            $names | Should -Not -Contain 'telemetryMode'
        }
    }
}

Describe 'The .NET packages of the function apps' {
    It 'stay on the major version of .NET that the apps run on' {
        $dotnet = [int][regex]::Match($functionApp, "version: '(\d+)\.0'").Groups[1].Value
        $packages = Get-Content -Raw -LiteralPath (Join-Path -Path $root -ChildPath 'Directory.Packages.props')
        $pattern = 'Include="((?:Microsoft\.Extensions|Microsoft\.Bcl|System)\.[^"]+)" Version="(\d+)\.'
        $found = @([regex]::Matches($packages, $pattern) |
                Where-Object { $_.Groups[1].Value -notlike '*.Testing' })
        $found.Count | Should -BeGreaterThan 0
        foreach ($package in $found) {
            [int]$package.Groups[2].Value | Should -BeLessOrEqual $dotnet -Because $package.Groups[1].Value
        }
    }

    It 'get no pull request of Dependabot for the next major version' {
        $dependabot = Get-Content -Raw -LiteralPath (Join-Path -Path $root -ChildPath '.github/dependabot.yml')
        foreach ($name in @('Microsoft.Extensions.*', 'Microsoft.Bcl.*', 'System.*')) {
            $dependabot | Should -Match ('dependency-name: "' + [regex]::Escape($name) +
                '"\s+update-types: \["version-update:semver-major"\]')
        }
    }
}

Describe 'Data readers (AB#69)' {
    BeforeAll {
        $dataReaders = Get-Content -Raw -LiteralPath (
            Join-Path -Path $environmentModules -ChildPath 'data-readers.bicep')
        $readersCall = [regex]::Match($environmentTemplate,
            "(?s)module dataReaders 'modules/data-readers.bicep' = \{.+?\n\}").Value
        $receiverRoleId = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'
    }

    It 'takes the object IDs of the people who read the data, none by default' {
        $environmentTemplate | Should -Match 'param dataReaderPrincipalIds string\[\] = \[\]'
        $readersCall | Should -Match 'principalIds: dataReaderPrincipalIds'
        $readersCall | Should -Match 'cosmosAccountName: database.outputs.name'
        $readersCall | Should -Match 'serviceBusNamespaceName: messaging.outputs.name'
    }

    It 'names the owner as the one reader of prod' {
        $owner = [regex]::Match($prodParameters, '(?s)param dataReaderPrincipalIds = \[(.+?)\]').Groups[1].Value
        @([regex]::Matches($owner, "'([0-9a-f-]{36})'")).Count | Should -Be 1
    }

    It 'gives each reader Cosmos DB Built-in Data Reader on the whole account' {
        $dataReaders | Should -Match "var cosmosDataReaderRoleId = '00000000-0000-0000-0000-000000000001'"
        $dataReaders | Should -Match "sqlRoleAssignments@[0-9-]+' = \[\s+for principalId in principalIds:"
        $dataReaders | Should -Match ([regex]::Escape(
                "roleDefinitionId: '`${cosmosAccount.id}/sqlRoleDefinitions/`${cosmosDataReaderRoleId}'"))
        $dataReaders | Should -Match '(?m)^\s+scope: cosmosAccount\.id\s*$'
        $dataReaders | Should -Not -Match '0000-000000000002'
    }

    It 'gives each reader Azure Service Bus Data Receiver on the namespace, as a user' {
        $dataReaders | Should -Match "var serviceBusDataReceiverRoleId = '$receiverRoleId'"
        $dataReaders | Should -Match "roleAssignments@[0-9-]+' = \[\s+for principalId in principalIds:"
        $dataReaders | Should -Match '(?m)^\s+scope: namespace\s*$'
        $dataReaders | Should -Match "principalType: 'User'"
    }

    It 'names each assignment after the resource, the reader and the role, so what-if can show it' {
        $dataReaders | Should -Match 'name: guid\(cosmosAccount\.id, principalId, cosmosDataReaderRoleId\)'
        $dataReaders | Should -Match 'name: guid\(namespace\.id, principalId, serviceBusDataReceiverRoleId\)'
    }

    It 'lets GitHub Actions give a user only Azure Service Bus Data Receiver (ADR 0005 revision 3)' {
        $userRoles = [regex]::Match($template, '(?s)var userRoleIds = \[(.+?)\]').Groups[1].Value
        @([regex]::Matches($userRoles, "'([0-9a-f-]{36})'") | ForEach-Object { $_.Groups[1].Value }) |
            Should -Be @($receiverRoleId)
        $template | Should -Match "\{ principalType: 'User', roleIds: userRoleIds \}"
        $rules = [regex]::Match($template,
            '(?s)var delegationRules delegationRuleSpec\[\] = \[(.+?)\n\]').Groups[1].Value
        @([regex]::Matches($rules, 'principalType:')).Count | Should -Be 2
        $template | Should -Not -Match "principalType: 'Group'"
        # Each clause checks the role and the principal type of the same assignment, for adding and for removing
        $template | Should -Match "ForAnyOfAnyValues:GuidEquals \{\$\{join\(rule\.roleIds, ', '\)\}\}"
        $template | Should -Match "ForAnyOfAnyValues:StringEqualsIgnoreCase \{\\'\$\{rule\.principalType\}\\'\}"
        $template | Should -Match "delegationClause\('write', 'Request', assignmentAttribute, delegationRules\)"
        $template | Should -Match "delegationClause\('delete', 'Resource', assignmentAttribute, delegationRules\)"
    }

    It 'keeps the token for the gateway requests out of the repository' {
        $http = Get-Content -Raw -LiteralPath (Join-Path -Path $azure -ChildPath 'gateway.http')
        $http | Should -Match 'Authorization: Bearer \{\{\$dotenv GATEWAY_TOKEN\}\}'
        $http | Should -Not -Match 'eyJ'
        $helper = Get-Content -Raw -LiteralPath (Join-Path -Path $azure -ChildPath 'Update-GatewayToken.ps1')
        $helper | Should -Match "Join-Path -Path \`$PSScriptRoot -ChildPath '\.env'"
        $ignore = Get-Content -Raw -LiteralPath (Join-Path -Path $root -ChildPath '.gitignore')
        $ignore | Should -Match '(?m)^\*\.env\s*$'
    }
}

Describe 'Test-TickTelemetry' {
    # The rows of the test tick of AB#112 on 2026-12-29: one run of the ingestion took both test messages, so its request
    # had a trace of its own with a link to each of theirs
    BeforeAll {
        $tickId = '01a2c1ea-3c0e-7d2b-9f64-0b7f6d1f2a11'
        $traceId = '6545cb8acde1440db8b32345f24b30d1'
        $links = '[{"operation_Id":"83622d141d65424684393eec522deca2","id":"e38bfcc9056f46c2"},' +
            "{`"operation_Id`":`"$traceId`",`"id`":`"a1b2c3d4e5f60718`"}]"
        $ingestion = [pscustomobject]@{
            itemType = 'request'; role = 'func-signallog-ingestion-prod-kftewi'; success = 'True'
            what     = 'PersistTick'; operation_Id = '7ef3684dee8f5306538cf7ee5fccd10b'; links = $links
        }
        $ingress = [pscustomobject]@{
            itemType = 'request'; role = 'func-signallog-ingress-prod-kftewi'; success = 'True'
            what     = 'IngestTick'; operation_Id = $traceId; links = ''
        }
    }

    It 'is complete with the ingress in the trace and the ingestion linked to it' {
        $result = Test-TickTelemetry -Rows @($ingress, $ingestion) -TickId $tickId -TraceId $traceId
        $result.IngressRequest | Should -BeTrue
        $result.IngestionRequest | Should -BeTrue
        $result.Complete | Should -BeTrue
    }

    It 'is not complete while only the ingestion has sent its telemetry' {
        $result = Test-TickTelemetry -Rows @($ingestion) -TickId $tickId -TraceId $traceId
        $result.IngressRequest | Should -BeFalse
        $result.Complete | Should -BeFalse
    }

    It 'does not take a request of the ingestion that <Case>' -ForEach @(
        @{ Case = 'links to other traces'; Property = 'links'; Value = '[{"operation_Id":"another","id":"1"}]' }
        @{ Case = 'has no links'; Property = 'links'; Value = $null }
        @{ Case = 'failed'; Property = 'success'; Value = 'False' }
    ) {
        $other = $ingestion.PSObject.Copy()
        $other.$Property = $Value
        $result = Test-TickTelemetry -Rows @($other, $ingress) -TickId $tickId -TraceId $traceId
        $result.IngestionRequest | Should -BeFalse
        $result.Complete | Should -BeFalse
    }

    It 'sees that the ingestion dead-lettered the tick' {
        $warning = [pscustomobject]@{
            itemType = 'trace'; role = 'func-signallog-ingestion-prod-kftewi'; success = $null; links = ''
            what     = "Dead-lettered message $tickId, envelope none: 1 ticks break the contract: /data: Required"
            operation_Id = '7ef3684dee8f5306538cf7ee5fccd10b'
        }
        $result = Test-TickTelemetry -Rows @($ingestion, $ingress, $warning) -TickId $tickId -TraceId $traceId
        $result.DeadLettered | Should -BeTrue
    }

    It 'takes no rows yet' {
        $result = Test-TickTelemetry -Rows @() -TickId $tickId -TraceId $traceId
        $result.DeadLettered | Should -BeFalse
        $result.Complete | Should -BeFalse
    }
}

Describe 'Test-StoredTick' {
    # The answer of GET query/v1/prices/latest, read as Invoke-RestMethod reads it: the times become DateTime values
    BeforeAll {
        $answer = '{"prices":[{"instrumentId":"IFEU.BRN.2027-02","eventTimeUtc":"2026-12-29T16:39:58.120Z"},' +
            '{"instrumentId":"NDEX.TFM.2026-12","eventTimeUtc":"2026-12-29T16:39:57.120Z"}]}' | ConvertFrom-Json
    }

    It 'finds the tick by its instrument and its time' {
        Test-StoredTick -LatestPrices $answer -InstrumentId 'NDEX.TFM.2026-12' -EventTime '2026-12-29T16:39:57.120Z' |
            Should -BeTrue
    }

    It 'does not take <Case>' -ForEach @(
        @{ Case = 'an older price'; Instrument = 'NDEX.TFM.2026-12'; Time = '2026-12-29T16:39:57.121Z' }
        @{ Case = 'the time of another instrument'; Instrument = 'NDEX.TFM.2026-12'; Time = '2026-12-29T16:39:58.120Z' }
        @{ Case = 'an instrument without a price'; Instrument = 'NDEX.TFM.2027-01'; Time = '2026-12-29T16:39:57.120Z' }
    ) {
        Test-StoredTick -LatestPrices $answer -InstrumentId $Instrument -EventTime $Time | Should -BeFalse
    }

    It 'takes an answer without prices' {
        $empty = '{"prices":[]}' | ConvertFrom-Json
        Test-StoredTick -LatestPrices $empty -InstrumentId 'NDEX.TFM.2026-12' -EventTime '2026-12-29T16:39:57.120Z' |
            Should -BeFalse
    }
}

Describe 'Add-AppRoleAssignment' {
    BeforeEach {
        $script:posts = [System.Collections.Generic.List[string]]::new()
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            '{ "id": "api-sp", "roles": [ { "id": "role-1", "value": "Prices.Publish" } ] }'
        } -ParameterFilter { ($Arguments[0..2] -join ' ') -eq 'ad sp list' }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            $file = ($Arguments[$Arguments.IndexOf('--body') + 1]).TrimStart('@')
            $script:posts.Add((Get-Content -Raw -LiteralPath $file))
        } -ParameterFilter { ($Arguments[0..2] -join ' ') -eq 'rest --method post' }
    }

    It 'assigns the role on the service principal of the API when the principal lacks it' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'rest --method get'
        }

        Add-AppRoleAssignment -ApiClientId 'app-1' -AppRole 'Prices.Publish' -PrincipalId 'user-1' | Should -BeTrue

        $script:posts.Count | Should -Be 1
        $body = $script:posts[0] | ConvertFrom-Json
        $body.principalId | Should -Be 'user-1'
        $body.resourceId | Should -Be 'api-sp'
        $body.appRoleId | Should -Be 'role-1'
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'rest --method post' -and
            $Arguments[$Arguments.IndexOf('--url') + 1] -eq
            'https://graph.microsoft.com/v1.0/servicePrincipals/api-sp/appRoleAssignedTo'
        }
    }

    It 'adds nothing when the principal has the role' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { 'assignment-1' } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'rest --method get'
        }

        Add-AppRoleAssignment -ApiClientId 'app-1' -AppRole 'Prices.Publish' -PrincipalId 'user-1' | Should -BeFalse

        $script:posts.Count | Should -Be 0
    }

    It 'stops when the API has no such role' {
        { Add-AppRoleAssignment -ApiClientId 'app-1' -AppRole 'Prices.Read' -PrincipalId 'user-1' } |
            Should -Throw '*no app role Prices.Read*'
    }
}

Describe 'Set-ApiApplication' {
    BeforeEach {
        $script:patches = [System.Collections.Generic.List[string]]::new()
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            $file = ($Arguments[$Arguments.IndexOf('--body') + 1]).TrimStart('@')
            $script:patches.Add((Get-Content -Raw -LiteralPath $file))
        } -ParameterFilter { ($Arguments[0..2] -join ' ') -eq 'rest --method patch' }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { '{ "appId": "app-1", "id": "object-1" }' } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'ad app create'
        }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'ad sp create'
        }
    }

    It 'creates the registration, its scope, the Azure CLI as a preauthorized client and the service principal' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'ad app list'
        }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'ad sp list'
        }

        Set-ApiApplication -DisplayName 'SignalLog Ingress' | Should -Be 'app-1'

        $script:patches.Count | Should -Be 2
        $first = $script:patches[0] | ConvertFrom-Json
        $first.identifierUris | Should -Be @('api://app-1')
        $first.api.requestedAccessTokenVersion | Should -Be 2
        $first.api.oauth2PermissionScopes[0].value | Should -Be 'user_impersonation'
        $second = $script:patches[1] | ConvertFrom-Json
        $second.api.preAuthorizedApplications[0].appId | Should -Be '04b07795-8ddb-461a-bbee-02f9e1bf7b46'
        $scopeId = $first.api.oauth2PermissionScopes[0].id
        $second.api.preAuthorizedApplications[0].delegatedPermissionIds | Should -Be @($scopeId)
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            $command = 'ad app create --display-name SignalLog Ingress --sign-in-audience AzureADMyOrg'
            ($Arguments -join ' ').StartsWith($command)
        }
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 1 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'ad sp create --id app-1 --output none'
        }
    }

    It 'keeps the ID of an existing scope and creates nothing that exists' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            '{ "appId": "app-1", "id": "object-1",'
            '  "scopes": [ { "id": "11111111-1111-1111-1111-111111111111", "value": "user_impersonation" } ] }'
        } -ParameterFilter { ($Arguments[0..2] -join ' ') -eq 'ad app list' }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { 'principal-1' } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'ad sp list'
        }

        Set-ApiApplication -DisplayName 'SignalLog Ingress' | Should -Be 'app-1'

        ($script:patches[0] | ConvertFrom-Json).api.oauth2PermissionScopes[0].id |
            Should -Be '11111111-1111-1111-1111-111111111111'
        Should -Invoke -ModuleName SignalLog.Azure Invoke-AzCli -Times 0 -Exactly -ParameterFilter {
            $Arguments[2] -eq 'create'
        }
    }

    It 'adds an app role for users and applications and keeps the ID of an existing one (AB#67)' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli {
            '{ "appId": "app-1", "id": "object-1",'
            '  "roles": [ { "id": "22222222-2222-2222-2222-222222222222", "value": "Prices.Publish" } ] }'
        } -ParameterFilter { ($Arguments[0..2] -join ' ') -eq 'ad app list' }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { 'principal-1' } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'ad sp list'
        }

        Set-ApiApplication -DisplayName 'SignalLog Ingestion API' -AppRole 'Prices.Publish' | Should -Be 'app-1'

        $role = ($script:patches[0] | ConvertFrom-Json).appRoles[0]
        $role.id | Should -Be '22222222-2222-2222-2222-222222222222'
        $role.value | Should -Be 'Prices.Publish'
        $role.allowedMemberTypes | Should -Be @('Application', 'User')
    }

    It 'leaves the app roles alone without -AppRole' {
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { '{ "appId": "app-1", "id": "object-1" }' } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'ad app list'
        }
        Mock -ModuleName SignalLog.Azure Invoke-AzCli { 'principal-1' } -ParameterFilter {
            ($Arguments[0..2] -join ' ') -eq 'ad sp list'
        }

        Set-ApiApplication -DisplayName 'SignalLog Ingress' | Out-Null

        ($script:patches[0] | ConvertFrom-Json).PSObject.Properties.Name | Should -Not -Contain 'appRoles'
    }
}

Describe 'Reference data (ADR 0025, AB#86)' {
    BeforeAll {
        $databaseCall = [regex]::Match($environmentTemplate,
            "(?s)module database 'modules/database.bicep' = \{.+?\n\}").Value
        $deployJob = [regex]::Match($iac, '(?ms)^  deploy:\s*$(.+?)(?=^  \S|\z)').Groups[1].Value
        $import = Get-Content -Raw -LiteralPath (Join-Path -Path $azure -ChildPath 'Import-ReferenceData.ps1')
        $referenceFolder = Join-Path -Path (Join-Path -Path $root -ChildPath 'contracts') -ChildPath 'reference'
    }

    It 'keeps the business day calendars in a container read by ID only' {
        $database | Should -Match "(?s)name: 'business-calendars'\s+partitionKeyPath: '/id'\s+includedPaths: \[\]"
        $database | Should -Match "(?s)var referenceContainerNames = \[\s+'business-calendars'\s+\]"
    }

    It 'has a container for every folder of contracts/reference' {
        $folders = Get-ChildItem -LiteralPath $referenceFolder -Directory | Where-Object Name -NE 'schemas'
        foreach ($folder in $folders) {
            $database | Should -Match ([regex]::Escape("'$($folder.Name)'"))
        }
    }

    It 'lets the loader write the reference containers and no other, each assignment scoped to its container' {
        $database | Should -Match "var cosmosDataContributorRoleId = '00000000-0000-0000-0000-000000000002'"
        $scope = "scope: '\$\{account.id\}/dbs/\$\{database.name\}/colls/\$\{pair.containerName\}'"
        $database | Should -Match $scope
        $name = 'guid\(account.id, pair.principalId, pair.containerName, cosmosDataContributorRoleId\)'
        $database | Should -Match $name
        $environmentTemplate | Should -Match 'param referenceDataWriterPrincipalIds string\[\] = \[\]'
        $databaseCall | Should -Match 'referenceDataWriterPrincipalIds: referenceDataWriterPrincipalIds'
        $prodParameters | Should -Match "(?s)param referenceDataWriterPrincipalIds = \[\s+'[0-9a-f-]{36}'\s+\]"
    }

    It 'loads contracts/reference in the deploy job, after the stack and with its approval' {
        $iac | Should -Match "(?s)pull_request:.+?- 'contracts/reference/\*\*'"
        $deployJob | Should -Match '(?s)az stack group create.+?- name: Load the reference data'
        $deployJob | Should -Match 'run: ./eng/azure/Import-ReferenceData.ps1'
        $environmentTemplate | Should -Match 'output cosmosDatabaseName string = database.outputs.databaseName'
    }

    It 'signs in to the account with a token of the identity, not with a key' {
        $import | Should -Match "az account get-access-token --resource 'https://cosmos.azure.com'"
        # The endpoint ends in :443/, which is no resource of Microsoft Entra (AADSTS500011)
        $import | Should -Not -Match 'get-access-token --resource \$endpoint'
        $import | Should -Match 'Sync-CosmosReferenceData -Endpoint \$endpoint -AccessToken \$token'
        $import | Should -Not -Match 'listKeys|-Key '
    }
}

Describe 'Live demo (AB#97)' {
    BeforeAll {
        function Get-ModuleCall([string] $Name, [string] $File) {
            [regex]::Match($environmentTemplate, "(?s)module $Name 'modules/$File' = \{.+?\n\}").Value
        }
        $apiCall = Get-ModuleCall 'api' 'function-app.bicep'
        $adaptersCall = Get-ModuleCall 'adapters' 'function-app.bicep'
        $demoCall = Get-ModuleCall 'demoApi' 'demo-api.bicep'
        $demoApi = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'demo-api.bicep')
        $demoPolicy = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'demo-policy.xml')
        $localServiceBus = Get-Content -Raw -LiteralPath (Join-Path -Path $local -ChildPath 'servicebus-config.json') |
            ConvertFrom-Json
        $liveDemoScript = Get-Content -Raw -LiteralPath (Join-Path -Path $azure -ChildPath 'Set-LiveDemo.ps1')
    }

    It 'creates the queue replay-demo with duplicate detection, so one message runs each slot (ADR 0024)' {
        $messaging | Should -Match "(?s)resource replayDemo 'Microsoft.ServiceBus/namespaces/queues@[0-9-]+' = \{"
        $queue = [regex]::Match($messaging, "(?s)resource replayDemo .+?\n\}").Value
        $queue | Should -Match "name: 'replay-demo'"
        $queue | Should -Match 'requiresDuplicateDetection: true'
        $queue | Should -Match "duplicateDetectionHistoryTimeWindow: 'PT10M'"
        $queue | Should -Match 'deadLetteringOnMessageExpiration: false'
        $messaging | Should -Match 'output replayDemoQueueName string = replayDemo.name'
    }

    It 'declares the same queue in the local Service Bus emulator' {
        $queues = $localServiceBus.UserConfig.Namespaces[0].Queues
        $queues.Name | Should -Be @('replay-demo')
        $queues[0].Properties.RequiresDuplicateDetection | Should -BeTrue
    }

    It 'keeps the state of the live demo in the container demo, keyed by its id, for 2 days after its last write' {
        $database | Should -Match "(?s)name: 'demo'\s+partitionKeyPath: '/id'\s+// [^\n]+\s+defaultTtl: 172800\s+includedPaths: \[\]"
        $database | Should -Not -Match "(?s)var referenceContainerNames = \[[^\]]*'demo'"
        ($localCosmos.containers | Where-Object id -EQ 'demo').partitionKeyPath | Should -Be '/id'
    }

    It 'turns the demo on with every deployment and sets the first quotas on the API' {
        $environmentTemplate | Should -Match "var demoEnabledSetting = \{ name: 'Demo__Enabled', value: 'true' \}"
        $apiCall | Should -Match 'demoEnabledSetting'
        $adaptersCall | Should -Match 'demoEnabledSetting'
        $adaptersCall | Should -Match "\{ name: 'Demo__TicksPerSecond', value: '5' \}"
        $adaptersCall | Should -Match "\{ name: 'Demo__MaxInFlight', value: '4' \}"
        $adaptersCall | Should -Match "\{ name: 'Demo__MaxLateness', value: '00:00:02' \}"

        # The API and the adapters name the same slots
        $adaptersCall | Should -Match 'demoSlotLengthSetting'
        Get-ModuleCall 'api' 'function-app.bicep' | Should -Match 'demoSlotLengthSetting'
        $apiCall | Should -Match "\{ name: 'Demo__LinkMinutesPerDay', value: '60' \}"
        $apiCall | Should -Match "\{ name: 'Demo__GlobalMinutesPerDay', value: '60' \}"
        $apiCall | Should -Match "\{ name: 'Demo__IdleMinutes', value: '5' \}"
        $apiCall | Should -Match 'serviceBusNamespaceSetting'
        $adaptersCall | Should -Match 'serviceBusNamespaceSetting'
    }

    It 'leaves the timer of the replay adapter disabled for the owner' {
        $adaptersCall | Should -Match "name: 'AzureWebJobs.ReplayAdapter.Disabled', value: 'true'"
    }

    It 'gives each queue role only to the app that needs it, scoped to the queue' {
        $functionApp | Should -Match '(?s)resource queueSender .+?scope: namespace::senderQueue'
        $functionApp | Should -Match '(?s)resource queueReceiver .+?scope: namespace::receiverQueue'
        $functionApp | Should -Match '(?s)resource queueSender .+?serviceBusDataSenderRoleId'
        $functionApp | Should -Match '(?s)resource queueReceiver .+?serviceBusDataReceiverRoleId'
        # An empty queue and an empty topic resolve to the ID of the namespace: a switched-off queue assignment needs its
        # own name
        $functionApp | Should -Match "senderQueueId = empty\(serviceBusSenderQueue\) \? '\$\{namespace\.id\}/queues' : namespace::senderQueue\.id"
        $functionApp | Should -Match "receiverQueueId = empty\(serviceBusReceiverQueue\) \? '\$\{namespace\.id\}/queues' : namespace::receiverQueue\.id"
        $functionApp | Should -Match '(?s)resource queueSender .+?name: guid\(senderQueueId, site\.id'
        $functionApp | Should -Match '(?s)resource queueReceiver .+?name: guid\(receiverQueueId, site\.id'
    }

    It 'imports the live demo API from its OpenAPI document under demo/v1, with no subscription key' {
        $demoApi | Should -Match "name: 'demo-v1'"
        $demoApi | Should -Match "path: 'demo/v1'"
        $demoApi | Should -Match "serviceUrl: 'https://\$\{apiHostName\}/v1/demo'"
        $demoApi | Should -Match 'subscriptionRequired: false'
        $demoApi | Should -Match "loadTextContent\('../../../contracts/openapi/demo-v1.json'\)"
        $demoCall | Should -Match 'apiHostName: api.outputs.hostName'
        $demoCall | Should -Match "'https://\$\{web.outputs.hostName\}'"
        $environmentTemplate | Should -Match 'output demoUrl string = demoApi.outputs.demoUrl'
    }

    It 'allows GET and POST from the site only, checks parameters, caps the calls and signs in to the backend' {
        $demoPolicy | Should -Match '(?s)<allowed-methods[^>]*>\s+<method>GET</method>\s+<method>POST</method>'
        $demoPolicy | Should -Match 'terminate-unmatched-request="true"'
        $demoPolicy | Should -Match '<validate-parameters specified-parameter-action="prevent"'
        $demoPolicy | Should -Match '<authentication-managed-identity resource="__QUERY_CLIENT_ID__" />'
        $demoPolicy | Should -Match '<limit-concurrency key="demo-v1" max-count="__MAX_CONCURRENCY__">'
    }

    It 'builds the site with the live demo API of the stack' {
        $web | Should -Match 'outputs.demoUrl.value'
        $web | Should -Match 'VITE_DEMO_URL: \$\{\{ env.DEMO_URL \}\}'
    }

    It 'has a kill switch that sets Demo__Enabled on the API and the adapters' {
        $liveDemoScript | Should -Match "\[ValidateSet\('On', 'Off'\)\] \[string\] \`$State"
        $liveDemoScript | Should -Match "\`$setting = 'Demo__Enabled'"
        $liveDemoScript | Should -Match "foreach \(\`$app in @\('api', 'adapters'\)\)"
        $liveDemoScript | Should -Match "'functionapp', 'config', 'appsettings', 'set'"
        { [scriptblock]::Create($liveDemoScript) } | Should -Not -Throw
    }
}
