// The API v1 of the ingestion gateway (ADR 0010): one operation, POST /v1/ticks, which calls the ingress. Its policy,
// ticks-policy.xml, checks the token of the producer and its app role Prices.Publish (ADR 0005) and the body, one tick
// or an envelope of ticks, against its global schema, and signs in to the ingress with the identity of API Management.
// Every other header, traceparent too, goes to the ingress unchanged, so the ingress joins the trace of the tick (ADR
// 0007).
targetScope = 'resourceGroup'

@description('Name of the API Management instance (api-management.bicep).')
param serviceName string

@description('Name of the global schema of a tick in that instance.')
param schemaName string

@description('Name of the global schema of an envelope of ticks in that instance.')
param envelopeSchemaName string

@description('The largest body in bytes that the gateway lets through; the ingestion refuses more than 102,400.')
@minValue(1024)
@maxValue(102400)
param maxRequestBytes int

@description('Client ID of SignalLog Ingestion API: the audience of the tokens of the producers.')
param apiClientId string

@description('Client ID of SignalLog Ingress: API Management asks for a token of its identity for it.')
param ingressClientId string

@description('Host name of the ingress function app, the backend.')
param ingressHostName string

// Each placeholder of the policy and its value
var policyValues = {
  __TENANT_ID__: tenant().tenantId
  __API_CLIENT_ID__: apiClientId
  __INGRESS_CLIENT_ID__: ingressClientId
  __SCHEMA_ID__: schemaName
  __ENVELOPE_SCHEMA_ID__: envelopeSchemaName
  __MAX_REQUEST_BYTES__: string(maxRequestBytes)
}

var policy = reduce(
  items(policyValues),
  loadTextContent('ticks-policy.xml'),
  (text, item) => replace(text, item.key, item.value)
)

resource service 'Microsoft.ApiManagement/service@2024-05-01' existing = {
  name: serviceName
}

// No subscription key: a key is a shared secret, which ADR 0005 rejects; the token and its app role decide (ADR 0010)
resource api 'Microsoft.ApiManagement/service/apis@2024-05-01' = {
  parent: service
  name: 'ticks-v1'
  properties: {
    displayName: 'SignalLog ticks v1'
    path: 'v1'
    protocols: [
      'https'
    ]
    serviceUrl: 'https://${ingressHostName}/v1'
    subscriptionRequired: false
  }
}

resource postTicks 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = {
  parent: api
  name: 'post-ticks'
  properties: {
    displayName: 'Publish price ticks'
    method: 'POST'
    urlTemplate: '/ticks'
    // One tick or an envelope of ticks; validate-content refuses every other media type
    request: {
      representations: [
        {
          contentType: 'application/cloudevents+json'
        }
        {
          contentType: 'application/cloudevents-batch+json'
        }
      ]
    }
    responses: [
      {
        statusCode: 202
        description: 'The ingress accepted the tick, or the envelope with the numbers of good and bad ticks.'
      }
    ]
  }
}

resource postTicksPolicy 'Microsoft.ApiManagement/service/apis/operations/policies@2024-05-01' = {
  parent: postTicks
  name: 'policy'
  properties: {
    format: 'rawxml'
    value: policy
  }
}

@description('URL of the operation, where the producers post a tick.')
output ticksUrl string = '${service.properties.gatewayUrl}/${api.properties.path}${postTicks.properties.urlTemplate}'
