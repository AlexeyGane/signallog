// The Cosmos DB for NoSQL account of an environment on the free tier, with the database and containers of ADR 0008.
// Only Microsoft Entra ID may sign in: account keys are off (ADR 0005).
targetScope = 'resourceGroup'

@description('Name of the account: unique in Azure, because it is part of the host name.')
param name string

@description('Region of the account.')
param location string

@description('Tags of the account.')
param tags object

@description('Shared throughput of the database in RU/s.')
param throughput int

@description('Object IDs of the identities that load the reference data (ADR 0025); empty for none.')
param referenceDataWriterPrincipalIds string[] = []

// A container: its partition key, its time to live in seconds (none when absent) and the paths that it indexes
type containerSpec = {
  name: string
  partitionKeyPath: string
  defaultTtl: int?
  includedPaths: { path: string }[]
}

// The containers of ADR 0008 that the ingestion writes today, the reference containers of ADR 0025 and the state of the
// live demo (ADR 0024); eng/local/cosmos-config.json creates the same ones in the emulator. Each indexes only the paths
// that the queries filter on. A partition key other than /id is one of them: a query for one partition filters on it,
// and without the index Cosmos DB scans the whole container (ADR 0008, revision 3).
var containers containerSpec[] = [
  {
    name: 'price-ticks'
    partitionKeyPath: '/pk'
    // 90 days in seconds: the history of raw ticks (ADR 0008)
    defaultTtl: 7776000
    includedPaths: [
      { path: '/pk/?' }
      { path: '/priceType/?' }
      { path: '/eventTimeUtc/?' }
    ]
  }
  {
    name: 'latest-prices'
    partitionKeyPath: '/instrumentId'
    includedPaths: [
      { path: '/instrumentId/?' }
    ]
  }
  {
    // One document per calendar, read by its ID only (ADR 0025): nothing to index
    name: 'business-calendars'
    partitionKeyPath: '/id'
    includedPaths: []
  }
  {
    // The state of the live demo, one document read and written by its ID only (ADR 0024): nothing to index. Every
    // write starts its time to live again; after 2 days without a start or a heartbeat its counts and its lease are
    // of no use, and the next start begins from an empty state
    name: 'demo'
    partitionKeyPath: '/id'
    // 2 days in seconds
    defaultTtl: 172800
    includedPaths: []
  }
]

// The containers that hold reference data: loaded from contracts/reference by iac.yml, read-only for the apps
var referenceContainerNames = [
  'business-calendars'
]

// Cosmos DB Built-in Data Contributor: read, write and delete items [ms-cosmos-data-plane-roles]
// [ms-cosmos-data-plane-roles]: https://learn.microsoft.com/azure/cosmos-db/reference-data-plane-security
var cosmosDataContributorRoleId = '00000000-0000-0000-0000-000000000002'

resource account 'Microsoft.DocumentDB/databaseAccounts@2025-04-15' = {
  name: name
  location: location
  tags: tags
  kind: 'GlobalDocumentDB'
  properties: {
    databaseAccountOfferType: 'Standard'
    // One account per subscription may have the free tier, and only when it is created (ADR 0008)
    enableFreeTier: true
    // The account refuses any throughput above the free allowance, so it cannot cost more by mistake (ADR 0000)
    capacity: {
      totalThroughputLimit: 1000
    }
    disableLocalAuth: true
    disableKeyBasedMetadataWriteAccess: true
    minimalTlsVersion: 'Tls12'
    consistencyPolicy: {
      defaultConsistencyLevel: 'Session'
    }
    locations: [
      {
        locationName: location
        failoverPriority: 0
        isZoneRedundant: false
      }
    ]
  }
}

resource database 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases@2025-04-15' = {
  parent: account
  name: 'signallog'
  properties: {
    resource: {
      id: 'signallog'
    }
    options: {
      throughput: throughput
    }
  }
}

resource sqlContainers 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers@2025-04-15' = [
  for container in containers: {
    parent: database
    name: container.name
    properties: {
      // defaultTtl is left out when the container has none, so the latest price of an instrument never expires.
      // Cosmos DB refuses defaultTtl: null with HTTP 400 "One of the specified inputs is invalid" (2026-12-09).
      resource: union(
        {
          id: container.name
          partitionKey: {
            paths: [
              container.partitionKeyPath
            ]
            kind: 'Hash'
            version: 2
          }
          indexingPolicy: {
            indexingMode: 'consistent'
            automatic: true
            includedPaths: container.includedPaths
            excludedPaths: [
              {
                path: '/*'
              }
            ]
          }
        },
        container.?defaultTtl == null ? {} : { defaultTtl: container.?defaultTtl }
      )
    }
  }
]

// A data-plane role of Cosmos DB, scoped to one reference container [ms-cosmos-rbac]: the identity that loads the
// reference data may write those containers and no other (ADR 0025)
// [ms-cosmos-rbac]: https://learn.microsoft.com/azure/cosmos-db/how-to-connect-role-based-access-control
resource referenceDataWriters 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2025-04-15' = [
  for pair in flatten(map(referenceDataWriterPrincipalIds, principalId => map(
    referenceContainerNames,
    containerName => { principalId: principalId, containerName: containerName }
  ))): {
    parent: account
    name: guid(account.id, pair.principalId, pair.containerName, cosmosDataContributorRoleId)
    properties: {
      roleDefinitionId: '${account.id}/sqlRoleDefinitions/${cosmosDataContributorRoleId}'
      principalId: pair.principalId
      scope: '${account.id}/dbs/${database.name}/colls/${pair.containerName}'
    }
    dependsOn: [
      sqlContainers
    ]
  }
]

@description('Endpoint of the account.')
output endpoint string = account.properties.documentEndpoint

@description('Name of the account.')
output name string = account.name

@description('Name of the database.')
output databaseName string = database.name
