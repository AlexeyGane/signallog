// One function app of an environment on its own Flex Consumption plan (ADR 0006), with a system-assigned identity
// and only the roles that it needs (ADR 0005): its deployment and host storage, Application Insights, and the data
// roles that the caller names. The names of the role assignments come from the resource ID of the app, which is
// known before the deployment starts, so what-if can show them.
targetScope = 'resourceGroup'

@description('Name of the function app: unique in Azure, because it is part of the host name.')
param name string

@description('Name of its Flex Consumption plan.')
param planName string

@description('Region of the app and its plan.')
param location string

@description('Tags of the app and its plan.')
param tags object

@description('Storage account of the functions host and of the deployment packages (storage.bicep).')
param storageAccountName string

@description('Application Insights component that the app reports to (monitoring.bicep).')
param insightsName string

@description('Settings of the app beyond those of the host, monitoring and storage.')
param appSettings { name: string, value: string }[] = []

@description('Instances that the app may scale out to: a guard on cost (ADR 0000).')
@minValue(1)
param maximumInstanceCount int

@description('Memory of each instance in MB, which sets its share of CPU and its price per second (ADR 0024).')
@allowed([
  512
  2048
  4096
])
param instanceMemoryMB int

@description('Topic that the app sends to: Azure Service Bus Data Sender on it (ADR 0005). Empty for none.')
param serviceBusSenderTopic string = ''

@description('Subscription (topic/subscription) that the app receives from: Azure Service Bus Data Receiver on it.')
param serviceBusReceiverSubscription string = ''

@description('Queue that the app sends to: Azure Service Bus Data Sender on it (ADR 0024). Empty for none.')
param serviceBusSenderQueue string = ''

@description('Queue that the app receives from: Azure Service Bus Data Receiver on it (ADR 0024). Empty for none.')
param serviceBusReceiverQueue string = ''

@description('Service Bus namespace of the topic, the subscription and the queues.')
param serviceBusNamespaceName string = ''

@description('Cosmos DB account of the database that the app uses: a built-in data role on the database. Empty: none.')
param cosmosAccountName string = ''

@description('The built-in data role on that database: contributor writes, reader only reads (ADR 0005).')
@allowed([
  'contributor'
  'reader'
])
param cosmosDataRole string = 'contributor'

@description('Database of that account.')
param cosmosDatabaseName string = ''

@description('Containers of that database to scope the role to, one assignment each (ADR 0025). Empty: the database.')
param cosmosContainerNames string[] = []

@description('A container of that database that the app also writes: Data Contributor on it (ADR 0024). Empty: none.')
param cosmosWriterContainerName string = ''

@description('Client ID of the app registration whose tokens App Service authentication accepts. Empty: none.')
param authenticationClientId string = ''

@description('Object IDs of the only identities whose tokens App Service authentication accepts. Empty: any.')
param authenticationAllowedPrincipalIds string[] = []

// Built-in roles (Azure built-in roles): the host keeps its leases and the deployment package in blobs; the app
// sends telemetry with its identity; the data roles of ADR 0005
var storageBlobDataOwnerRoleId = 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'
var monitoringMetricsPublisherRoleId = '3913510d-42f4-4e42-8a64-420c390055eb'
var serviceBusDataSenderRoleId = '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39'
var serviceBusDataReceiverRoleId = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'
var cosmosDataContributorRoleId = '00000000-0000-0000-0000-000000000002'
var cosmosDataReaderRoleId = '00000000-0000-0000-0000-000000000001'
var cosmosDataRoleId = cosmosDataRole == 'reader' ? cosmosDataReaderRoleId : cosmosDataContributorRoleId

var samplingSettings = 'AzureFunctionsJobHost__logging__applicationInsights__samplingSettings'

// Each app keeps its packages in its own container, so two apps never overwrite each other's package
var deploymentContainerName = 'deploy-${name}'

// What reaches Application Insights (ADR 0007 revision 1). App settings, not host.json: a local run under Aspire keeps
// all its telemetry (ADR 0028), and the owner can change one for a while without a deployment. A setting
// AzureFunctionsJobHost__<path> overrides the value of that path in host.json [ms-functions-host-json]
// [ms-functions-host-json]: https://learn.microsoft.com/azure/azure-functions/functions-host-json
var telemetrySettings = [
  // The code of the app and the host log warnings and errors; exceptions are errors
  { name: 'Logging__LogLevel__Default', value: 'Warning' }
  { name: 'AzureFunctionsJobHost__logging__logLevel__default', value: 'Warning' }
  // The host writes the request of each invocation and the counts per function at Information
  // [ms-functions-configure-monitoring]
  // [ms-functions-configure-monitoring]: https://learn.microsoft.com/azure/azure-functions/configure-monitoring
  { name: 'AzureFunctionsJobHost__logging__logLevel__Host.Results', value: 'Information' }
  { name: 'AzureFunctionsJobHost__logging__logLevel__Host.Aggregator', value: 'Information' }
  // Only requests are sampled, so an exception, a warning or a dead-letter event is never dropped
  { name: '${samplingSettings}__includedTypes', value: 'Request' }
  // Requests per second that each instance keeps, and how often it measures the rate of invocations. The setting for
  // samplingPercentageDecreaseTimeout is left out: its name has 104 characters, and with a name over 100 App Service
  // refuses every change of the app settings outside a deployment, the switch of the live demo included
  { name: '${samplingSettings}__maxTelemetryItemsPerSecond', value: '0.5' }
  { name: '${samplingSettings}__evaluationInterval', value: '00:00:15' }
]

var receiverParts = split(serviceBusReceiverSubscription, '/')

resource storageAccount 'Microsoft.Storage/storageAccounts@2025-01-01' existing = {
  name: storageAccountName

  resource blobService 'blobServices' existing = {
    name: 'default'
  }
}

resource deploymentContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2025-01-01' = {
  parent: storageAccount::blobService
  name: deploymentContainerName
}

resource insights 'Microsoft.Insights/components@2020-02-02' existing = {
  name: insightsName
}

resource plan 'Microsoft.Web/serverfarms@2024-11-01' = {
  name: planName
  location: location
  tags: tags
  kind: 'functionapp'
  sku: {
    name: 'FC1'
    tier: 'FlexConsumption'
  }
  properties: {
    reserved: true
  }
}

resource site 'Microsoft.Web/sites@2024-11-01' = {
  name: name
  location: location
  tags: tags
  kind: 'functionapp,linux'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    functionAppConfig: {
      deployment: {
        storage: {
          type: 'blobContainer'
          value: '${storageAccount.properties.primaryEndpoints.blob}${deploymentContainerName}'
          authentication: {
            type: 'SystemAssignedIdentity'
          }
        }
      }
      scaleAndConcurrency: {
        maximumInstanceCount: maximumInstanceCount
        instanceMemoryMB: instanceMemoryMB
      }
      runtime: {
        name: 'dotnet-isolated'
        version: '10.0'
      }
    }
    siteConfig: {
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      appSettings: concat(
        [
          // The host signs in to its storage with the identity of the app: shared keys are off (ADR 0005)
          { name: 'AzureWebJobsStorage__accountName', value: storageAccount.name }
          { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: insights.properties.ConnectionString }
          // Telemetry is accepted only with the identity of the app (Monitoring Metrics Publisher)
          { name: 'APPLICATIONINSIGHTS_AUTHENTICATION_STRING', value: 'Authorization=AAD' }
        ],
        telemetrySettings,
        appSettings
      )
    }
  }
  dependsOn: [
    deploymentContainer
  ]
}

// App Service authentication: only Microsoft Entra access tokens for the app registration reach the functions; any
// other request gets HTTP 401 (ADR 0005, ADR 0010). With allowed principals, a token of any other identity gets
// HTTP 403: the check compares the oid claim of the token with the list (ADR 0005 revision 2)
resource authentication 'Microsoft.Web/sites/config@2024-11-01' = if (!empty(authenticationClientId)) {
  parent: site
  name: 'authsettingsV2'
  properties: {
    platform: {
      enabled: true
    }
    globalValidation: {
      requireAuthentication: true
      unauthenticatedClientAction: 'Return401'
    }
    identityProviders: {
      azureActiveDirectory: {
        enabled: true
        registration: {
          clientId: authenticationClientId
          openIdIssuer: '${environment().authentication.loginEndpoint}${tenant().tenantId}/v2.0'
        }
        // The policy only when there are principals: Azure may refuse a property sent as null (AB#65)
        validation: union(
          {
            allowedAudiences: [
              authenticationClientId
              'api://${authenticationClientId}'
            ]
          },
          empty(authenticationAllowedPrincipalIds)
            ? {}
            : {
                defaultAuthorizationPolicy: {
                  allowedPrincipals: {
                    identities: authenticationAllowedPrincipalIds
                  }
                }
              }
        )
      }
    }
    login: {
      tokenStore: {
        enabled: false
      }
    }
  }
}

resource hostStorage 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storageAccount.id, site.id, storageBlobDataOwnerRoleId)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataOwnerRoleId)
    principalId: site.identity.principalId
    principalType: 'ServicePrincipal'
    description: 'The functions host of ${name} keeps its leases and its deployment package in blobs (ADR 0006).'
  }
}

resource telemetry 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(insights.id, site.id, monitoringMetricsPublisherRoleId)
  scope: insights
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      monitoringMetricsPublisherRoleId
    )
    principalId: site.identity.principalId
    principalType: 'ServicePrincipal'
    description: '${name} sends its telemetry with its identity (ADR 0007).'
  }
}

resource namespace 'Microsoft.ServiceBus/namespaces@2024-01-01' existing = if (!empty(serviceBusNamespaceName)) {
  name: serviceBusNamespaceName

  resource senderTopic 'topics' existing = if (!empty(serviceBusSenderTopic)) {
    name: serviceBusSenderTopic
  }

  resource senderQueue 'queues' existing = if (!empty(serviceBusSenderQueue)) {
    name: serviceBusSenderQueue
  }

  resource receiverQueue 'queues' existing = if (!empty(serviceBusReceiverQueue)) {
    name: serviceBusReceiverQueue
  }

  resource receiverTopic 'topics' existing = if (!empty(serviceBusReceiverSubscription)) {
    name: receiverParts[0]

    resource subscription 'subscriptions' existing = {
      name: last(receiverParts)
    }
  }
}

resource sender 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(serviceBusSenderTopic)) {
  name: guid(namespace::senderTopic.id, site.id, serviceBusDataSenderRoleId)
  scope: namespace::senderTopic
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', serviceBusDataSenderRoleId)
    principalId: site.identity.principalId
    principalType: 'ServicePrincipal'
    description: '${name} sends ticks to the topic ${serviceBusSenderTopic} (ADR 0005).'
  }
}

resource receiver 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(serviceBusReceiverSubscription)) {
  name: guid(namespace::receiverTopic::subscription.id, site.id, serviceBusDataReceiverRoleId)
  scope: namespace::receiverTopic::subscription
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', serviceBusDataReceiverRoleId)
    principalId: site.identity.principalId
    principalType: 'ServicePrincipal'
    description: '${name} receives ticks from the subscription ${serviceBusReceiverSubscription} (ADR 0005).'
  }
}

// A switched-off queue assignment needs a name of its own. With an empty queue, resourceId drops the empty segment,
// so the ID of the queue is the ID of the namespace, as for an empty topic: the switched-off queue and topic
// assignments of one role had the same name, and ARM rejected the template (iac.yml run 50803771172). A queue that is
// set keeps the name that it had.
var senderQueueId = empty(serviceBusSenderQueue) ? '${namespace.id}/queues' : namespace::senderQueue.id
var receiverQueueId = empty(serviceBusReceiverQueue) ? '${namespace.id}/queues' : namespace::receiverQueue.id

resource queueSender 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(serviceBusSenderQueue)) {
  name: guid(senderQueueId, site.id, serviceBusDataSenderRoleId)
  scope: namespace::senderQueue
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', serviceBusDataSenderRoleId)
    principalId: site.identity.principalId
    principalType: 'ServicePrincipal'
    description: '${name} schedules the slots of the live demo on the queue ${serviceBusSenderQueue} (ADR 0024).'
  }
}

resource queueReceiver 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(serviceBusReceiverQueue)) {
  name: guid(receiverQueueId, site.id, serviceBusDataReceiverRoleId)
  scope: namespace::receiverQueue
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', serviceBusDataReceiverRoleId)
    principalId: site.identity.principalId
    principalType: 'ServicePrincipal'
    description: '${name} receives the slots of the live demo from the queue ${serviceBusReceiverQueue} (ADR 0024).'
  }
}

resource cosmosAccount 'Microsoft.DocumentDB/databaseAccounts@2025-04-15' existing = if (!empty(cosmosAccountName)) {
  name: cosmosAccountName
}

// A data-plane role of Cosmos DB, not an Azure role: it belongs to the account and is scoped to the database
// [ms-cosmos-rbac]
// [ms-cosmos-rbac]: https://learn.microsoft.com/azure/cosmos-db/how-to-connect-role-based-access-control
resource cosmosData 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2025-04-15' = if (!empty(
  cosmosAccountName
) && empty(cosmosContainerNames)) {
  parent: cosmosAccount
  name: guid(cosmosAccount.id, site.id, cosmosDataRoleId)
  properties: {
    roleDefinitionId: '${cosmosAccount.id}/sqlRoleDefinitions/${cosmosDataRoleId}'
    principalId: site.identity.principalId
    scope: '${cosmosAccount.id}/dbs/${cosmosDatabaseName}'
  }
}

// The same role scoped to each named container instead of the database (ADR 0025)
resource cosmosContainerData 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2025-04-15' = [
  for containerName in (empty(cosmosAccountName) ? [] : cosmosContainerNames): {
    parent: cosmosAccount
    name: guid(cosmosAccount.id, site.id, cosmosDataRoleId, containerName)
    properties: {
      roleDefinitionId: '${cosmosAccount.id}/sqlRoleDefinitions/${cosmosDataRoleId}'
      principalId: site.identity.principalId
      scope: '${cosmosAccount.id}/dbs/${cosmosDatabaseName}/colls/${containerName}'
    }
  }
]

// Data Contributor on one more container, for an app that otherwise only reads: the API writes the state of the live
// demo and nothing else (ADR 0024)
resource cosmosWriter 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2025-04-15' = if (!empty(
  cosmosAccountName
) && !empty(cosmosWriterContainerName)) {
  parent: cosmosAccount
  name: guid(cosmosAccount.id, site.id, cosmosDataContributorRoleId, cosmosWriterContainerName)
  properties: {
    roleDefinitionId: '${cosmosAccount.id}/sqlRoleDefinitions/${cosmosDataContributorRoleId}'
    principalId: site.identity.principalId
    scope: '${cosmosAccount.id}/dbs/${cosmosDatabaseName}/colls/${cosmosWriterContainerName}'
  }
}

@description('Name of the function app.')
output name string = site.name

@description('Host name of the function app.')
output hostName string = site.properties.defaultHostName
