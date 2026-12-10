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

// A container: its partition key, its time to live in seconds (none when absent) and the paths that it indexes
type containerSpec = {
  name: string
  partitionKeyPath: string
  defaultTtl: int?
  includedPaths: { path: string }[]
}

// The containers of ADR 0008 that the ingestion writes today; eng/local/cosmos-config.json creates the same ones in
// the emulator. Each indexes only the paths that the queries filter on.
var containers containerSpec[] = [
  {
    name: 'price-ticks'
    partitionKeyPath: '/pk'
    // 90 days in seconds: the history of raw ticks (ADR 0008)
    defaultTtl: 7776000
    includedPaths: [
      { path: '/instrumentId/?' }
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
]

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

@description('Endpoint of the account.')
output endpoint string = account.properties.documentEndpoint

@description('Name of the account.')
output name string = account.name

@description('Name of the database.')
output databaseName string = database.name
