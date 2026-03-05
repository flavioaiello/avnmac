@description('Name of the existing Network Manager')
param networkManagerName string

@description('Name of the Security Admin Configuration')
param configName string

@description('Network group name-to-ID mapping (from networkManager module)')
param networkGroupMap object

import { ruleCollectionType } from '../types.bicep'

@description('Rule collections to create, each with its rules')
param ruleCollections ruleCollectionType[]

resource networkManager 'Microsoft.Network/networkManagers@2024-05-01' existing = {
  name: networkManagerName
}

resource securityAdminConfig 'Microsoft.Network/networkManagers/securityAdminConfigurations@2024-05-01' = {
  parent: networkManager
  name: configName
  properties: {
    description: 'Security Admin Configuration – baseline guardrails'
    applyOnNetworkIntentPolicyBasedServices: [
      'None'
    ]
  }
}

// Deploy each rule collection (with its rules) via a sub-module.
// Resolve network group names → IDs using the map from the NM module.
module ruleCollectionModules './ruleCollection.bicep' = [
  for collection in ruleCollections: {
    name: 'deploy-rc-${collection.name}'
    params: {
      networkManagerName: networkManagerName
      securityAdminConfigName: securityAdminConfig.name
      collectionName: collection.name
      collectionDescription: collection.?description ?? ''
      networkGroupIds: [for ngName in collection.networkGroupNames: networkGroupMap[ngName]]
      rules: collection.rules
    }
  }
]

@description('Resource ID of the Security Admin Configuration (needed for deployment/commit)')
output securityAdminConfigId string = securityAdminConfig.id
