// ============================================================================
// container-apps-env.bicep — DES-GRMCP-001 §3.3/§3.4 (shared environment)
// Container Apps Environment with VNet integration
// ============================================================================

@description('Resource token for unique naming')
param resourceToken string

@description('Azure region')
param location string

@description('Resource tags')
param tags object

@description('Infrastructure subnet ID (snet-infra)')
param infraSubnetId string

@description('Log Analytics Workspace ID')
param logAnalyticsWorkspaceId string

@description('Log Analytics Workspace shared key')
@secure()
param logAnalyticsSharedKey string

var abbrs = loadJsonContent('../abbreviations.json')

resource containerAppsEnv 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: '${abbrs.azureContainerAppsEnvironment}-graphrag-${resourceToken}'
  location: location
  tags: tags
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalyticsWorkspaceId
        sharedKey: logAnalyticsSharedKey
      }
    }
    vnetConfiguration: {
      infrastructureSubnetId: infraSubnetId
      internal: true
    }
    workloadProfiles: [
      {
        name: 'Consumption'
        workloadProfileType: 'Consumption'
      }
    ]
  }
}

output containerAppsEnvId string = containerAppsEnv.id
output containerAppsEnvName string = containerAppsEnv.name
output defaultDomain string = containerAppsEnv.properties.defaultDomain
