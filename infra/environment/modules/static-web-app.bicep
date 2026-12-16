// The Static Web App that hosts the web UI of an environment on the Free plan (ADR 0015, ADR 0022). It is not linked
// to a repository: web.yml deploys the built site with the deployment token of the app, which it reads when it runs
// (ADR 0023), so this module neither reads nor outputs the token. Pull requests get no preview environments: anyone
// could open them, and only main may deploy to the app (ADR 0016 revision 6).
targetScope = 'resourceGroup'

@description('Name of the Static Web App.')
param name string

@description('Region of the app: it holds only the managed functions and the preview environments (ADR 0016).')
param location string

@description('Tags of the app.')
param tags object

resource site 'Microsoft.Web/staticSites@2024-11-01' = {
  name: name
  location: location
  tags: tags
  sku: {
    name: 'Free'
    tier: 'Free'
  }
  properties: {
    stagingEnvironmentPolicy: 'Disabled'
  }
}

@description('Name of the Static Web App.')
output name string = site.name

@description('Default host name of the Static Web App, under azurestaticapps.net.')
output hostName string = site.properties.defaultHostname
