targetScope = 'subscription'

// ============================================================================
// Parameters — DES-GRMCP-001 §4
// ============================================================================

@minLength(1)
@maxLength(64)
@description('Environment name (dev/staging/prod)')
param environmentName string

@description('Azure region for all resources')
param location string = 'japaneast'

@description('Existing Azure Container Registry name')
param acrName string

@description('Existing Azure Container Registry resource ID')
param acrResourceId string

@minValue(1000)
@maxValue(10000)
@description('Cosmos DB autoscale max throughput (RU/s)')
param cosmosDbMaxThroughput int = 4000

@description('GPT-4o deployment capacity in thousands of TPM')
param openAiGptCapacity int = 80

@description('text-embedding-3-large deployment capacity in thousands of TPM')
param openAiEmbeddingCapacity int = 120

@description('GraphRAG Docker image (ACR custom image)')
param graphragImage string = '${acrName}.azurecr.io/graphrag:latest'

@description('Cron schedule in UTC (default: JST 2:00 = UTC 17:00)')
param cronSchedule string = '0 17 * * *'

@description('Enable MCP Server container app')
param enableMcpServer bool = true

@description('GraphRAG Job CPU cores')
param graphragJobCpu string = '4.0'

@description('GraphRAG Job memory')
param graphragJobMemory string = '8Gi'

@description('Enable incremental indexing (REQ-GRMCP-015)')
param enableIncrementalIndexing bool = false

// ============================================================================
// Variables
// ============================================================================

var abbrs = loadJsonContent('./abbreviations.json')
var resourceToken = toLower(uniqueString(subscription().id, environmentName, location))
var acrResourceIdSegments = split(acrResourceId, '/')
var acrSubscriptionId = acrResourceIdSegments[2]
var acrResourceGroupName = acrResourceIdSegments[4]
var acrRegistryName = acrResourceIdSegments[8]
var tags = {
  'azd-env-name': environmentName
  project: 'graphrag-mcp'
}

// ============================================================================
// Resource Group
// ============================================================================

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: '${abbrs.azureResourceGroup}-graphrag-${environmentName}'
  location: location
  tags: tags
}

// ============================================================================
// Module deployments
// ============================================================================

module networking 'modules/networking.bicep' = {
  name: 'networking'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
  }
}

module logAnalytics 'modules/log-analytics.bicep' = {
  name: 'log-analytics'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
  }
}

// Managed Identity must be created early (before cosmos-db for SQL RBAC)
module managedIdentity 'modules/managed-identity.bicep' = {
  name: 'managed-identity'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
  }
}

module storage 'modules/storage.bicep' = {
  name: 'storage'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
    servicesSubnetId: networking.outputs.servicesSubnetId
    vnetId: networking.outputs.vnetId
  }
}

module cosmosDb 'modules/cosmos-db.bicep' = {
  name: 'cosmos-db'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
    maxThroughput: cosmosDbMaxThroughput
    managedIdentityPrincipalId: managedIdentity.outputs.managedIdentityPrincipalId
    servicesSubnetId: networking.outputs.servicesSubnetId
    vnetId: networking.outputs.vnetId
  }
}

module keyVault 'modules/key-vault.bicep' = {
  name: 'key-vault'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
    servicesSubnetId: networking.outputs.servicesSubnetId
    vnetId: networking.outputs.vnetId
    cosmosConnectionString: cosmosDb.outputs.cosmosConnectionString
  }
}

module openAi 'modules/openai.bicep' = {
  name: 'openai'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
    servicesSubnetId: networking.outputs.servicesSubnetId
    vnetId: networking.outputs.vnetId
    gptCapacity: openAiGptCapacity
    embeddingCapacity: openAiEmbeddingCapacity
  }
}

module aiSearch 'modules/ai-search.bicep' = {
  name: 'ai-search'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
    servicesSubnetId: networking.outputs.servicesSubnetId
    vnetId: networking.outputs.vnetId
  }
}

// RBAC role assignments (depends on all resource modules)
module rbacAssignments 'modules/rbac.bicep' = {
  name: 'rbac-assignments'
  scope: rg
  params: {
    managedIdentityPrincipalId: managedIdentity.outputs.managedIdentityPrincipalId
    managedIdentityId: managedIdentity.outputs.managedIdentityId
    keyVaultId: keyVault.outputs.keyVaultId
    storageAccountId: storage.outputs.storageAccountId
    openAiId: openAi.outputs.openAiId
    aiSearchId: aiSearch.outputs.aiSearchId
  }
}

module acrRbacAssignments 'modules/acr-rbac.bicep' = {
  name: 'acr-rbac-assignments'
  scope: resourceGroup(acrSubscriptionId, acrResourceGroupName)
  params: {
    managedIdentityPrincipalId: managedIdentity.outputs.managedIdentityPrincipalId
    managedIdentityId: managedIdentity.outputs.managedIdentityId
    acrResourceId: acrResourceId
    acrRegistryName: acrRegistryName
  }
}

module containerAppsEnv 'modules/container-apps-env.bicep' = {
  name: 'container-apps-env'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
    infraSubnetId: networking.outputs.infraSubnetId
    logAnalyticsWorkspaceId: logAnalytics.outputs.logAnalyticsWorkspaceId
    logAnalyticsSharedKey: logAnalytics.outputs.logAnalyticsSharedKey
  }
}

module graphragJob 'modules/graphrag-job.bicep' = {
  name: 'graphrag-job'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
    containerAppsEnvId: containerAppsEnv.outputs.containerAppsEnvId
    managedIdentityId: managedIdentity.outputs.managedIdentityId
    managedIdentityClientId: managedIdentity.outputs.managedIdentityClientId
    graphragImage: graphragImage
    cronSchedule: cronSchedule
    cpu: graphragJobCpu
    memory: graphragJobMemory
    keyVaultName: keyVault.outputs.keyVaultName
    openAiEndpoint: openAi.outputs.openAiEndpoint
    gptDeploymentName: openAi.outputs.gptDeploymentName
    embeddingDeploymentName: openAi.outputs.embeddingDeploymentName
    storageAccountBlobUrl: storage.outputs.storageAccountBlobUrl
    aiSearchEndpoint: aiSearch.outputs.aiSearchEndpoint
    enableIncrementalIndexing: enableIncrementalIndexing
  }
}

module mcpServer 'modules/mcp-server.bicep' = if (enableMcpServer) {
  name: 'mcp-server'
  scope: rg
  params: {
    resourceToken: resourceToken
    location: location
    tags: tags
    containerAppsEnvId: containerAppsEnv.outputs.containerAppsEnvId
    managedIdentityId: managedIdentity.outputs.managedIdentityId
    managedIdentityClientId: managedIdentity.outputs.managedIdentityClientId
    graphragImage: graphragImage
    keyVaultName: keyVault.outputs.keyVaultName
    openAiEndpoint: openAi.outputs.openAiEndpoint
    gptDeploymentName: openAi.outputs.gptDeploymentName
    embeddingDeploymentName: openAi.outputs.embeddingDeploymentName
    storageAccountBlobUrl: storage.outputs.storageAccountBlobUrl
    aiSearchEndpoint: aiSearch.outputs.aiSearchEndpoint
  }
}

// ============================================================================
// Outputs
// ============================================================================

output resourceGroupName string = rg.name
output cosmosDbEndpoint string = cosmosDb.outputs.cosmosAccountEndpoint
output openAiEndpoint string = openAi.outputs.openAiEndpoint
output storageAccountUrl string = storage.outputs.storageAccountBlobUrl
output aiSearchEndpoint string = aiSearch.outputs.aiSearchEndpoint
output keyVaultUri string = keyVault.outputs.keyVaultUri
output managedIdentityClientId string = managedIdentity.outputs.managedIdentityClientId
output graphragJobName string = graphragJob.outputs.jobName
#disable-next-line BCP318
output mcpServerUrl string = enableMcpServer ? mcpServer.outputs.mcpServerUrl : 'N/A'
