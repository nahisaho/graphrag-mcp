// ============================================================================
// cosmos-db.bicep — DES-GRMCP-001 §3.1, §8
// Cosmos DB NoSQL for GraphRAG graph index storage + cache
// ============================================================================

@description('Resource token for unique naming')
param resourceToken string

@description('Azure region')
param location string

@description('Resource tags')
param tags object

@description('Autoscale max throughput in RU/s')
param maxThroughput int = 4000

@description('Services subnet ID for private endpoint')
param servicesSubnetId string

@description('VNet ID for private DNS zone link')
param vnetId string

@description('Managed Identity principal ID for SQL RBAC')
param managedIdentityPrincipalId string

var abbrs = loadJsonContent('../abbreviations.json')
var accountName = toLower('${abbrs.azureCosmosDBAccount}-graphrag-${resourceToken}')

// GraphRAG v3 output containers
var containers = [
  { name: 'entities', partitionKey: '/id' }
  { name: 'relationships', partitionKey: '/id' }
  { name: 'communities', partitionKey: '/id' }
  { name: 'community_reports', partitionKey: '/id' }
  { name: 'documents', partitionKey: '/id' }
  { name: 'text_units', partitionKey: '/id' }
  { name: 'covariates', partitionKey: '/id' }
  { name: 'cache', partitionKey: '/id' }
]

resource cosmosAccount 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' = {
  name: accountName
  location: location
  tags: tags
  kind: 'GlobalDocumentDB'
  properties: {
    databaseAccountOfferType: 'Standard'
    consistencyPolicy: {
      defaultConsistencyLevel: 'Session'
    }
    locations: [
      {
        locationName: location
        failoverPriority: 0
        isZoneRedundant: false
      }
    ]
    backupPolicy: {
      type: 'Continuous'
      continuousModeProperties: {
        tier: 'Continuous7Days'
      }
    }
    publicNetworkAccess: 'Disabled'
  }
}

resource database 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases@2024-05-15' = {
  parent: cosmosAccount
  name: 'graphrag'
  properties: {
    options: {
      autoscaleSettings: {
        maxThroughput: maxThroughput
      }
    }
    resource: {
      id: 'graphrag'
    }
  }
}

resource cosmosContainers 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers@2024-05-15' = [
  for container in containers: {
    parent: database
    name: container.name
    properties: {
      resource: {
        id: container.name
        partitionKey: {
          paths: [
            container.partitionKey
          ]
          kind: 'Hash'
          version: 2
        }
      }
    }
  }
]

// Cosmos DB SQL RBAC — Data Contributor role for Managed Identity
resource sqlRoleAssignment 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2024-05-15' = {
  parent: cosmosAccount
  name: guid(cosmosAccount.id, managedIdentityPrincipalId, '00000000-0000-0000-0000-000000000002')
  properties: {
    roleDefinitionId: '${cosmosAccount.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002'
    principalId: managedIdentityPrincipalId
    scope: cosmosAccount.id
  }
}

// Private Endpoint
resource privateDnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.documents.azure.com'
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
  name: 'pe-${cosmosAccount.name}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: servicesSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-${cosmosAccount.name}'
        properties: {
          privateLinkServiceId: cosmosAccount.id
          groupIds: [
            'Sql'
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

output cosmosAccountId string = cosmosAccount.id
output cosmosAccountName string = cosmosAccount.name
output cosmosAccountEndpoint string = cosmosAccount.properties.documentEndpoint
#disable-next-line outputs-should-not-contain-secrets
output cosmosConnectionString string = cosmosAccount.listConnectionStrings().connectionStrings[0].connectionString
