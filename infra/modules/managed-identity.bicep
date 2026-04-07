// ============================================================================
// managed-identity.bicep — DES-GRMCP-001 §3.9
// User-Assigned Managed Identity
// RBAC assignments are in rbac.bicep (separated to avoid circular deps)
// ============================================================================

@description('Resource token for unique naming')
param resourceToken string

@description('Azure region')
param location string

@description('Resource tags')
param tags object

var abbrs = loadJsonContent('../abbreviations.json')

resource managedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: '${abbrs.azureManagedIdentity}-graphrag-${resourceToken}'
  location: location
  tags: tags
}

output managedIdentityId string = managedIdentity.id
output managedIdentityPrincipalId string = managedIdentity.properties.principalId
output managedIdentityClientId string = managedIdentity.properties.clientId
output managedIdentityName string = managedIdentity.name
