// The Query API v1 of the public demo (ADR 0024): anonymous GET operations that read the prices for the web UI and
// call the function app of the API. Its policy, query-policy.xml, allows CORS only for the origins of the web UI,
// caps the calls in flight and signs in to the backend with the identity of API Management. No subscription key and
// no token: the reads are public by design, and the Consumption tier counts no key per caller.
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
param maxConcurrency int = 10

var origins = join(map(allowedOrigins, origin => '        <origin>${origin}</origin>'), '\n')

var policy = replace(
  replace(
    replace(loadTextContent('query-policy.xml'), '__ORIGINS__', origins),
    '__QUERY_CLIENT_ID__',
    queryClientId
  ),
  '__MAX_CONCURRENCY__',
  string(maxConcurrency)
)

resource service 'Microsoft.ApiManagement/service@2024-05-01' existing = {
  name: serviceName
}

// The path v1 belongs to the ticks of the ingestion gateway (ticks-api.bicep), so the queries live under query/v1
resource api 'Microsoft.ApiManagement/service/apis@2024-05-01' = {
  parent: service
  name: 'query-v1'
  properties: {
    displayName: 'SignalLog query v1'
    path: 'query/v1'
    protocols: [
      'https'
    ]
    serviceUrl: 'https://${apiHostName}/v1'
    subscriptionRequired: false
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

resource getLatestPrices 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = {
  parent: api
  name: 'get-latest-prices'
  properties: {
    displayName: 'Get the latest price of every instrument'
    method: 'GET'
    urlTemplate: '/prices/latest'
    responses: [
      {
        statusCode: 200
        description: 'The latest prices.'
      }
    ]
  }
}

resource getBars 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = {
  parent: api
  name: 'get-bars'
  properties: {
    displayName: 'Get the bars of an instrument'
    method: 'GET'
    urlTemplate: '/instruments/{instrumentId}/bars'
    templateParameters: [
      {
        name: 'instrumentId'
        type: 'string'
        required: true
        description: 'Identifier of the instrument, {MIC}.{product}.{period} (ADR 0014).'
      }
    ]
    request: {
      queryParameters: [
        {
          name: 'interval'
          type: 'string'
          required: false
          description: 'Length of a bar.'
        }
        {
          name: 'limit'
          type: 'integer'
          required: false
          description: 'Number of bars at most.'
        }
      ]
    }
    responses: [
      {
        statusCode: 200
        description: 'The bars.'
      }
    ]
  }
}

@description('Base URL of the API, which the web UI calls.')
output queryUrl string = '${service.properties.gatewayUrl}/${api.properties.path}'
