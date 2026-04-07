#!/bin/bash
set -euo pipefail

# ============================================================================
# deploy.sh — DES-GRMCP-001 §5
# GraphRAG Infrastructure Deployment Script
# ============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="${SCRIPT_DIR}"

# Default values
ENVIRONMENT="${1:-dev}"
LOCATION="${LOCATION:-japaneast}"
ACR_NAME="${ACR_NAME:-}"

if [[ -z "${ACR_NAME}" ]]; then
  echo "ERROR: ACR_NAME environment variable is required."
  echo "Usage: ACR_NAME=<your-acr> ./deploy.sh [dev|staging|prod]"
  exit 1
fi

PARAM_FILE="${INFRA_DIR}/parameters/${ENVIRONMENT}.bicepparam"

if [[ ! -f "${PARAM_FILE}" ]]; then
  echo "ERROR: Parameter file not found: ${PARAM_FILE}"
  echo "Available environments: dev, staging, prod"
  exit 1
fi

echo "========================================"
echo " GraphRAG Infrastructure Deployment"
echo " Environment: ${ENVIRONMENT}"
echo " Location:    ${LOCATION}"
echo " ACR:         ${ACR_NAME}"
echo "========================================"

ACR_RESOURCE_ID="$(az acr show --name "${ACR_NAME}" --query id --output tsv)"

if [[ -z "${ACR_RESOURCE_ID}" ]]; then
  echo "ERROR: Failed to resolve ACR resource ID for ${ACR_NAME}."
  exit 1
fi

# Step 1: Build and push Docker image to ACR
echo ""
echo "[Step 1/2] Building Docker image and pushing to ACR..."
az acr build \
  --registry "${ACR_NAME}" \
  --image graphrag:latest \
  --file "${INFRA_DIR}/docker/Dockerfile" \
  "${INFRA_DIR}/docker/"

# Step 2: Deploy infrastructure
echo ""
echo "[Step 2/2] Deploying Bicep infrastructure..."
az deployment sub create \
  --location "${LOCATION}" \
  --template-file "${INFRA_DIR}/main.bicep" \
  --parameters "${PARAM_FILE}" \
  --parameters acrName="${ACR_NAME}" \
  --parameters acrResourceId="${ACR_RESOURCE_ID}"

echo ""
echo "========================================"
echo " Deployment complete!"
echo "========================================"
az deployment sub show \
  --location "${LOCATION}" \
  --name main \
  --query properties.outputs \
  --output table 2>/dev/null || true
