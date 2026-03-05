@description('Azure region for the Network Manager')
param location string

@description('Name of the Network Manager instance')
param networkManagerName string

@description('Management group IDs within the Network Manager scope (e.g., landing zone root MG)')
param scopeManagementGroupIds string[]

@description('Subscription IDs within the Network Manager scope (alternative to MG scope)')
param scopeSubscriptionIds string[] = []

@description('Resource tags applied to all resources')
param tags object = {}

@description('Network groups to create (name + description)')
param networkGroups networkGroupConfig[]

type networkGroupConfig = {
  @description('Network group name')
  name: string

  @description('Network group description')
  description: string
}

resource networkManager 'Microsoft.Network/networkManagers@2024-05-01' = {
  name: networkManagerName
  location: location
  tags: tags
  properties: {
    description: 'avnmac – AVNM Security Admin Rules as Code (landing zone scope)'
    networkManagerScopeAccesses: [
      'SecurityAdmin'
    ]
    networkManagerScopes: {
      managementGroups: [
        for mgId in scopeManagementGroupIds: '/providers/Microsoft.Management/managementGroups/${mgId}'
      ]
      subscriptions: [
        for subId in scopeSubscriptionIds: '/subscriptions/${subId}'
      ]
    }
  }
}

resource networkGroupResources 'Microsoft.Network/networkManagers/networkGroups@2024-05-01' = [
  for ng in networkGroups: {
    parent: networkManager
    name: ng.name
    properties: {
      description: ng.description
      memberType: 'VirtualNetwork'
    }
  }
]

@description('Resource ID of the Network Manager')
output networkManagerId string = networkManager.id

@description('Network group resource IDs (ordered same as input)')
output networkGroupIds string[] = [
  for (ng, i) in networkGroups: networkGroupResources[i].id
]

@description('Network group names (ordered same as input, for name→ID correlation)')
output networkGroupNames string[] = [for ng in networkGroups: ng.name]
