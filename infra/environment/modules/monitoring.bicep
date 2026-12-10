// Log Analytics and the workspace-based Application Insights component of an environment (ADR 0007).
targetScope = 'resourceGroup'

@description('Name of the Log Analytics workspace.')
param workspaceName string

@description('Name of the Application Insights component.')
param insightsName string

@description('Region of the resources.')
param location string

@description('Tags of the resources.')
param tags object

@description('Daily cap of the workspace in GB, as a string because Bicep has no decimal.')
param dailyCapGb string

@description('Days that the workspace keeps data.')
param retentionDays int

resource workspace 'Microsoft.OperationalInsights/workspaces@2025-02-01' = {
  name: workspaceName
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: retentionDays
    // The guardrail of ADR 0007: ingestion stops for the rest of the day at the cap. Application Insights keeps its
    // telemetry in this workspace, and its own cap cannot be set from a template, so this cap covers both
    workspaceCapping: {
      dailyQuotaGb: json(dailyCapGb)
    }
  }
}

resource insights 'Microsoft.Insights/components@2020-02-02' = {
  name: insightsName
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: workspace.id
  }
}

@description('Resource ID of the Application Insights component.')
output insightsId string = insights.id

@description('Resource ID of the Log Analytics workspace.')
output workspaceId string = workspace.id

@description('Name of the Application Insights component.')
output insightsName string = insights.name
