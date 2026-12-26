// The people who read the data of an environment with their own Microsoft Entra accounts, for example in Data
// Explorer and Service Bus Explorer of the portal: key and SAS authentication are off (ADR 0005 revision 3). The
// Cosmos DB role only reads; Service Bus has no role for peek alone, so the people can also receive and purge.
targetScope = 'resourceGroup'

@description('Object IDs of the people who read the data; empty for none.')
param principalIds string[]

@description('Name of the Cosmos DB account.')
param cosmosAccountName string

@description('Name of the Service Bus namespace.')
param serviceBusNamespaceName string

// Cosmos DB Built-in Data Reader: read metadata and items, query, read the change feed [ms-cosmos-data-plane-roles]
// [ms-cosmos-data-plane-roles]: https://learn.microsoft.com/azure/cosmos-db/reference-data-plane-security
var cosmosDataReaderRoleId = '00000000-0000-0000-0000-000000000001'

// Azure Service Bus Data Receiver: receive operations, peek and purge included [ms-service-bus-explorer]
// [ms-service-bus-explorer]: https://learn.microsoft.com/azure/service-bus-messaging/explorer
var serviceBusDataReceiverRoleId = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'

resource cosmosAccount 'Microsoft.DocumentDB/databaseAccounts@2025-04-15' existing = {
  name: cosmosAccountName
}

resource namespace 'Microsoft.ServiceBus/namespaces@2024-01-01' existing = {
  name: serviceBusNamespaceName
}

// A data-plane role of Cosmos DB, not an Azure role: it belongs to the account and is scoped to all of it
resource cosmosReaders 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2025-04-15' = [
  for principalId in principalIds: {
    parent: cosmosAccount
    name: guid(cosmosAccount.id, principalId, cosmosDataReaderRoleId)
    properties: {
      roleDefinitionId: '${cosmosAccount.id}/sqlRoleDefinitions/${cosmosDataReaderRoleId}'
      principalId: principalId
      scope: cosmosAccount.id
    }
  }
]

resource serviceBusReaders 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for principalId in principalIds: {
    name: guid(namespace.id, principalId, serviceBusDataReceiverRoleId)
    scope: namespace
    properties: {
      roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', serviceBusDataReceiverRoleId)
      principalId: principalId
      principalType: 'User'
      description: 'A person peeks at the messages of the namespace in Service Bus Explorer (ADR 0005).'
    }
  }
]
