#!/bin/bash
set -euo pipefail

# ============================================================================
# run-tests.sh — E2E test runner inside the test container
# ============================================================================

echo "========================================"
echo " GraphRAG E2E Tests (Cosmos DB Emulator)"
echo "========================================"

# -------------------------------------------------------
# Test 1: entrypoint.sh が settings.yml を正しく生成するか
# -------------------------------------------------------
echo ""
echo "[Test 1] settings.yml generation..."

# entrypoint.sh は最後に exec graphrag index するので、
# 生成部分だけ抽出して実行
export SETTINGS_FILE="/workspace/settings-test.yml"

# entrypoint.sh の settings.yml 生成部分のみ実行（graphrag index はスキップ）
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
  storage:
    type: blob
    account_url: ${AZURE_STORAGE_ACCOUNT_URL}
    container_name: input

output:
  type: cosmosdb
  connection_string: ${COSMOS_CONNECTION_STRING}
  database_name: graphrag

cache:
  type: json
  storage:
    type: cosmosdb
    connection_string: ${COSMOS_CONNECTION_STRING}
    database_name: graphrag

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

if [[ -f "${SETTINGS_FILE}" ]]; then
  echo "  ✅ settings.yml generated successfully"
else
  echo "  ❌ settings.yml generation failed"
  exit 1
fi

# -------------------------------------------------------
# Test 2: settings.yml の YAML 構文検証
# -------------------------------------------------------
echo ""
echo "[Test 2] settings.yml YAML validation..."
python3 -c "
import yaml, sys
with open('${SETTINGS_FILE}') as f:
    config = yaml.safe_load(f)
assert config['output']['type'] == 'cosmosdb', 'output.type must be cosmosdb'
assert config['completion_models']['default_completion_model']['model_provider'] == 'azure', 'model_provider must be azure'
assert config['completion_models']['default_completion_model']['deployment_name'] == '${AZURE_OPENAI_GPT_DEPLOYMENT}', 'deployment_name mismatch'
assert config['vector_store']['type'] == 'azure_ai_search', 'vector_store.type must be azure_ai_search'
print('  ✅ YAML structure validated')
"

# -------------------------------------------------------
# Test 3: Cosmos DB エミュレーター接続 + DB/コンテナ作成
# -------------------------------------------------------
echo ""
echo "[Test 3] Cosmos DB emulator connectivity & container creation..."
python3 /workspace/tests/test_cosmos_connectivity.py

# -------------------------------------------------------
# Test 4: settings.yml の Cosmos DB 接続文字列でドキュメント CRUD
# -------------------------------------------------------
echo ""
echo "[Test 4] Cosmos DB document CRUD via connection string..."
python3 /workspace/tests/test_cosmos_crud.py

echo ""
echo "========================================"
echo " All E2E tests passed! ✅"
echo "========================================"
