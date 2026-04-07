#!/bin/bash
set -euo pipefail

# ============================================================================
# verify-deployment.sh
# Post-deployment verification for GraphRAG MCP infrastructure
# ============================================================================

LOCATION="${LOCATION:-japaneast}"
DEPLOYMENT_NAME="${DEPLOYMENT_NAME:-main}"
ACR_NAME="${ACR_NAME:-}"

echo "========================================"
echo " GraphRAG Post-Deployment Verification"
echo " Deployment: ${DEPLOYMENT_NAME}"
echo " Location:   ${LOCATION}"
echo "========================================"

deployment_outputs="$(az deployment sub show \
  --name "${DEPLOYMENT_NAME}" \
  --query properties.outputs \
  --output json 2>/dev/null || true)"

if [[ -z "${deployment_outputs}" || "${deployment_outputs}" == "null" ]]; then
  echo "ERROR: Subscription deployment '${DEPLOYMENT_NAME}' was not found."
  echo "Recent subscription deployments:"
  az deployment sub list --query "[].{name:name,location:location,state:properties.provisioningState}" --output table
  exit 1
fi

resource_group_name="$(az deployment sub show --name "${DEPLOYMENT_NAME}" --query properties.outputs.resourceGroupName.value --output tsv)"
mcp_server_url="$(az deployment sub show --name "${DEPLOYMENT_NAME}" --query properties.outputs.mcpServerUrl.value --output tsv)"
graphrag_job_name="$(az deployment sub show --name "${DEPLOYMENT_NAME}" --query properties.outputs.graphragJobName.value --output tsv)"
managed_identity_client_id="$(az deployment sub show --name "${DEPLOYMENT_NAME}" --query properties.outputs.managedIdentityClientId.value --output tsv)"

if [[ -z "${resource_group_name}" || "${resource_group_name}" == "null" ]]; then
  echo "ERROR: resourceGroupName was not found in deployment outputs."
  exit 1
fi

echo ""
echo "[1/6] Resource inventory"
az resource list --resource-group "${resource_group_name}" --output table

echo ""
echo "[2/6] Container Apps"
az containerapp list --resource-group "${resource_group_name}" --output table

echo ""
echo "[3/6] Container Apps Jobs"
az containerapp job list --resource-group "${resource_group_name}" --output table

echo ""
echo "[4/6] Storage containers"
storage_account_name="$(az storage account list --resource-group "${resource_group_name}" --query '[0].name' --output tsv)"
if [[ -n "${storage_account_name}" ]]; then
  az storage container list \
    --account-name "${storage_account_name}" \
    --auth-mode login \
    --query '[].name' \
    --output table
else
  echo "No storage account found in ${resource_group_name}."
fi

echo ""
echo "[5/6] MCP endpoint"
echo "MCP URL: ${mcp_server_url}/mcp"

echo ""
echo "[6/6] Managed Identity / AcrPull"
identity_name="$(az identity list --resource-group "${resource_group_name}" --query '[0].name' --output tsv)"
if [[ -n "${identity_name}" ]]; then
  managed_identity_principal_id="$(az identity show --resource-group "${resource_group_name}" --name "${identity_name}" --query principalId --output tsv)"
  echo "Managed Identity Client ID: ${managed_identity_client_id}"
  echo "Managed Identity Principal ID: ${managed_identity_principal_id}"

  if [[ -n "${ACR_NAME}" ]]; then
    acr_resource_id="$(az acr show --name "${ACR_NAME}" --query id --output tsv)"
    az role assignment list \
      --assignee-object-id "${managed_identity_principal_id}" \
      --scope "${acr_resource_id}" \
      --query "[?roleDefinitionName=='AcrPull'].{principalName:principalName,role:roleDefinitionName,scope:scope}" \
      --output table
  else
    echo "Skip AcrPull check because ACR_NAME is not set."
  fi
else
  echo "No managed identity found in ${resource_group_name}."
fi

echo ""
echo "Verification complete."
echo "Expected checks:"
echo "- GraphRAG job exists: ${graphrag_job_name}"
echo "- MCP endpoint responds at: ${mcp_server_url}/mcp"
echo "- Storage includes input/output containers"
echo "- AcrPull is assigned when ACR_NAME is provided"