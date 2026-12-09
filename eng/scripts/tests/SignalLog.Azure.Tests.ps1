# Pester 5 tests for the subscription baseline and the environment template (eng/azure, infra; ADR 0000, ADR 0004 to
# ADR 0009, ADR 0016) and for the workflow iac.yml that deploys the environment.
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
    $database = Get-Content -Raw -LiteralPath (Join-Path -Path $environmentModules -ChildPath 'database.bicep')
    $workflows = Join-Path -Path (Join-Path -Path $root -ChildPath '.github') -ChildPath 'workflows'
    $iac = Get-Content -Raw -LiteralPath (Join-Path -Path $workflows -ChildPath 'iac.yml')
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
        $text = $environmentTemplate + $monitoring + $storage + $messaging + $database
        $used = @([regex]::Matches($text, "'(Microsoft\.[A-Za-z]+)/") | ForEach-Object { $_.Groups[1].Value } |
                Sort-Object -Unique)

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
        $template | Should -Match 'var pipelineIdentitySpecs = concat\(deployIdentitySpecs, previewIdentitySpecs\)'
    }

    It 'checks and fills the GitHub Environments <env> and <env>-plan' {
        $script = Get-Content -Raw -LiteralPath (Join-Path -Path $azure -ChildPath 'Deploy-AzureSubscription.ps1')
        $script | Should -Match 'ForEach-Object \{ \$_; "\$_-plan" \}'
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

    It 'creates the topic price-ticks with duplicate detection and the subscriptions persist and live-push (ADR 0009)' {
        $messaging | Should -Match "(?s)sku: \{\s+name: 'Standard'"
        $messaging | Should -Match "name: 'price-ticks'"
        $messaging | Should -Match "(?s)requiresDuplicateDetection: true\s+duplicateDetectionHistoryTimeWindow: 'PT10M'"
        $messaging | Should -Match "(?s)var subscriptions = \[\s+'persist'\s+'live-push'\s+\]"
    }

    It 'keeps Cosmos DB on the free tier and never above 1000 RU/s (ADR 0000, ADR 0008)' {
        $database | Should -Match 'enableFreeTier: true'
        $database | Should -Match '(?s)capacity: \{\s+totalThroughputLimit: 1000'
        $database | Should -Match "(?s)name: 'signallog'.+?throughput: throughput"
        $environmentTemplate | Should -Match '(?s)@maxValue\(1000\)\s+param cosmosThroughput int = 1000'
    }

    It 'creates the containers of the local emulator, with the same keys, time to live and indexes' {
        foreach ($container in $localCosmos.containers) {
            $key = [regex]::Escape($container.partitionKeyPath)
            $pattern = "(?s)name: '$($container.id)'\s+partitionKeyPath: '$key'"
            $database | Should -Match $pattern
            if ($container.defaultTtl) {
                $database | Should -Match "(?s)name: '$($container.id)'.+?defaultTtl: $($container.defaultTtl)"
            }
            foreach ($path in $container.indexingPolicy.includedPaths) {
                $database | Should -Match ([regex]::Escape("path: '$($path.path)'"))
            }
        }
    }

    It 'leaves the time to live out for a container without one, since Cosmos DB refuses null' {
        $optional = 'container.?defaultTtl == null ? {} : { defaultTtl: container.?defaultTtl }'
        $database | Should -Match ([regex]::Escape($optional))
        $database | Should -Not -Match '(?m)^\s+defaultTtl: container\.\?defaultTtl\s*$'
    }
}

Describe 'Workflow iac.yml' {
    It 'previews the stack of prod for a pull request from prod-plan, with read rights on the resources' {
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

    It 'runs bash with pipefail, so a failed az before tee fails the step' {
        $iac | Should -Match '(?s)defaults:\s+run:\s+.*?shell: bash'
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
