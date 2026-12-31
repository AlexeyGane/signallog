// The alerts on the Service Bus namespace of an environment (ADR 0009) and the people who get them. Every metric is one
// of the namespace itself, so the alerts also work when an app writes no telemetry.
targetScope = 'resourceGroup'

@description('Name of the action group.')
param actionGroupName string

@description('Creates the name of an alert rule from what it watches: <prefix>-<subject>-<suffix>.')
param ruleNamePrefix string

@description('The last part of the name of an alert rule, the environment.')
param ruleNameSuffix string

@description('Tags of the resources.')
param tags object

@description('Resource ID of the Service Bus namespace.')
param serviceBusNamespaceId string

@description('Name of the topic of the ticks.')
param topicName string

@description('Name of the queue of the live demo (ADR 0024).')
param replayDemoQueueName string

@description('Size of the topic in bytes that raises an alert, dead-lettered messages included.')
param topicSizeThresholdBytes int

@description('Number of messages that wait in the topic for the whole window and raise an alert.')
param waitingMessagesThreshold int

// Owner of the subscription [ms-azure-built-in-roles]
// https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/privileged#owner
var ownerRoleId = '8e3af657-a8ff-443c-a75c-2fe8c4bcb635'

// Azure sends the mail to the address in the Entra profile of each owner, so no address stands in the repository
// [ms-action-groups] https://learn.microsoft.com/azure/azure-monitor/alerts/action-groups
resource owners 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: actionGroupName
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'signallog'
    enabled: true
    armRoleReceivers: [
      {
        name: 'subscription-owners'
        roleId: ownerRoleId
        useCommonAlertSchema: true
      }
    ]
  }
}

type ruleSpec = {
  subject: string
  description: string

  @description('0 is critical, 4 verbose; 1 is an error, 2 a warning.')
  severity: int

  metricName: string
  timeAggregation: 'Maximum' | 'Minimum'
  threshold: int
  entityNames: string[]
}

// The metrics have the name of the topic or queue and not the one of a subscription, so a topic alert covers all of
// its subscriptions [ms-service-bus-metrics]
// https://learn.microsoft.com/azure/azure-monitor/reference/supported-metrics/microsoft-servicebus-namespaces-metrics
var rules ruleSpec[] = [
  {
    subject: 'dead-letter'
    description: 'A message is in a dead-letter queue. Get-TickMessage.ps1 shows the ticks and the reason (ADR 0009).'
    severity: 1
    metricName: 'DeadletteredMessages'
    timeAggregation: 'Maximum'
    threshold: 0
    entityNames: [
      topicName
      replayDemoQueueName
    ]
  }
  {
    subject: 'topic-size'
    description: 'The topic of the ticks grows: nobody takes its messages, or bad ticks flood it (ADR 0009).'
    severity: 1
    metricName: 'Size'
    timeAggregation: 'Maximum'
    threshold: topicSizeThresholdBytes
    entityNames: [
      topicName
    ]
  }
  {
    // The smallest number in the window: a burst that the ingestion works off within minutes raises nothing
    subject: 'waiting-messages'
    description: 'Ticks wait in the topic for minutes: the ingestion is stopped or too slow (ADR 0009, ADR 0026).'
    severity: 2
    metricName: 'ActiveMessages'
    timeAggregation: 'Minimum'
    threshold: waitingMessagesThreshold
    entityNames: [
      topicName
    ]
  }
]

resource metricAlerts 'Microsoft.Insights/metricAlerts@2018-03-01' = [
  for rule in rules: {
    name: '${ruleNamePrefix}-${rule.subject}-${ruleNameSuffix}'
    location: 'global'
    tags: tags
    properties: {
      description: rule.description
      severity: rule.severity
      enabled: true
      scopes: [
        serviceBusNamespaceId
      ]
      // Checked every minute over the last five. Azure bills a rule by the time series it watches, not by how often it
      // looks: 4 series, of which 10 a month are free (ADR 0009)
      evaluationFrequency: 'PT1M'
      windowSize: 'PT5M'
      // One mail when it starts and one when it is over, not one per check
      autoMitigate: true
      criteria: {
        'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
        allOf: [
          {
            name: rule.subject
            criterionType: 'StaticThresholdCriterion'
            metricNamespace: 'Microsoft.ServiceBus/namespaces'
            metricName: rule.metricName
            timeAggregation: rule.timeAggregation
            operator: 'GreaterThan'
            threshold: rule.threshold
            dimensions: [
              {
                name: 'EntityName'
                operator: 'Include'
                values: rule.entityNames
              }
            ]
          }
        ]
      }
      actions: [
        {
          actionGroupId: owners.id
        }
      ]
    }
  }
]
