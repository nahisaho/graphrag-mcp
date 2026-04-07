// ============================================================================
// acr-rbac.bicep
// AcrPull role assignment for the GraphRAG managed identity
// ============================================================================

@description('Managed Identity Principal ID')
param managedIdentityPrincipalId string

@description('Managed Identity Resource ID')
param managedIdentityId string

@description('Azure Container Registry resource ID')
param acrResourceId string

@description('Azure Container Registry name')
param acrRegistryName string

resource acrResource 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: acrRegistryName
}

resource acrPullRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acrResourceId, managedIdentityId, '7f951dda-4ed3-4680-a7ca-43fe172d538d')
  scope: acrResource
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d')
    principalId: managedIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}