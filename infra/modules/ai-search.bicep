// ============================================================================
// ai-search.bicep — DES-GRMCP-001 §3.5
// Azure AI Search (Standard SKU, semantic enabled)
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

var abbrs = loadJsonContent('../abbreviations.json')

resource aiSearch 'Microsoft.Search/searchServices@2024-03-01-preview' = {
  name: '${abbrs.azureSearchService}-graphrag-${resourceToken}'
  location: location
  tags: tags
  sku: {
    name: 'standard'
  }
  properties: {
    replicaCount: 1
    partitionCount: 1
    hostingMode: 'default'
    publicNetworkAccess: 'disabled'
    semanticSearch: 'standard'
  }
}

// Private Endpoint
resource privateDnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.search.windows.net'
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
  name: 'pe-${aiSearch.name}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: servicesSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-${aiSearch.name}'
        properties: {
          privateLinkServiceId: aiSearch.id
          groupIds: [
            'searchService'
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

output aiSearchId string = aiSearch.id
output aiSearchName string = aiSearch.name
output aiSearchEndpoint string = 'https://${aiSearch.name}.search.windows.net'
