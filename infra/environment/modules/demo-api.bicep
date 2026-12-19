// The live demo API v1 of the public demo (ADR 0024): anonymous operations that start the live demo, keep it running
// with heartbeats and read its status, served by the function app of the API, which counts the quotas. Its policy,
// demo-policy.xml, allows CORS only for the origins of the web UI, caps the calls in flight and signs in to the
// backend with the identity of API Management. No subscription key and no token, as on the Query API.
targetScope = 'resourceGroup'

@description('Name of the API Management instance (api-management.bicep).')
param serviceName string

@description('Client ID of SignalLog Query: API Management asks for a token of its identity for it.')
param queryClientId string

@description('Host name of the function app of the API, the backend.')
param apiHostName string

@description('Origins that may call the API from a browser: the web UI and the local Vite server.')
param allowedOrigins string[]

@description('Calls in flight to the backend at most; more get HTTP 429 at once.')
@minValue(1)
param maxConcurrency int = 5

var origins = join(map(allowedOrigins, origin => '        <origin>${origin}</origin>'), '\n')

var policy = replace(
  replace(
    replace(loadTextContent('demo-policy.xml'), '__ORIGINS__', origins),
    '__QUERY_CLIENT_ID__',
    queryClientId
  ),
  '__MAX_CONCURRENCY__',
  string(maxConcurrency)
)

resource service 'Microsoft.ApiManagement/service@2024-05-01' existing = {
  name: serviceName
}

// The operations come from the OpenAPI document of the contract (OpenAPI 3.0.3), as for the Query API; the function
// app serves them under v1/demo
resource api 'Microsoft.ApiManagement/service/apis@2024-05-01' = {
  parent: service
  name: 'demo-v1'
  properties: {
    displayName: 'SignalLog demo v1'
    path: 'demo/v1'
    protocols: [
      'https'
    ]
    serviceUrl: 'https://${apiHostName}/v1/demo'
    subscriptionRequired: false
    format: 'openapi+json'
    value: loadTextContent('../../../contracts/openapi/demo-v1.json')
  }
}

resource apiPolicy 'Microsoft.ApiManagement/service/apis/policies@2024-05-01' = {
  parent: api
  name: 'policy'
  properties: {
    format: 'rawxml'
    value: policy
  }
}

@description('Base URL of the API, which the web UI calls.')
output demoUrl string = '${service.properties.gatewayUrl}/${api.properties.path}'
