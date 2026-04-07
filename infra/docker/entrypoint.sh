#!/bin/bash
set -euo pipefail

# ============================================================================
# entrypoint.sh — DES-GRMCP-001 §7, §7.1, §7.2
# Generate settings.yml from environment variables and run GraphRAG indexing
# ============================================================================

SETTINGS_FILE="/workspace/settings.yml"

cat > "${SETTINGS_FILE}" <<SETTINGS_EOF
completion_models:
  default_completion_model:
    model_provider: azure
    model: gpt-4o
    deployment_name: ${AZURE_OPENAI_GPT_DEPLOYMENT}
    api_base: ${AZURE_OPENAI_ENDPOINT}
    api_version: "2024-12-01-preview"
    auth_method: azure_managed_identity

embedding_models:
  default_embedding_model:
    model_provider: azure
    model: text-embedding-3-large
    deployment_name: ${AZURE_OPENAI_EMBEDDING_DEPLOYMENT}
    api_base: ${AZURE_OPENAI_ENDPOINT}
    api_version: "2024-12-01-preview"
    auth_method: azure_managed_identity

input:
  type: text

input_storage:
  type: blob
  account_url: ${AZURE_STORAGE_ACCOUNT_URL}
  container_name: input

output_storage:
  type: cosmosdb
  connection_string: ${COSMOS_CONNECTION_STRING}
  database_name: graphrag
  container_name: output

cache:
  type: json
  storage:
    type: cosmosdb
    connection_string: ${COSMOS_CONNECTION_STRING}
    database_name: graphrag
    container_name: cache

vector_store:
  type: azure_ai_search
  url: ${AI_SEARCH_ENDPOINT}
  audience: https://search.azure.com
  index_schema:
    text_unit_text:
      index_name: text-unit-text
      vector_size: 3072
    entity_description:
      index_name: entity-description
      vector_size: 3072
    community_full_content:
      index_name: community-full-content
      vector_size: 3072
SETTINGS_EOF

# Append incremental indexing config if enabled (REQ-GRMCP-015, §7.2)
if [[ "${ENABLE_INCREMENTAL_INDEXING:-false}" == "true" ]]; then
  cat >> "${SETTINGS_FILE}" <<INCR_EOF

update_output_storage:
  type: cosmosdb
  connection_string: ${COSMOS_CONNECTION_STRING}
  database_name: graphrag
  container_name: output
INCR_EOF
fi

echo "[entrypoint] settings.yml generated at ${SETTINGS_FILE}"

# Run GraphRAG indexing
exec graphrag index --root /workspace
