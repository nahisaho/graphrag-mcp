// ============================================================================
// mcp-server.bicep — DES-GRMCP-001 §3.4
// Container App for MCP Server (Streamable HTTP, HTTPS)
// ============================================================================

@description('Resource token for unique naming')
param resourceToken string

@description('Azure region')
param location string

@description('Resource tags')
param tags object

@description('Container Apps Environment ID')
param containerAppsEnvId string

@description('User-Assigned Managed Identity ID')
param managedIdentityId string

@description('User-Assigned Managed Identity Client ID')
param managedIdentityClientId string

@description('GraphRAG Docker image (ACR)')
param graphragImage string

@description('Key Vault name for secret references')
param keyVaultName string

@description('Azure OpenAI endpoint')
param openAiEndpoint string

@description('GPT deployment name')
param gptDeploymentName string

@description('Embedding deployment name')
param embeddingDeploymentName string

@description('Storage account blob URL')
param storageAccountBlobUrl string

@description('AI Search endpoint')
param aiSearchEndpoint string

var abbrs = loadJsonContent('../abbreviations.json')
var registryServer = first(split(graphragImage, '/'))

resource mcpServer 'Microsoft.App/containerApps@2024-03-01' = {
  name: '${abbrs.azureContainerApp}-mcp-${resourceToken}'
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: containerAppsEnvId
    configuration: {
      activeRevisionsMode: 'Single'
      registries: [
        {
          server: registryServer
          identity: managedIdentityId
        }
      ]
      ingress: {
        external: true
        targetPort: 443
        transport: 'http'
        allowInsecure: false
      }
      secrets: [
        {
          name: 'cosmos-connection-string'
          keyVaultUrl: 'https://${keyVaultName}${environment().suffixes.keyvaultDns}/secrets/cosmos-connection-string'
          identity: managedIdentityId
        }
      ]
    }
    template: {
      containers: [
        {
          name: 'mcp-server'
          image: graphragImage
          command: [
            'python'
            '-m'
            'mcp_server.server'
          ]
          resources: {
            cpu: json('1.0')
            memory: '2Gi'
          }
          env: [
            {
              name: 'AZURE_CLIENT_ID'
              value: managedIdentityClientId
            }
            {
              name: 'COSMOS_CONNECTION_STRING'
              secretRef: 'cosmos-connection-string'
            }
            {
              name: 'AZURE_OPENAI_ENDPOINT'
              value: openAiEndpoint
            }
            {
              name: 'AZURE_OPENAI_GPT_DEPLOYMENT'
              value: gptDeploymentName
            }
            {
              name: 'AZURE_OPENAI_EMBEDDING_DEPLOYMENT'
              value: embeddingDeploymentName
            }
            {
              name: 'AZURE_STORAGE_ACCOUNT_URL'
              value: storageAccountBlobUrl
            }
            {
              name: 'AZURE_STORAGE_INPUT_CONTAINER_NAME'
              value: 'input'
            }
            {
              name: 'AI_SEARCH_ENDPOINT'
              value: aiSearchEndpoint
            }
            {
              name: 'MCP_SERVER_PORT'
              value: '443'
            }
            {
              name: 'MCP_STREAMABLE_HTTP_PATH'
              value: '/mcp'
            }
          ]
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 3
      }
    }
  }
}

output mcpServerFqdn string = mcpServer.properties.configuration.ingress.fqdn
output mcpServerUrl string = 'https://${mcpServer.properties.configuration.ingress.fqdn}'
