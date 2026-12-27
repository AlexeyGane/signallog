// The ingestion gateway of an environment (ADR 0010): API Management on the Consumption tier, with no fixed monthly
// charge (ADR 0000), its system-assigned identity, which signs in to the ingress, and the schema of the ticks. The
// API comes from ticks-api.bicep, after the ingress: the ingress accepts only this identity, and the API calls the
// ingress, so one module for both would depend on itself.
targetScope = 'resourceGroup'

@description('Name of the instance: unique in Azure, because it is part of the host name of the gateway.')
param name string

@description('Region of the instance.')
param location string

@description('Tags of the instance.')
param tags object

@description('Address for the notifications of API Management; required by the service, not stored as a secret.')
param publisherEmail string

@description('Name of the global schema of a tick, which validate-content uses.')
param schemaName string

@description('Name of the global schema of an envelope of ticks, which validate-content uses.')
param envelopeSchemaName string

@description('The most ticks of one envelope, the same number that the adapters get.')
@minValue(1)
param envelopeMaxTicks int

resource service 'Microsoft.ApiManagement/service@2024-05-01' = {
  name: name
  location: location
  tags: tags
  sku: {
    name: 'Consumption'
    capacity: 0
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    publisherEmail: publisherEmail
    publisherName: 'SignalLog'
  }
}

// The schema of the active version of the contract, the same file the ingress embeds (ADR 0010 revision 1, ADR 0012)
resource schema 'Microsoft.ApiManagement/service/schemas@2024-05-01' = {
  parent: service
  name: schemaName
  properties: {
    schemaType: 'json'
    description: 'signallog.price.tick.v1, contracts/schemas/price-tick/v1.json (ADR 0012).'
    document: loadJsonContent('../../../contracts/schemas/price-tick/v1.json')
  }
}

// The shape of an envelope only, a list of 1 to envelopeMaxTicks events: with the schema of a tick for each event, one
// bad tick would refuse its neighbours (ADR 0026). The ingress checks the ticks one by one (ADR 0010 revision 3)
resource envelopeSchema 'Microsoft.ApiManagement/service/schemas@2024-05-01' = {
  parent: service
  name: envelopeSchemaName
  properties: {
    schemaType: 'json'
    description: 'An envelope of ticks, contracts/schemas/price-tick-envelope/v1.json (ADR 0012).'
    document: union(loadJsonContent('../../../contracts/schemas/price-tick-envelope/v1.json'), {
      maxItems: envelopeMaxTicks
    })
  }
}

@description('Name of the instance.')
output name string = service.name

@description('Base URL of the gateway, for example https://<name>.azure-api.net, without a trailing slash.')
output gatewayUrl string = service.properties.gatewayUrl

@description('Object ID of the identity of API Management, the one caller that the ingress accepts.')
output principalId string = service.identity.principalId
