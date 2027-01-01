// Trailboss storage layout (specification sections 3 and 6). The containers and who may do what on
// each are in rights.json. Every role is assigned on a container, never on the account or higher.
//
// The account must be in a resource group where the controller has no Azure Migrate role, and no
// other role that can manage the account or assign roles: docs/trailboss/security.md.
//
// The retention policies are created unlocked. An unlocked policy gives no delete protection.
// Locking cannot be undone, so a person does it after the length is agreed.

@minLength(3)
@maxLength(24)
param storageAccountName string
param location string = resourceGroup().location
param skuName string = 'Standard_ZRS'

@description('Days a file in approvals, journal and evidence is retained.')
@minValue(1)
@maxValue(146000)
param retentionDays int

@description('Subnet for the private endpoint. Empty: no private endpoint is made here.')
param privateEndpointSubnetId string = ''

@description('Object ID of the monitor\'s managed identity.')
param monitorPrincipalId string = ''
@description('Object ID of the controller\'s managed identity. Empty until Trailboss Run is taken into use.')
param controllerPrincipalId string = ''
@description('Object ID of the Approvers group.')
param approversGroupId string = ''
@description('Object ID of the group of delivery approvers.')
param deliveryApproversGroupId string = ''
@description('Object ID of the group that uploads plan files.')
param planUploadersGroupId string = ''
@description('Object ID of the Operators group.')
param operatorsGroupId string = ''

var rights = loadJsonContent('rights.json')
var principals = {
  monitor: { id: monitorPrincipalId, type: 'ServicePrincipal' }
  controller: { id: controllerPrincipalId, type: 'ServicePrincipal' }
  approvers: { id: approversGroupId, type: 'Group' }
  deliveryApprovers: { id: deliveryApproversGroupId, type: 'Group' }
  planUploaders: { id: planUploadersGroupId, type: 'Group' }
  operators: { id: operatorsGroupId, type: 'Group' }
}
var containers = items(rights.containers)
var customRoles = filter(items(rights.roles), role => empty(role.value.builtInId))

resource account 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  kind: 'StorageV2'
  sku: {
    name: skuName
  }
  properties: {
    allowSharedKeyAccess: false
    allowBlobPublicAccess: false
    allowCrossTenantReplication: false
    defaultToOAuthAuthentication: true
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    publicNetworkAccess: 'Disabled'
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: account
  name: 'default'
}

resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = [
  for c in containers: {
    parent: blobService
    name: c.key
    properties: {
      publicAccess: 'None'
    }
  }
]

resource retention 'Microsoft.Storage/storageAccounts/blobServices/containers/immutabilityPolicies@2023-05-01' = [
  for (c, i) in containers: if (c.value.retention) {
    parent: container[i]
    name: 'default'
    properties: {
      immutabilityPeriodSinceCreationInDays: retentionDays
      allowProtectedAppendWrites: c.value.appends
    }
  }
]

resource roleDefinition 'Microsoft.Authorization/roleDefinitions@2022-04-01' = [
  for role in customRoles: {
    name: guid(resourceGroup().id, storageAccountName, role.key)
    properties: {
      roleName: '${role.value.name} (${storageAccountName})'
      description: 'Trailboss storage: ${role.key}'
      type: 'CustomRole'
      permissions: [
        {
          actions: []
          notActions: []
          dataActions: role.value.dataActions
          notDataActions: []
        }
      ]
      assignableScopes: [
        resourceGroup().id
      ]
    }
  }
]

// The ID of each role: built in, or the custom one made above.
var roleIds = {
  read: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', rights.roles.read.builtInId)
  write: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', rights.roles.write.builtInId)
  add: resourceId('Microsoft.Authorization/roleDefinitions', guid(resourceGroup().id, storageAccountName, 'add'))
  readAdd: resourceId('Microsoft.Authorization/roleDefinitions', guid(resourceGroup().id, storageAccountName, 'readAdd'))
}

resource scopes 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' existing = [
  for a in rights.assignments: {
    name: '${storageAccountName}/default/${a.container}'
  }
]

resource assignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for (a, i) in rights.assignments: if (!empty(principals[a.identity].id)) {
    name: guid(resourceGroup().id, storageAccountName, a.container, a.role, principals[a.identity].id)
    scope: scopes[i]
    properties: {
      roleDefinitionId: roleIds[a.role]
      principalId: principals[a.identity].id
      principalType: principals[a.identity].type
    }
    dependsOn: [
      container
      roleDefinition
    ]
  }
]

resource privateEndpoint 'Microsoft.Network/privateEndpoints@2024-01-01' = if (!empty(privateEndpointSubnetId)) {
  name: 'pe-${storageAccountName}-blob'
  location: location
  properties: {
    subnet: {
      id: privateEndpointSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'blob'
        properties: {
          privateLinkServiceId: account.id
          groupIds: [
            'blob'
          ]
        }
      }
    ]
  }
}
