// The resources of one environment in rg-signallog-<env> (ADR 0016): monitoring, the storage of the function apps,
// messaging, the database, the roles of the people who read its data, the function apps of the ingress, the
// ingestion and the adapters with their roles (ADR 0005, ADR 0006), and the Static Web App of the web UI (ADR 0015).
// GitHub Actions deploys it as the deployment stack stack-signallog-<env> with the identity of the environment
// (iac.yml); a pull request shows its what-if. The code of the apps and the site reach the environment with their
// own workflows (ADR 0023).
targetScope = 'resourceGroup'

@description('The environment (ADR 0016).')
@allowed([
  'dev'
  'prod'
])
param environment string

@description('Region of every resource (ADR 0006), apart from the Static Web App.')
param location string = resourceGroup().location

@description('Region of the Static Web App: it places only managed functions, which SignalLog has none of (ADR 0016).')
param webLocation string = 'eastus2'

@description('Daily cap of the Log Analytics workspace in GB (ADR 0007), as a string: Bicep has no decimal type.')
param logDailyCapGb string

@description('Days that Log Analytics keeps data; 30 is the default and is included in the ingestion price (ADR 0007).')
@minValue(30)
param logRetentionDays int = 30

@description('Shared throughput of the database in RU/s, the free tier allowance (ADR 0000, ADR 0008).')
@maxValue(1000)
param cosmosThroughput int = 1000

// The app registrations come from eng/azure/Initialize-IngressApplication.ps1 and Initialize-IngestionApi.ps1, which
// the owner runs: a deployment stack cannot create them (ADR 0005)
@description('Client ID of the app registration SignalLog Ingress: the audience of the tokens the ingress accepts.')
param ingressClientId string

@description('Client ID of SignalLog Ingestion API: the audience of the tokens that the gateway accepts (ADR 0010).')
param ingestionApiClientId string

@description('Address for the notifications of API Management, which the service requires.')
param apiManagementPublisherEmail string

@description('Object IDs of the people who read the data in Cosmos DB and Service Bus (ADR 0005 revision 3).')
param dataReaderPrincipalIds string[] = []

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

module dataReaders 'modules/data-readers.bicep' = {
  name: 'data-readers'
  params: {
    principalIds: dataReaderPrincipalIds
    cosmosAccountName: database.outputs.name
    serviceBusNamespaceName: messaging.outputs.name
  }
}

// Names of the function apps: unique in Azure, because they are part of the host names
var ingressName = 'func-${workload}-ingress-${environment}-${suffix}'
var ingestionName = 'func-${workload}-ingestion-${environment}-${suffix}'
var adaptersName = 'func-${workload}-adapters-${environment}-${suffix}'

// The client of the Service Bus SDK and the trigger read the namespace from <section>__fullyQualifiedNamespace and
// sign in with the identity of the app
var serviceBusNamespaceSetting = { name: 'ServiceBus__fullyQualifiedNamespace', value: messaging.outputs.hostName }

// The ingestion gateway (ADR 0010); its API follows the ingress, see ticks-api.bicep
var tickSchemaName = 'price-tick-v1'

module apiManagement 'modules/api-management.bicep' = {
  name: 'api-management'
  params: {
    name: 'apim-${workload}-${environment}-${suffix}'
    location: location
    tags: tags
    publisherEmail: apiManagementPublisherEmail
    schemaName: tickSchemaName
  }
}

// Accepts a tick and sends it to the topic price-ticks. Only API Management calls it: App Service authentication
// accepts only tokens for SignalLog Ingress of the identity of the gateway (ADR 0005, ADR 0010)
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
    authenticationAllowedPrincipalIds: [
      apiManagement.outputs.principalId
    ]
  }
}

module ticksApi 'modules/ticks-api.bicep' = {
  name: 'ticks-api'
  params: {
    serviceName: apiManagement.outputs.name
    schemaName: tickSchemaName
    apiClientId: ingestionApiClientId
    ingressClientId: ingressClientId
    ingressHostName: ingress.outputs.hostName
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
      // Every completed message logs two HTTP calls at Information; in Azure they would fill the daily cap of Log
      // Analytics (ADR 0007). Locally local.settings.json does the same
      { name: 'Logging__LogLevel__System.Net.Http.HttpClient', value: 'Warning' }
    ]
    serviceBusNamespaceName: messaging.outputs.name
    serviceBusReceiverSubscription: '${messaging.outputs.topicName}/persist'
    cosmosAccountName: database.outputs.name
    cosmosDatabaseName: database.outputs.databaseName
  }
}

// The adapters send ticks through the gateway with a token of their identity for SignalLog Ingestion API; the owner
// gives that identity the app role Prices.Publish (Initialize-IngestionApi.ps1). The replay adapter stays disabled:
// the owner turns it on for a test window with Set-ReplayAdapter.ps1, and the next deployment turns it off again
// (ADR 0000). It needs no data role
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
      { name: 'Ingress__BaseAddress', value: '${apiManagement.outputs.gatewayUrl}/' }
      { name: 'Ingress__Audience', value: 'api://${ingestionApiClientId}' }
      { name: 'ReplayAdapterSchedule', value: '*/10 * * * * *' }
      { name: 'AzureWebJobs.ReplayAdapter.Disabled', value: 'true' }
      // Every request to the gateway logs about a dozen lines at Information, as the ingestion does (ADR 0007)
      { name: 'Logging__LogLevel__System.Net.Http.HttpClient', value: 'Warning' }
    ]
  }
}

// Hosts the web UI (ADR 0015, ADR 0022); web.yml deploys the site to it. Public until the web UI gets its sign-in
// with Microsoft Entra ID (ADR 0016 revision 6)
module web 'modules/static-web-app.bicep' = {
  name: 'static-web-app'
  params: {
    name: 'stapp-${workload}-${environment}-${suffix}'
    location: webLocation
    tags: tags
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

@description('Names of the function apps and the projects that functions.yml publishes to them (ADR 0023).')
output functionApps { name: string, project: string }[] = [
  { name: ingress.outputs.name, project: 'src/SignalLog.Ingress' }
  { name: ingestion.outputs.name, project: 'src/SignalLog.Ingestion' }
  { name: adapters.outputs.name, project: 'src/SignalLog.Adapters' }
]

@description('Host name of the ingress, which accepts only API Management.')
output ingressHostName string = ingress.outputs.hostName

@description('URL of the operation of the gateway where a tick is posted.')
output ticksUrl string = ticksApi.outputs.ticksUrl

@description('Name and default host name of the Static Web App that web.yml deploys the web UI to (ADR 0023).')
output webApp { name: string, hostName: string } = {
  name: web.outputs.name
  hostName: web.outputs.hostName
}
