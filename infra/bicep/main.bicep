targetScope = 'resourceGroup'

@description('Azure region for all resources')
param location string

@description('Name for the AVNM Network Manager instance')
param networkManagerName string

@description('Management group IDs in the Network Manager scope (e.g., landing zone root MG)')
param scopeManagementGroupIds string[] = []

@description('Subscription IDs in the Network Manager scope (alternative to MG scope)')
param scopeSubscriptionIds string[] = []

@description('Resource tags applied to all resources')
param tags object = {}

@description('Network groups to create')
param networkGroups {
  @description('Network group name')
  name: string

  @description('Network group description')
  description: string
}[]

@description('Name for the Security Admin Configuration')
param securityAdminConfigName string

// Import the rule collection type
import { ruleCollectionType } from './types.bicep'

@description('Rule collections with their rules (data-driven)')
param ruleCollections ruleCollectionType[]

@description('Log Analytics workspace resource ID for diagnostic settings (empty = skip)')
param logAnalyticsWorkspaceId string = ''

// --- Network Manager + Network Groups ---
module nm './modules/networkManager.bicep' = {
  name: 'deploy-network-manager'
  params: {
    location: location
    networkManagerName: networkManagerName
    scopeManagementGroupIds: scopeManagementGroupIds
    scopeSubscriptionIds: scopeSubscriptionIds
    tags: tags
    networkGroups: networkGroups
  }
}

// --- Diagnostic settings (if Log Analytics provided) ---
module diag './modules/diagnostics.bicep' = if (!empty(logAnalyticsWorkspaceId)) {
  name: 'deploy-diagnostics'
  params: {
    networkManagerName: networkManagerName
    logAnalyticsWorkspaceId: logAnalyticsWorkspaceId
  }
  dependsOn: [nm]
}

// --- Security Admin Configuration + Rule Collections + Rules ---
// Build name→ID map from the NM module's parallel arrays
var networkGroupMap = reduce(
  map(range(0, length(nm.outputs.networkGroupNames)), i => {
    '${nm.outputs.networkGroupNames[i]}': nm.outputs.networkGroupIds[i]
  }),
  {},
  (cur, acc) => union(acc, cur)
)

module secConfig './modules/securityConfig.bicep' = {
  name: 'deploy-security-config'
  params: {
    networkManagerName: networkManagerName
    configName: securityAdminConfigName
    networkGroupMap: networkGroupMap
    ruleCollections: ruleCollections
  }
}

// --- Outputs ---

@description('Network Manager resource ID')
output networkManagerId string = nm.outputs.networkManagerId

@description('Network group resource IDs')
output networkGroupIds string[] = nm.outputs.networkGroupIds

@description('Security Admin Configuration resource ID (use for deployment/commit)')
output securityAdminConfigId string = secConfig.outputs.securityAdminConfigId
