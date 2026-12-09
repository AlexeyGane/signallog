// The platform resources of one environment in rg-signallog-<env> (ADR 0016): monitoring, the storage of the function
// apps, messaging and the database. GitHub Actions deploys it as the deployment stack stack-signallog-<env> with the
// identity of the environment (iac.yml); a pull request shows its what-if. The function apps and their data roles
// come with the story that deploys them.
targetScope = 'resourceGroup'

@description('The environment (ADR 0016).')
@allowed([
  'dev'
  'prod'
])
param environment string

@description('Region of every resource (ADR 0006).')
param location string = resourceGroup().location

@description('Daily cap of the Log Analytics workspace in GB (ADR 0007), as a string: Bicep has no decimal type.')
param logDailyCapGb string

@description('Days that Log Analytics keeps data; 30 is the default and is included in the ingestion price (ADR 0007).')
@minValue(30)
param logRetentionDays int = 30

@description('Shared throughput of the database in RU/s, the free tier allowance (ADR 0000, ADR 0008).')
@maxValue(1000)
param cosmosThroughput int = 1000

// Workload name used in every resource name: <type>-signallog-<env> (ADR 0016, CAF abbreviations)
var workload = 'signallog'

// Names that must be unique in all of Azure end with a suffix derived from the resource group, so they do not
// collide with someone else's and stay the same on every deployment
var suffix = take(uniqueString(resourceGroup().id), 6)

var tags = {
  app: workload
  env: environment
  repo: 'https://github.com/AlexeyGane/signallog'
}

module monitoring 'modules/monitoring.bicep' = {
  name: 'monitoring'
  params: {
    workspaceName: 'log-${workload}-${environment}'
    insightsName: 'appi-${workload}-${environment}'
    location: location
    tags: tags
    dailyCapGb: logDailyCapGb
    retentionDays: logRetentionDays
  }
}

module storage 'modules/storage.bicep' = {
  name: 'storage'
  params: {
    name: 'st${workload}${environment}${suffix}'
    location: location
    tags: tags
  }
}

module messaging 'modules/messaging.bicep' = {
  name: 'messaging'
  params: {
    name: 'sbns-${workload}-${environment}-${suffix}'
    location: location
    tags: tags
  }
}

module database 'modules/database.bicep' = {
  name: 'database'
  params: {
    name: 'cosmos-${workload}-${environment}-${suffix}'
    location: location
    tags: tags
    throughput: cosmosThroughput
  }
}

@description('Resource ID of the Application Insights component, which the function apps report to.')
output insightsId string = monitoring.outputs.insightsId

@description('Name of the storage account of the function apps.')
output storageAccountName string = storage.outputs.name

@description('Host name of the Service Bus namespace, for ServiceBus__fullyQualifiedNamespace.')
output serviceBusHostName string = messaging.outputs.hostName

@description('Endpoint of the Cosmos DB account, for the account endpoint of the ingestion.')
output cosmosEndpoint string = database.outputs.endpoint
