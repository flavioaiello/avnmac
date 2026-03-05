// Diagnostic settings for Network Manager.
// Sends activity/operational logs to a Log Analytics workspace.

@description('Name of the existing Network Manager')
param networkManagerName string

@description('Log Analytics workspace resource ID')
param logAnalyticsWorkspaceId string

resource networkManager 'Microsoft.Network/networkManagers@2024-05-01' existing = {
  name: networkManagerName
}

resource diagnosticSettings 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: '${networkManagerName}-diag'
  scope: networkManager
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: [
      {
        categoryGroup: 'allLogs'
        enabled: true
        retentionPolicy: {
          enabled: false
          days: 0
        }
      }
    ]
    metrics: [
      {
        category: 'AllMetrics'
        enabled: true
        retentionPolicy: {
          enabled: false
          days: 0
        }
      }
    ]
  }
}

@description('Diagnostic settings resource ID')
output diagnosticSettingsId string = diagnosticSettings.id
