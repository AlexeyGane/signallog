// Values of the subscription baseline. Two values come from eng/azure/Deploy-AzureSubscription.ps1 through the
// environment: the budget address (SIGNALLOG_BUDGET_EMAIL, the signed-in user; not kept in the repository) and the
// first day of the budget if it exists already (SIGNALLOG_BUDGET_START, read from Azure).
using './main.bicep'

param environments = [
  'prod'
]

param location = 'swedencentral'

param budgetAmount = 20

param budgetContactEmails = [
  readEnvironmentVariable('SIGNALLOG_BUDGET_EMAIL', '')
]

param budgetStartDate = readEnvironmentVariable('SIGNALLOG_BUDGET_START', '')

// The GitHub OIDC subject of this repository names the owner and the repository with their IDs, which GitHub never
// reuses: gh api repos/AlexeyGane/signallog --jq '.owner.id, .id'
param github = {
  owner: 'AlexeyGane'
  ownerId: 30959257
  repository: 'signallog'
  repositoryId: 1428019590
}
