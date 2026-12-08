// The subscription baseline of SignalLog (ADR 0016): one resource group per environment, the monthly budget of
// ADR 0000 and the identities that GitHub Actions signs in with (ADR 0004, ADR 0005). Deployed as the deployment
// stack stack-signallog-subscription by eng/azure/Deploy-AzureSubscription.ps1, by the subscription owner; the
// pipelines never deploy at subscription scope.
targetScope = 'subscription'

@description('The environments that get a resource group (ADR 0016). prod first; dev is added to this list later.')
@minLength(1)
param environments ('dev' | 'prod')[]

@description('Region of the resource groups, which is where their metadata is stored (ADR 0016: Sweden Central).')
param location string

@description('Monthly budget of the whole subscription in USD (ADR 0000: the guardrail for normal operation).')
@minValue(1)
param budgetAmount int

@description('Who gets the budget alerts. At subscription scope a budget needs at least one address.')
@minLength(1)
param budgetContactEmails string[]

@description('The repository on GitHub, with the owner and repository IDs of its immutable OIDC subject.')
param github {
  owner: string
  ownerId: int
  repository: string
  repositoryId: int
}

@description('First day of the existing budget, or empty. A deployment must not move it, so the script reads it.')
param budgetStartDate string = ''

@description('First day of the current month: the start of a new budget. Only a parameter default may call utcNow.')
param currentMonthStart string = '${utcNow('yyyy-MM')}-01T00:00:00Z'

// Workload name used in every resource name: <type>-signallog-<env> (ADR 0016, CAF abbreviations)
var workload = 'signallog'

// Functional tags of the Cloud Adoption Framework: application, environment and repository
var repository = 'https://github.com/AlexeyGane/signallog'

// A new budget starts this month; an existing one keeps its first day, so running the script again changes nothing
var startDate = empty(budgetStartDate) ? currentMonthStart : budgetStartDate

// The identities of GitHub Actions live apart from the environments: Contributor on rg-signallog-<env> would let a
// workflow add a federated credential to its own identity, and so let another repository sign in as it
var pipelineGroupName = 'rg-${workload}-cicd'

// Contributor (Azure built-in roles, Privileged): manage every resource of the environment, but assign no roles
var contributorRoleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c'

// Each alert is a share of budgetAmount in percent: three on actual cost and one on the forecast (ADR 0000). The
// names and the operator are those the portal gave the budget that the owner created by hand, so taking it over
// leaves its alerts as they are.
var alerts = [
  { name: 'actual_GreaterThan_50_Percent', type: 'Actual', threshold: 50 }
  { name: 'actual_GreaterThan_80_Percent', type: 'Actual', threshold: 80 }
  { name: 'actual_GreaterThan_100_Percent', type: 'Actual', threshold: 100 }
  { name: 'forecasted_GreaterThan_100_Percent', type: 'Forecasted', threshold: 100 }
]

resource resourceGroups 'Microsoft.Resources/resourceGroups@2025-04-01' = [
  for environment in environments: {
    name: 'rg-${workload}-${environment}'
    location: location
    tags: {
      app: workload
      env: environment
      repo: repository
    }
  }
]

resource pipelineGroup 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: pipelineGroupName
  location: location
  tags: {
    app: workload
    env: 'shared'
    repo: repository
  }
}

module pipelineIdentities 'modules/github-identity.bicep' = [
  for environment in environments: {
    name: 'github-identity-${environment}'
    scope: pipelineGroup
    params: {
      environment: environment
      location: location
      tags: pipelineGroup.tags
      github: github
    }
  }
]

module pipelineAccess 'modules/role-assignment.bicep' = [
  for (environment, i) in environments: {
    name: 'github-contributor-${environment}'
    scope: resourceGroups[i]
    params: {
      principalId: pipelineIdentities[i].outputs.principalId
      roleDefinitionId: contributorRoleId
      roleDescription: 'GitHub Actions deploys the ${environment} environment (ADR 0005).'
    }
  }
]

resource budget 'Microsoft.Consumption/budgets@2024-08-01' = {
  name: 'budget-${workload}-monthly'
  properties: {
    category: 'Cost'
    amount: budgetAmount
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: startDate
    }
    notifications: toObject(
      alerts,
      alert => alert.name,
      alert => {
        enabled: true
        operator: 'GreaterThan'
        threshold: alert.threshold
        thresholdType: alert.type
        contactEmails: budgetContactEmails
      }
    )
  }
}

@description('Names of the resource groups, in the order of environments.')
output resourceGroupNames string[] = [for (environment, i) in environments: resourceGroups[i].name]

@description('Client ID (AZURE_CLIENT_ID) and federated subject of the GitHub Actions identity of each environment.')
output githubIdentities { environment: string, clientId: string, subject: string }[] = [
  for (environment, i) in environments: {
    environment: environment
    clientId: pipelineIdentities[i].outputs.clientId
    subject: pipelineIdentities[i].outputs.subject
  }
]

@description('Name of the budget.')
output budgetName string = budget.name
