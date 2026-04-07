// ============================================================================
// graphrag-job.bicep — DES-GRMCP-001 §3.3
// Container Apps Job for nightly GraphRAG indexing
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

@description('Cron schedule (UTC)')
param cronSchedule string = '0 17 * * *'

@description('Job CPU')
param cpu string = '4.0'

@description('Job Memory')
param memory string = '8Gi'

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

@description('Enable incremental indexing')
param enableIncrementalIndexing bool = false

var abbrs = loadJsonContent('../abbreviations.json')
var registryServer = first(split(graphragImage, '/'))

resource graphragJob 'Microsoft.App/jobs@2024-03-01' = {
  name: '${abbrs.azureContainerAppsJob}-graphrag-${resourceToken}'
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
      triggerType: 'Schedule'
      registries: [
        {
          server: registryServer
          identity: managedIdentityId
        }
      ]
      scheduleTriggerConfig: {
        cronExpression: cronSchedule
        parallelism: 1
        replicaCompletionCount: 1
      }
      replicaTimeout: 7200
      replicaRetryLimit: 1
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
          name: 'graphrag'
          image: graphragImage
          resources: {
            cpu: json(cpu)
            memory: memory
          }
          command: [
            '/workspace/entrypoint.sh'
          ]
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
              name: 'AI_SEARCH_ENDPOINT'
              value: aiSearchEndpoint
            }
            {
              name: 'ENABLE_INCREMENTAL_INDEXING'
              value: string(enableIncrementalIndexing)
            }
          ]
        }
      ]
    }
  }
}

output jobId string = graphragJob.id
output jobName string = graphragJob.name
