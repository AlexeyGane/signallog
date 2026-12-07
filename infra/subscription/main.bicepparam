// Values of the subscription baseline. The budget address is not kept in the repository:
// eng/azure/Deploy-AzureSubscription.ps1 sets SIGNALLOG_BUDGET_EMAIL to the signed-in user before it deploys.
using './main.bicep'

param environments = [
  'prod'
]

param location = 'swedencentral'

param budgetAmount = 20

param budgetContactEmails = [
  readEnvironmentVariable('SIGNALLOG_BUDGET_EMAIL', '')
]
