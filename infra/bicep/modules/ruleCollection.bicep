@description('Name of the existing Security Admin Configuration')
param securityAdminConfigName string

@description('Name of the existing Network Manager')
param networkManagerName string

@description('Name for this rule collection')
param collectionName string

@description('Description for this rule collection')
param collectionDescription string

@description('Network group IDs this collection applies to')
param networkGroupIds string[]

import { adminRuleType } from '../types.bicep'

@description('Admin rules to create in this collection')
param rules adminRuleType[]

resource networkManager 'Microsoft.Network/networkManagers@2024-05-01' existing = {
  name: networkManagerName
}

resource securityAdminConfig 'Microsoft.Network/networkManagers/securityAdminConfigurations@2024-05-01' existing = {
  parent: networkManager
  name: securityAdminConfigName
}

resource ruleCollection 'Microsoft.Network/networkManagers/securityAdminConfigurations/ruleCollections@2024-05-01' = {
  parent: securityAdminConfig
  name: collectionName
  properties: {
    description: collectionDescription
    appliesToGroups: [
      for groupId in networkGroupIds: {
        networkGroupId: groupId
      }
    ]
  }
}

resource adminRules 'Microsoft.Network/networkManagers/securityAdminConfigurations/ruleCollections/rules@2024-05-01' = [
  for rule in rules: {
    parent: ruleCollection
    name: rule.name
    kind: 'Custom'
    properties: {
      description: rule.?description ?? ''
      priority: rule.priority
      access: rule.access
      direction: rule.direction
      protocol: rule.protocol
      sources: rule.?sources ?? []
      destinations: rule.?destinations ?? []
      sourcePortRanges: rule.?sourcePortRanges ?? []
      destinationPortRanges: rule.?destinationPortRanges ?? []
    }
  }
]
