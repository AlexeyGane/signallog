// The resources of one environment in rg-signallog-<env> (ADR 0016): monitoring, the storage of the function apps,
// messaging, the database, and the function apps of the ingress, the ingestion and the adapters with their roles
// (ADR 0005, ADR 0006). GitHub Actions deploys it as the deployment stack stack-signallog-<env> with the identity of
// the environment and then publishes the code of the apps (iac.yml); a pull request shows its what-if.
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

// The app registration comes from eng/azure/Initialize-IngressApplication.ps1, which the owner runs
@description('Client ID of the app registration SignalLog Ingress: the audience of the tokens the ingress accepts.')
param ingressClientId string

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

// Names of the function apps: unique in Azure, because they are part of the host names
var ingressName = 'func-${workload}-ingress-${environment}-${suffix}'
var ingestionName = 'func-${workload}-ingestion-${environment}-${suffix}'
var adaptersName = 'func-${workload}-adapters-${environment}-${suffix}'

// The client of the Service Bus SDK and the trigger read the namespace from <section>__fullyQualifiedNamespace and
// sign in with the identity of the app
var serviceBusNamespaceSetting = { name: 'ServiceBus__fullyQualifiedNamespace', value: messaging.outputs.hostName }

// Accepts a tick and sends it to the topic price-ticks; until API Management (AB#67) only Microsoft Entra tokens for
// SignalLog Ingress reach it (ADR 0005)
module ingress 'modules/function-app.bicep' = {
  name: 'function-app-ingress'
  params: {
    name: ingressName
    planName: 'asp-${workload}-ingress-${environment}'
    location: location
    tags: tags
    storageAccountName: storage.outputs.name
    insightsName: monitoring.outputs.insightsName
    maximumInstanceCount: 10
    appSettings: [
      serviceBusNamespaceSetting
    ]
    serviceBusNamespaceName: messaging.outputs.name
    serviceBusSenderTopic: messaging.outputs.topicName
    authenticationClientId: ingressClientId
  }
}

// Receives ticks from the subscription persist and writes them to Cosmos DB (ADR 0008, ADR 0009)
module ingestion 'modules/function-app.bicep' = {
  name: 'function-app-ingestion'
  params: {
    name: ingestionName
    planName: 'asp-${workload}-ingestion-${environment}'
    location: location
    tags: tags
    storageAccountName: storage.outputs.name
    insightsName: monitoring.outputs.insightsName
    maximumInstanceCount: 10
    appSettings: [
      serviceBusNamespaceSetting
      { name: 'Cosmos__AccountEndpoint', value: database.outputs.endpoint }
      { name: 'Cosmos__DatabaseName', value: database.outputs.databaseName }
    ]
    serviceBusNamespaceName: messaging.outputs.name
    serviceBusReceiverSubscription: '${messaging.outputs.topicName}/persist'
    cosmosAccountName: database.outputs.name
    cosmosDatabaseName: database.outputs.databaseName
  }
}

// The adapters send ticks to the ingress. The replay adapter stays disabled until it can sign in through API
// Management (AB#67); it needs no data role
module adapters 'modules/function-app.bicep' = {
  name: 'function-app-adapters'
  params: {
    name: adaptersName
    planName: 'asp-${workload}-adapters-${environment}'
    location: location
    tags: tags
    storageAccountName: storage.outputs.name
    insightsName: monitoring.outputs.insightsName
    maximumInstanceCount: 1
    appSettings: [
      { name: 'Ingress__BaseAddress', value: 'https://${ingress.outputs.hostName}/' }
      { name: 'ReplayAdapterSchedule', value: '*/10 * * * * *' }
      { name: 'AzureWebJobs.ReplayAdapter.Disabled', value: 'true' }
    ]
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

@description('Names of the function apps and the projects that iac.yml publishes to them.')
output functionApps { name: string, project: string }[] = [
  { name: ingress.outputs.name, project: 'src/SignalLog.Ingress' }
  { name: ingestion.outputs.name, project: 'src/SignalLog.Ingestion' }
  { name: adapters.outputs.name, project: 'src/SignalLog.Adapters' }
]

@description('Host name of the ingress, where a tick is posted.')
output ingressHostName string = ingress.outputs.hostName
