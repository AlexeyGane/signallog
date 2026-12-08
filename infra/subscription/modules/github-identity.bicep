// The identity that GitHub Actions signs in with for one environment (ADR 0004, ADR 0005): a user-assigned managed
// identity with one federated credential for the GitHub Environment of the same name. No secret exists: Microsoft
// Entra ID exchanges the OIDC token of a job for a token of this identity only when the subject of the job matches.
targetScope = 'resourceGroup'

@description('The environment, which is also the name of the GitHub Environment that may sign in.')
param environment string

@description('Region of the identity.')
param location string

@description('Tags of the identity.')
param tags object

@description('The repository on GitHub, with the owner and repository IDs of its immutable OIDC subject.')
param github {
  owner: string
  ownerId: int
  repository: string
  repositoryId: int
}

// GitHub gives repositories created after 2026-07-15 an immutable subject: the names keep the IDs that GitHub never
// reuses, so a deleted and recreated repository of the same name cannot sign in (ADR 0016 revision 2).
var repository = '${github.owner}@${github.ownerId}/${github.repository}@${github.repositoryId}'
var subject = 'repo:${repository}:environment:${environment}'

resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  name: 'id-signallog-github-${environment}'
  location: location
  tags: tags
}

resource credential 'Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials@2024-11-30' = {
  parent: identity
  name: 'github-environment-${environment}'
  properties: {
    issuer: 'https://token.actions.githubusercontent.com'
    subject: subject
    audiences: [
      'api://AzureADTokenExchange'
    ]
  }
}

@description('Client ID of the identity: the value of AZURE_CLIENT_ID in the GitHub Environment.')
output clientId string = identity.properties.clientId

@description('Object ID of the identity, which role assignments name.')
output principalId string = identity.properties.principalId

@description('The subject that the federated credential accepts.')
output subject string = credential.properties.subject
