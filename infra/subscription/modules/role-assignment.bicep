// One role assignment on the resource group that this module is deployed to. It is a module because the name of a
// role assignment must be known when the deployment starts, and the object ID of a new identity is known only once
// the identity exists; a module parameter is known when the module starts.
targetScope = 'resourceGroup'

@description('Object ID of the managed identity that gets the role.')
param principalId string

@description('ID of the built-in role definition.')
param roleDefinitionId string

@description('Why the identity has the role.')
param roleDescription string

@description('Condition (version 2.0) that limits what the role allows; empty for none.')
param condition string = ''

resource role 'Microsoft.Authorization/roleDefinitions@2022-04-01' existing = {
  scope: subscription()
  name: roleDefinitionId
}

resource assignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, principalId, role.id)
  // The condition is left out when there is none, rather than sent as null
  properties: union(
    {
      roleDefinitionId: role.id
      principalId: principalId
      // A new identity may not have reached every replica of Microsoft Entra ID yet; the type spares the lookup
      principalType: 'ServicePrincipal'
      description: roleDescription
    },
    empty(condition) ? {} : { condition: condition, conditionVersion: '2.0' }
  )
}
