// The Service Bus namespace of an environment with the topic price-ticks and its subscription (ADR 0009). Standard
// is the lowest tier with topics (ADR 0000). Only Microsoft Entra ID may sign in: SAS keys are off (ADR 0005).
targetScope = 'resourceGroup'

@description('Name of the namespace: unique in Azure, because it is part of the host name.')
param name string

@description('Region of the namespace.')
param location string

@description('Tags of the namespace.')
param tags object

// Consumers of price-ticks (ADR 0009): persist feeds the ingestion. A subscription without a consumer only collects
// messages, so one is added together with the code that reads it
var subscriptions = [
  'persist'
]

resource namespace 'Microsoft.ServiceBus/namespaces@2024-01-01' = {
  name: name
  location: location
  tags: tags
  sku: {
    name: 'Standard'
    tier: 'Standard'
  }
  properties: {
    disableLocalAuth: true
    minimumTlsVersion: '1.2'
  }
}

resource priceTicks 'Microsoft.ServiceBus/namespaces/topics@2024-01-01' = {
  parent: namespace
  name: 'price-ticks'
  properties: {
    // The ingress sets MessageId to the event id of one tick, or to the hash of an envelope, so a retried send within
    // 10 minutes is dropped (ADR 0009, Envelopes)
    requiresDuplicateDetection: true
    duplicateDetectionHistoryTimeWindow: 'PT10M'
    // A tick that no consumer took within a week is of no use any more
    defaultMessageTimeToLive: 'P7D'
  }
}

resource priceTickSubscriptions 'Microsoft.ServiceBus/namespaces/topics/subscriptions@2024-01-01' = [
  for subscription in subscriptions: {
    parent: priceTicks
    name: subscription
    properties: {
      lockDuration: 'PT1M'
      // After 10 failed deliveries the message goes to the dead-letter queue, which raises an alert (ADR 0009)
      maxDeliveryCount: 10
      deadLetteringOnMessageExpiration: false
    }
  }
]

// The scheduled messages that run the replay adapter while the live demo runs, one per slot, Demo__SlotLength (ADR
// 0024). The message ID names the slot, so duplicate detection keeps one message per slot whoever schedules it
resource replayDemo 'Microsoft.ServiceBus/namespaces/queues@2024-01-01' = {
  parent: namespace
  name: 'replay-demo'
  properties: {
    requiresDuplicateDetection: true
    duplicateDetectionHistoryTimeWindow: 'PT10M'
    // A slot that waited 10 minutes is of no use any more; it expires without going to the dead-letter queue
    defaultMessageTimeToLive: 'PT10M'
    deadLetteringOnMessageExpiration: false
    lockDuration: 'PT1M'
    maxDeliveryCount: 10
  }
}

@description('Host name of the namespace.')
output hostName string = '${namespace.name}.servicebus.windows.net'

@description('Name of the namespace.')
output name string = namespace.name

@description('Resource ID of the namespace.')
output namespaceId string = namespace.id

@description('Name of the topic of the ticks.')
output topicName string = priceTicks.name

@description('Name of the queue of the live demo (ADR 0024).')
output replayDemoQueueName string = replayDemo.name
