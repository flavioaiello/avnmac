// Deploys an Azure Policy definition + assignment that dynamically adds
// matching VNets to an AVNM network group.
//
// Azure Policy with mode 'Microsoft.Network.Data' evaluates VNet resources
// and auto-populates the network group. This replaces static member lists
// and scales across 1000+ subscriptions in a landing zone.

targetScope = 'managementGroup'

@description('Network group resource ID to populate')
param networkGroupId string

@description('Display name for the policy')
param policyDisplayName string

@description('Azure Policy condition expression (JSON string). Example: match all VNets, or filter by tag/subscription/etc.')
param conditionExpression object

// Unique name derived from the network group
var policyDefName = 'avnm-dyngroup-${uniqueString(networkGroupId)}'
var assignmentName = 'assign-${policyDefName}'

resource policyDefinition 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: policyDefName
  properties: {
    displayName: policyDisplayName
    description: 'Auto-add matching VNets to AVNM network group: ${networkGroupId}'
    mode: 'Microsoft.Network.Data'
    policyType: 'Custom'
    metadata: {
      category: 'Network'
    }
    policyRule: {
      if: conditionExpression
      then: {
        effect: 'addToNetworkGroup'
        details: {
          networkGroupId: networkGroupId
        }
      }
    }
  }
}

resource policyAssignment 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: assignmentName
  properties: {
    displayName: '${policyDisplayName} – assignment'
    description: 'Assigns the AVNM dynamic membership policy at management group scope'
    policyDefinitionId: policyDefinition.id
    enforcementMode: 'Default'
  }
}

@description('Policy definition ID')
output policyDefinitionId string = policyDefinition.id

@description('Policy assignment ID')
output policyAssignmentId string = policyAssignment.id
