// ============================================================================
// openai.bicep — DES-GRMCP-001 §3.2
// Azure OpenAI with GPT-4o and text-embedding-3-large deployments
// ============================================================================

@description('Resource token for unique naming')
param resourceToken string

@description('Azure region')
param location string

@description('Resource tags')
param tags object

@description('Services subnet ID for private endpoint')
param servicesSubnetId string

@description('VNet ID for private DNS zone link')
param vnetId string

@description('GPT-4o deployment capacity (TPM in thousands)')
param gptCapacity int = 80

@description('text-embedding-3-large deployment capacity (TPM in thousands)')
param embeddingCapacity int = 120

var abbrs = loadJsonContent('../abbreviations.json')

resource openAi 'Microsoft.CognitiveServices/accounts@2024-04-01-preview' = {
  name: '${abbrs.azureOpenAIAccount}-graphrag-${resourceToken}'
  location: location
  tags: tags
  kind: 'OpenAI'
  sku: {
    name: 'S0'
  }
  properties: {
    customSubDomainName: '${abbrs.azureOpenAIAccount}-graphrag-${resourceToken}'
    publicNetworkAccess: 'Disabled'
    networkAcls: {
      defaultAction: 'Deny'
    }
  }
}

resource gptDeployment 'Microsoft.CognitiveServices/accounts/deployments@2024-04-01-preview' = {
  parent: openAi
  name: 'gpt-4o'
  sku: {
    name: 'Standard'
    capacity: gptCapacity
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: 'gpt-4o'
      version: '2024-08-06'
    }
  }
}

resource embeddingDeployment 'Microsoft.CognitiveServices/accounts/deployments@2024-04-01-preview' = {
  parent: openAi
  name: 'text-embedding-3-large'
  sku: {
    name: 'Standard'
    capacity: embeddingCapacity
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: 'text-embedding-3-large'
      version: '1'
    }
  }
  dependsOn: [
    gptDeployment
  ]
}

// Private Endpoint
resource privateDnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.openai.azure.com'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZone
  name: '${privateDnsZone.name}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnetId
    }
    registrationEnabled: false
  }
}

resource privateEndpoint 'Microsoft.Network/privateEndpoints@2024-01-01' = {
  name: 'pe-${openAi.name}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: servicesSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-${openAi.name}'
        properties: {
          privateLinkServiceId: openAi.id
          groupIds: [
            'account'
          ]
        }
      }
    ]
  }
}

resource privateDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-01-01' = {
  parent: privateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'config'
        properties: {
          privateDnsZoneId: privateDnsZone.id
        }
      }
    ]
  }
}

output openAiId string = openAi.id
output openAiName string = openAi.name
output openAiEndpoint string = openAi.properties.endpoint
output gptDeploymentName string = gptDeployment.name
output embeddingDeploymentName string = embeddingDeployment.name
