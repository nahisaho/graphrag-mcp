using '../main.bicep'

param environmentName = 'staging'
param location = 'japaneast'
param acrName = '' // TODO: Set your ACR name
param cosmosDbMaxThroughput = 4000
param openAiGptCapacity = 80
param openAiEmbeddingCapacity = 120
param cronSchedule = '0 17 * * *'
param enableMcpServer = true
param graphragJobCpu = '4.0'
param graphragJobMemory = '8Gi'
param enableIncrementalIndexing = false
