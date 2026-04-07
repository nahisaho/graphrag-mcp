// ============================================================================
// networking.bicep — DES-GRMCP-001 §3.6
// VNet + Subnets for Container Apps Environment and Private Endpoints
// ============================================================================

@description('Resource token for unique naming')
param resourceToken string

@description('Azure region')
param location string

@description('Resource tags')
param tags object

var abbrs = loadJsonContent('../abbreviations.json')

resource vnet 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: '${abbrs.azureVirtualNetwork}-graphrag-${resourceToken}'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.0.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-infra'
        properties: {
          addressPrefix: '10.0.0.0/23'
          delegations: [
            {
              name: 'Microsoft.App.environments'
              properties: {
                serviceName: 'Microsoft.App/environments'
              }
            }
          ]
        }
      }
      {
        name: 'snet-services'
        properties: {
          addressPrefix: '10.0.2.0/24'
          privateEndpointNetworkPolicies: 'Disabled'
        }
      }
    ]
  }
}

output vnetId string = vnet.id
output vnetName string = vnet.name
output infraSubnetId string = vnet.properties.subnets[0].id
output servicesSubnetId string = vnet.properties.subnets[1].id
