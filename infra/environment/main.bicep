// The resources of one environment in rg-signallog-<env> (ADR 0016): monitoring, the storage of the function apps,
// messaging, the database, the roles of the people who read its data, the function apps of the ingress, the
// ingestion, the adapters and the Query API with their roles (ADR 0005, ADR 0006), the gateway with its APIs
// (ADR 0010, ADR 0024), the queue and the state of the live demo (ADR 0024), and the Static Web App of the web UI
// (ADR 0015).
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

// The app registrations come from eng/azure/Initialize-IngressApplication.ps1, Initialize-IngestionApi.ps1 and
// Initialize-QueryApplication.ps1, which the owner runs: a deployment stack cannot create them (ADR 0005)
// 100 ticks of about 550 bytes are 55 KB, so a full envelope stays below maxRequestBytes. The gateway and the adapters
// get the same number: https://alexeygane.github.io/signallog/adr/0026-market-activity-model-and-load-targets/#packing
@description('The most ticks of one envelope.')
@minValue(1)
param envelopeMaxTicks int = 100

// 64 KiB, the limit of the gateway since its first version. More than 102,400 needs Persist__MaxBodyBytes of the
// ingestion raised first, or it dead-letters what the gateway lets through
@description('The largest request body in bytes that the gateway lets through to the ingress.')
@maxValue(102400)
param maxRequestBytes int = 65536

@description('Client ID of the app registration SignalLog Ingress: the audience of the tokens the ingress accepts.')
param ingressClientId string

@description('Client ID of SignalLog Ingestion API: the audience of the tokens that the gateway accepts (ADR 0010).')
param ingestionApiClientId string

@description('Client ID of the app registration SignalLog Query: the audience of the tokens the Query API accepts.')
param queryClientId string

@description('Address for the notifications of API Management, which the service requires.')
param apiManagementPublisherEmail string

@description('Object IDs of the people who read the data in Cosmos DB and Service Bus (ADR 0005 revision 3).')
param dataReaderPrincipalIds string[] = []

@description('Object IDs of the identities that load contracts/reference into Cosmos DB: iac.yml (ADR 0025).')
param referenceDataWriterPrincipalIds string[] = []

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

// Mail to the owners of the subscription when ticks are dead-lettered, pile up or are not taken (ADR 0009)
module alerts 'modules/alerts.bicep' = {
  name: 'alerts'
  params: {
    actionGroupName: 'ag-${workload}-${environment}'
    ruleNamePrefix: 'alert-${workload}'
    ruleNameSuffix: environment
    tags: tags
    serviceBusNamespaceId: messaging.outputs.namespaceId
    topicName: messaging.outputs.topicName
    replayDemoQueueName: messaging.outputs.replayDemoQueueName
    // 5 MB of 1 GB: over an hour of ticks at 5 per second that nobody took, and days before the topic is full
    // https://alexeygane.github.io/signallog/adr/0009-event-driven-ingestion/#alerts
    topicSizeThresholdBytes: 5242880
    // With 32 messages per run the ingestion empties the topic within seconds, so 10 that stay for minutes mean a stop
    waitingMessagesThreshold: 10
  }
}

module database 'modules/database.bicep' = {
  name: 'database'
  params: {
    name: 'cosmos-${workload}-${environment}-${suffix}'
    location: location
    tags: tags
    throughput: cosmosThroughput
    referenceDataWriterPrincipalIds: referenceDataWriterPrincipalIds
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
var apiName = 'func-${workload}-api-${environment}-${suffix}'

// The client of the Service Bus SDK and the trigger read the namespace from <section>__fullyQualifiedNamespace and
// sign in with the identity of the app
var serviceBusNamespaceSetting = { name: 'ServiceBus__fullyQualifiedNamespace', value: messaging.outputs.hostName }

// The kill switch of the live demo on the API and the adapters (ADR 0024): every deployment turns the demo on again
var demoEnabledSetting = { name: 'Demo__Enabled', value: 'true' }

// The length of a slot of the live demo: the API and the adapters must name the same slots, so both get this value.
// Every number of the demo is explained in https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers
var demoSlotLengthSetting = { name: 'Demo__SlotLength', value: '00:00:10' }

// The ingestion gateway (ADR 0010); its API follows the ingress, see ticks-api.bicep
var tickSchemaName = 'price-tick-v1'
var envelopeSchemaName = 'price-tick-envelope-v1'

module apiManagement 'modules/api-management.bicep' = {
  name: 'api-management'
  params: {
    name: 'apim-${workload}-${environment}-${suffix}'
    location: location
    tags: tags
    publisherEmail: apiManagementPublisherEmail
    schemaName: tickSchemaName
    envelopeSchemaName: envelopeSchemaName
    envelopeMaxTicks: envelopeMaxTicks
  }
}

// Accepts a tick or an envelope of ticks and sends it to the topic price-ticks. Only API Management calls it: App
// Service authentication accepts only tokens for SignalLog Ingress of the identity of the gateway (ADR 0005, ADR 0010)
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
    // It checks a tick against the schema and sends it on: little work per call, so the smallest instance (ADR 0024)
    instanceMemoryMB: 512
    appSettings: [
      serviceBusNamespaceSetting
      // Envelopes travel compressed; identity keeps them readable in the portal (ADR 0009, Envelopes)
      { name: 'Ingress__EnvelopeEncoding', value: 'gzip' }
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
    envelopeSchemaName: envelopeSchemaName
    maxRequestBytes: maxRequestBytes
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
    // One instance: one run takes up to 32 messages (host.json), and 5 ticks per second need less than one. With 10 the
    // app ran on 2 to 5 instances, each billed, and the start of a new one held prices back. A higher rate needs a new
    // measurement: https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#ingestion-instances
    // [ms-functions-event-driven-scaling]: https://learn.microsoft.com/azure/azure-functions/event-driven-scaling
    maximumInstanceCount: 1
    // Its working set peaked at 618 MB at 5 ticks per second, and the smallest instance offers 784 MB with the share of
    // the platform (ADR 0024, First run) [ms-flex-consumption-plan]: https://learn.microsoft.com/azure/azure-functions/flex-consumption-plan
    // 2048 is the way back if a higher rate needs more memory or cores; the owner sets it by hand, see
    // https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#ingestion-memory
    instanceMemoryMB: 512
    appSettings: [
      serviceBusNamespaceSetting
      { name: 'Cosmos__AccountEndpoint', value: database.outputs.endpoint }
      { name: 'Cosmos__DatabaseName', value: database.outputs.databaseName }
      // The metric of the age of a tick: the targets of NFR-PERF-02 and the buckets in seconds (ADR 0007)
      { name: 'TickAge__WarmTarget', value: '00:00:02' }
      { name: 'TickAge__ColdStartTarget', value: '00:00:10' }
      { name: 'TickAge__BucketBounds', value: '0.05, 0.1, 0.25, 0.5, 1, 5, 30, 60' }
      // The limits of one run: less than the lock of the subscription, 1 minute (messaging.bicep), and no body larger
      // than 100 KiB, above what the gateway lets through. Why these values:
      // https://alexeygane.github.io/signallog/adr/0026-market-activity-model-and-load-targets/#ingestion-limits
      { name: 'Persist__HistoryTimeLimit', value: '00:00:40' }
      { name: 'Persist__TotalTimeLimit', value: '00:00:50' }
      { name: 'Persist__MaxBodyBytes', value: '102400' }
    ]
    serviceBusNamespaceName: messaging.outputs.name
    serviceBusReceiverSubscription: '${messaging.outputs.topicName}/persist'
    cosmosAccountName: database.outputs.name
    cosmosDatabaseName: database.outputs.databaseName
  }
}

// The adapters send ticks through the gateway with a token of their identity for SignalLog Ingestion API; the owner
// gives that identity the app role Prices.Publish (Initialize-IngestionApi.ps1). The timer of the replay adapter stays
// disabled: the owner turns it on for a test window with Set-ReplayAdapter.ps1, and the next deployment turns it off
// again (ADR 0000). While the live demo runs, the function ReplayDemo runs the replay once per message of the queue
// replay-demo and schedules the next one (ADR 0024). The app reads the business day calendars and the state of the
// demo and nothing else of the database (ADR 0025, ADR 0024)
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
    instanceMemoryMB: 512
    appSettings: [
      { name: 'Ingress__BaseAddress', value: '${apiManagement.outputs.gatewayUrl}/' }
      { name: 'Ingress__Audience', value: 'api://${ingestionApiClientId}' }
      { name: 'Cosmos__AccountEndpoint', value: database.outputs.endpoint }
      { name: 'Cosmos__DatabaseName', value: database.outputs.databaseName }
      { name: 'ReplayAdapterSchedule', value: '*/10 * * * * *' }
      { name: 'AzureWebJobs.ReplayAdapter.Disabled', value: 'true' }
      serviceBusNamespaceSetting
      // The kill switch of the live demo; Set-LiveDemo.ps1 turns it off and on (ADR 0024)
      demoEnabledSetting
      // The live demo: ticks per second for all instruments together, 5 by the decision of the owner, although the code
      // takes up to 80 (ADR 0026); how many envelopes may wait for the answer of the gateway at once; and how late a
      // tick may be sent before it is left out. Why these values:
      // https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers
      { name: 'Demo__TicksPerSecond', value: '5' }
      { name: 'Demo__MaxInFlight', value: '4' }
      { name: 'Demo__MaxLateness', value: '00:00:02' }
      // An envelope leaves 250 ms after its first tick, or full. Why these values:
      // https://alexeygane.github.io/signallog/adr/0026-market-activity-model-and-load-targets/#packing
      { name: 'Demo__EnvelopeInterval', value: '00:00:00.250' }
      { name: 'Demo__EnvelopeMaxTicks', value: string(envelopeMaxTicks) }
      demoSlotLengthSetting
    ]
    cosmosAccountName: database.outputs.name
    cosmosDatabaseName: database.outputs.databaseName
    cosmosDataRole: 'reader'
    cosmosContainerNames: [
      'business-calendars'
      'demo'
    ]
    serviceBusNamespaceName: messaging.outputs.name
    serviceBusReceiverQueue: messaging.outputs.replayDemoQueueName
    serviceBusSenderQueue: messaging.outputs.replayDemoQueueName
  }
}

// Hosts the web UI (ADR 0015, ADR 0022); web.yml deploys the site to it. Public by design: visitors don't sign in
// (ADR 0024)
module web 'modules/static-web-app.bicep' = {
  name: 'static-web-app'
  params: {
    name: 'stapp-${workload}-${environment}-${suffix}'
    location: webLocation
    tags: tags
  }
}

// Reads the prices for the web UI and keeps the lease of the live demo (ADR 0024). Only API Management calls it: App
// Service authentication accepts only tokens for SignalLog Query of the identity of the gateway, as at the ingress. It
// reads the database, writes only the container demo, and schedules the slots of the demo on the queue replay-demo
module api 'modules/function-app.bicep' = {
  name: 'function-app-api'
  params: {
    name: apiName
    planName: 'asp-${workload}-api-${environment}'
    location: location
    tags: tags
    storageAccountName: storage.outputs.name
    insightsName: monitoring.outputs.insightsName
    // Two instances bound the cost of anonymous reads (ADR 0000); the gateway caps the calls in flight too
    maximumInstanceCount: 2
    instanceMemoryMB: 512
    appSettings: [
      { name: 'Cosmos__AccountEndpoint', value: database.outputs.endpoint }
      { name: 'Cosmos__DatabaseName', value: database.outputs.databaseName }
      // The request units of each read of bars stay in the logs: a page reads bars once a minute (ADR 0007). The app
      // writes the record, then the host lets it through under the category of the function
      { name: 'Logging__LogLevel__SignalLog.Api', value: 'Information' }
      { name: 'AzureFunctionsJobHost__logging__logLevel__Function.GetBars.User', value: 'Information' }
      { name: 'AzureFunctionsJobHost__logging__logLevel__Function.GetBarSeries.User', value: 'Information' }
      serviceBusNamespaceSetting
      demoEnabledSetting
      // The quotas of the live demo in minutes per UTC day (ADR 0024); the owner may change them without a deployment
      { name: 'Demo__LinkMinutesPerDay', value: '60' }
      { name: 'Demo__GlobalMinutesPerDay', value: '60' }
      // Minutes without activity after which the web UI stops its heartbeats; the status tells the web UI
      { name: 'Demo__IdleMinutes', value: '5' }
      demoSlotLengthSetting
    ]
    cosmosAccountName: database.outputs.name
    cosmosDatabaseName: database.outputs.databaseName
    cosmosDataRole: 'reader'
    cosmosWriterContainerName: 'demo'
    serviceBusNamespaceName: messaging.outputs.name
    serviceBusSenderQueue: messaging.outputs.replayDemoQueueName
    authenticationClientId: queryClientId
    authenticationAllowedPrincipalIds: [
      apiManagement.outputs.principalId
    ]
  }
}

// The public reads of the web UI on the gateway (ADR 0024); the local Vite server may call them too, for development
module queryApi 'modules/query-api.bicep' = {
  name: 'query-api'
  params: {
    serviceName: apiManagement.outputs.name
    queryClientId: queryClientId
    apiHostName: api.outputs.hostName
    allowedOrigins: [
      'https://${web.outputs.hostName}'
      'http://localhost:5173'
    ]
  }
}

// The live demo operations of the web UI on the gateway (ADR 0024), with the same origins as the Query API
module demoApi 'modules/demo-api.bicep' = {
  name: 'demo-api'
  params: {
    serviceName: apiManagement.outputs.name
    queryClientId: queryClientId
    apiHostName: api.outputs.hostName
    allowedOrigins: [
      'https://${web.outputs.hostName}'
      'http://localhost:5173'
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

@description('Name of the Cosmos DB database, for the load of the reference data (ADR 0025).')
output cosmosDatabaseName string = database.outputs.databaseName

@description('Names of the function apps and the projects that functions.yml publishes to them (ADR 0023).')
output functionApps { name: string, project: string }[] = [
  { name: ingress.outputs.name, project: 'src/SignalLog.Ingress' }
  { name: ingestion.outputs.name, project: 'src/SignalLog.Ingestion' }
  { name: adapters.outputs.name, project: 'src/SignalLog.Adapters' }
  { name: api.outputs.name, project: 'src/SignalLog.Api' }
]

@description('Host name of the ingress, which accepts only API Management.')
output ingressHostName string = ingress.outputs.hostName

@description('URL of the operation of the gateway where a tick is posted.')
output ticksUrl string = ticksApi.outputs.ticksUrl

@description('Base URL of the Query API on the gateway, which the web UI calls (ADR 0024).')
output queryUrl string = queryApi.outputs.queryUrl

@description('Base URL of the live demo API on the gateway, which the web UI calls (ADR 0024).')
output demoUrl string = demoApi.outputs.demoUrl

@description('Name and default host name of the Static Web App that web.yml deploys the web UI to (ADR 0023).')
output webApp { name: string, hostName: string } = {
  name: web.outputs.name
  hostName: web.outputs.hostName
}
