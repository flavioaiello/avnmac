// Custom RBAC role for AVNM Security Admin operations.
// Scoped to the resource group containing the Network Manager.
// Grants least-privilege access: read/write network manager resources,
// but no broader Contributor permissions.

targetScope = 'resourceGroup'

@description('Entra ID group or principal ID to assign the role to')
param principalId string

@description('Principal type (Group, User, ServicePrincipal)')
param principalType string = 'Group'

var roleDefName = guid(resourceGroup().id, 'avnm-security-admin-operator')
var assignmentName = guid(resourceGroup().id, principalId, roleDefName)

resource customRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: roleDefName
  properties: {
    roleName: 'AVNM Security Admin Operator'
    description: 'Can manage AVNM Security Admin configurations, rule collections, and rules. Cannot modify other resources.'
    type: 'CustomRole'
    assignableScopes: [
      resourceGroup().id
    ]
    permissions: [
      {
        actions: [
          'Microsoft.Network/networkManagers/read'
          'Microsoft.Network/networkManagers/write'
          'Microsoft.Network/networkManagers/networkGroups/read'
          'Microsoft.Network/networkManagers/networkGroups/write'
          'Microsoft.Network/networkManagers/securityAdminConfigurations/*'
          'Microsoft.Network/networkManagers/commit/action'
          'Microsoft.Network/networkManagers/listDeploymentStatus/action'
          'Microsoft.Resources/deployments/*'
          'Microsoft.Resources/subscriptions/resourceGroups/read'
        ]
        notActions: []
        dataActions: []
        notDataActions: []
      }
    ]
  }
}

resource roleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: assignmentName
  properties: {
    roleDefinitionId: customRole.id
    principalId: principalId
    principalType: principalType
  }
}

@description('Custom role definition ID')
output roleDefinitionId string = customRole.id

@description('Role assignment ID')
output roleAssignmentId string = roleAssignment.id
