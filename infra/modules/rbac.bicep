// ============================================================================
// rbac.bicep — DES-GRMCP-001 §3.9
// Azure RBAC Role Assignments for Managed Identity
// (Separated from managed-identity.bicep to avoid circular dependencies)
// ============================================================================

@description('Managed Identity Principal ID')
param managedIdentityPrincipalId string

@description('Managed Identity Resource ID')
param managedIdentityId string

@description('Key Vault resource ID')
param keyVaultId string

@description('Storage Account resource ID')
param storageAccountId string

@description('Azure OpenAI resource ID')
param openAiId string

@description('AI Search resource ID')
param aiSearchId string

// Existing resource references
resource keyVaultResource 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: last(split(keyVaultId, '/'))
}

resource storageResource 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: last(split(storageAccountId, '/'))
}

resource openAiResource 'Microsoft.CognitiveServices/accounts@2024-04-01-preview' existing = {
  name: last(split(openAiId, '/'))
}

resource aiSearchResource 'Microsoft.Search/searchServices@2024-03-01-preview' existing = {
  name: last(split(aiSearchId, '/'))
}

// Key Vault Secrets User
resource kvSecretsUserRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(keyVaultId, managedIdentityId, '4633458b-17de-408a-b874-0445c86b69e6')
  scope: keyVaultResource
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4633458b-17de-408a-b874-0445c86b69e6')
    principalId: managedIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// Storage Blob Data Contributor
resource storageBlobRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storageAccountId, managedIdentityId, 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')
  scope: storageResource
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')
    principalId: managedIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// Cognitive Services OpenAI User
resource openAiUserRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(openAiId, managedIdentityId, '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd')
  scope: openAiResource
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd')
    principalId: managedIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// Search Index Data Contributor
resource searchIndexDataRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(aiSearchId, managedIdentityId, '8ebe5a00-799e-43f5-93ac-243d3dce84a7')
  scope: aiSearchResource
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '8ebe5a00-799e-43f5-93ac-243d3dce84a7')
    principalId: managedIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// Search Service Contributor
resource searchServiceContributorRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(aiSearchId, managedIdentityId, '7ca78c08-252a-4471-8644-bb5ff32d4ba0')
  scope: aiSearchResource
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7ca78c08-252a-4471-8644-bb5ff32d4ba0')
    principalId: managedIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}
