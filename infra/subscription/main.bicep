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

// The what-if of a pull request runs as a second identity that must not deploy (ADR 0016 revision 3). A deployment
// stack what-if stores its result as a resource, which Reader may not write, so the identity gets Reader plus the
// what-if results of deployment stacks, and nothing else
resource stackWhatIfRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'signallog-stack-what-if-reader')
  properties: {
    roleName: 'SignalLog stack what-if reader'
    description: 'Read every resource, and preview deployments and deployment stacks with what-if.'
    type: 'CustomRole'
    permissions: [
      {
        actions: [
          '*/read'
          // A stack what-if runs the what-if of a deployment named after the result (PR #73, AuthorizationFailed)
          'Microsoft.Resources/deployments/whatIf/action'
          'Microsoft.Resources/deploymentStacksWhatIfResults/write'
          'Microsoft.Resources/deploymentStacksWhatIfResults/whatIf/action'
        ]
        notActions: []
      }
    ]
    assignableScopes: [
      subscription().id
    ]
  }
}

// The code of the function apps reaches an environment apart from its resources (ADR 0023), as a third identity that
// may change no resource: it reads the stack for the names of the apps, publishes a package to the deployment endpoint
// of an app (the Kudu publish API, which needs Microsoft.Web/sites/publish/Action) and lists the functions of the app
// and the state of its host to check it (revision 3). hostruntime/host/read reads and changes nothing: the keys of the
// host and every operation have actions of their own, and the host refuses its keys to this one
// [ms-permissions-web] https://learn.microsoft.com/azure/role-based-access-control/permissions/web-and-mobile
// [azure-functions-host-arm-filter]
// https://github.com/Azure/azure-functions-host/blob/a737c7f/src/WebJobs.Script.WebHost/Filters/ArmExtensionResourceFilter.cs
// It may not read app settings either. The Azure CLI command config-zip reads the master key of the host after a Flex
// Consumption deployment, so the workflow calls the publish API itself
resource functionCodePublisherRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'signallog-function-code-publisher')
  properties: {
    roleName: 'SignalLog function code publisher'
    description: 'Read the function apps, their hosts and the deployment stack, publish code and list the functions.'
    type: 'CustomRole'
    permissions: [
      {
        actions: [
          'Microsoft.Resources/subscriptions/resourceGroups/read'
          'Microsoft.Resources/deploymentStacks/read'
          'Microsoft.Web/sites/read'
          'Microsoft.Web/sites/publish/Action'
          'Microsoft.Web/sites/functions/read'
          'Microsoft.Web/sites/hostruntime/host/read'
        ]
        notActions: []
      }
    ]
    assignableScopes: [
      subscription().id
    ]
  }
}

// The web UI reaches an environment with web.yml (ADR 0023), as a fourth identity that may change no resource: it
// reads the stack for the name of the Static Web App and reads the deployment token of the app, which the upload
// needs. Static Web Apps accepts a deployment only with that token when the app is not linked to a repository, so
// listing the secrets of the app is the one right that goes beyond reading
resource webPublisherRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'signallog-web-publisher')
  properties: {
    roleName: 'SignalLog web publisher'
    description: 'Read the Static Web Apps and the deployment stack, and read the deployment token of an app.'
    type: 'CustomRole'
    permissions: [
      {
        actions: [
          'Microsoft.Resources/subscriptions/resourceGroups/read'
          'Microsoft.Resources/deploymentStacks/read'
          'Microsoft.Web/staticSites/read'
          'Microsoft.Web/staticSites/listsecrets/action'
        ]
        notActions: []
      }
    ]
    assignableScopes: [
      subscription().id
    ]
  }
}

// Four identities per environment: one deploys from the GitHub Environment <env>, which admits only main and asks
// the owner to approve; one previews a pull request from <env>-plan, which admits any branch, and only reads
var deployIdentitySpecs = [
  for environment in environments: {
    environment: environment
    githubEnvironment: environment
    assignmentName: 'github-contributor-${environment}'
    roleId: contributorRoleId
    roleDescription: 'GitHub Actions deploys the ${environment} environment (ADR 0005).'
  }
]
var previewIdentitySpecs = [
  for environment in environments: {
    environment: environment
    githubEnvironment: '${environment}-plan'
    assignmentName: 'github-stack-what-if-${environment}'
    roleId: stackWhatIfRole.name
    roleDescription: 'GitHub Actions previews the changes to the ${environment} environment (ADR 0016).'
  }
]
// The third publishes the code of the function apps from <env>-code, which admits only main and asks no one (ADR 0023)
var codeIdentitySpecs = [
  for environment in environments: {
    environment: environment
    githubEnvironment: '${environment}-code'
    assignmentName: 'github-function-code-${environment}'
    roleId: functionCodePublisherRole.name
    roleDescription: 'GitHub Actions publishes the code of the function apps of ${environment} (ADR 0023).'
  }
]
// The fourth uploads the web UI from <env>-web, which admits only main and asks no one (ADR 0023)
var webIdentitySpecs = [
  for environment in environments: {
    environment: environment
    githubEnvironment: '${environment}-web'
    assignmentName: 'github-web-${environment}'
    roleId: webPublisherRole.name
    roleDescription: 'GitHub Actions uploads the web UI of ${environment} (ADR 0023).'
  }
]

// The deploying identities come first: pipelineDelegation finds them by the same index
var pipelineIdentitySpecs = concat(deployIdentitySpecs, previewIdentitySpecs, codeIdentitySpecs, webIdentitySpecs)

// The roles that the environment template gives the function apps (infra/environment/modules/function-app.bicep).
// The identity that deploys may assign these and no others, and only to service principals: the managed identities
// of the apps (ADR 0005 revision 1). It cannot give itself or anyone else a broader role.
var appRoleIds = [
  'b7e6dc6d-f1e8-4753-8033-0f276bb0955b' // Storage Blob Data Owner
  '3913510d-42f4-4e42-8a64-420c390055eb' // Monitoring Metrics Publisher
  '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39' // Azure Service Bus Data Sender
  '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0' // Azure Service Bus Data Receiver
]
// The Azure role that the template gives the people who read the data (infra/environment/modules/data-readers.bicep):
// the only role that the identity may give a user (ADR 0005 revision 3). The Cosmos DB role of these people is a
// data-plane role of the account, which Contributor creates.
var userRoleIds = [
  '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0' // Azure Service Bus Data Receiver
]
var roleBasedAccessControlAdministratorRoleId = 'f58310d9-a9f6-439a-9e8d-f62e7b41a168'
var assignmentAttribute = 'Microsoft.Authorization/roleAssignments'
// The roles that a principal type may get: one rule per type
type delegationRuleSpec = { principalType: string, roleIds: string[] }
var delegationRules delegationRuleSpec[] = [
  { principalType: 'ServicePrincipal', roleIds: appRoleIds }
  { principalType: 'User', roleIds: userRoleIds }
]

// One rule of the condition: the role is one of roleIds and the principal is of principalType. source is Request
// when an assignment is added and Resource when it is removed
func delegationRule(source string, attribute string, rule delegationRuleSpec) string =>
  join(
    [
      '(@${source}[${attribute}:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${join(rule.roleIds, ', ')}}'
      ' AND @${source}[${attribute}:PrincipalType]'
      ' ForAnyOfAnyValues:StringEqualsIgnoreCase {\'${rule.principalType}\'})'
    ],
    ''
  )

// The condition template "Constrain roles and principal types" for one action: any other action passes, and this
// one only when one of the rules holds
func delegationClause(name string, source string, attribute string, rules delegationRuleSpec[]) string =>
  join(
    [
      '((!(ActionMatches{\'${attribute}/${name}\'})) OR ('
      join(map(rules, rule => delegationRule(source, attribute, rule)), ' OR ')
      '))'
    ],
    ''
  )

// One clause for adding a role assignment, which reads the request, and one for removing it, which reads the
// existing assignment
var delegationClauses = [
  delegationClause('write', 'Request', assignmentAttribute, delegationRules)
  delegationClause('delete', 'Resource', assignmentAttribute, delegationRules)
]
var delegationCondition = join(delegationClauses, ' AND ')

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
  for identity in pipelineIdentitySpecs: {
    name: 'github-identity-${identity.githubEnvironment}'
    scope: pipelineGroup
    params: {
      environment: identity.githubEnvironment
      location: location
      tags: pipelineGroup.tags
      github: github
    }
  }
]

module pipelineAccess 'modules/role-assignment.bicep' = [
  for (identity, i) in pipelineIdentitySpecs: {
    name: identity.assignmentName
    scope: resourceGroup('rg-${workload}-${identity.environment}')
    params: {
      principalId: pipelineIdentities[i].outputs.principalId
      roleDefinitionId: identity.roleId
      roleDescription: identity.roleDescription
    }
    dependsOn: [
      resourceGroups
    ]
  }
]

// The identity that deploys an environment may also assign the roles of the function apps there, and only those
module pipelineDelegation 'modules/role-assignment.bicep' = [
  for (identity, i) in deployIdentitySpecs: {
    name: 'github-role-delegation-${identity.environment}'
    scope: resourceGroup('rg-${workload}-${identity.environment}')
    params: {
      principalId: pipelineIdentities[i].outputs.principalId
      roleDefinitionId: roleBasedAccessControlAdministratorRoleId
      roleDescription: 'GitHub Actions gives the function apps of ${identity.environment} their roles (ADR 0005).'
      condition: delegationCondition
    }
    dependsOn: [
      resourceGroups
    ]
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

@description('Client ID (AZURE_CLIENT_ID) and federated subject of each GitHub Actions identity, by its Environment.')
output githubIdentities { environment: string, clientId: string, subject: string }[] = [
  for (identity, i) in pipelineIdentitySpecs: {
    environment: identity.githubEnvironment
    clientId: pipelineIdentities[i].outputs.clientId
    subject: pipelineIdentities[i].outputs.subject
  }
]

@description('Name of the budget.')
output budgetName string = budget.name
