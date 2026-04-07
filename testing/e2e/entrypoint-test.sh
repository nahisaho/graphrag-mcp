#!/bin/bash
set -euo pipefail

# ============================================================================
# entrypoint-test.sh — E2E テスト用 settings.yml 生成 + GraphRAG 実行
# OpenAI (api.openai.com) + Cosmos DB Emulator + LanceDB
# ============================================================================

SETTINGS_FILE="/workspace/settings.yml"

# Create a Python wrapper that disables SSL verification before running graphrag
# (required because Cosmos DB Emulator uses self-signed certificates)
cat > /workspace/graphrag_wrapper.py <<'WRAPPER_EOF'
import ssl
ssl._create_default_https_context = ssl._create_unverified_context

import requests.adapters
_orig_send = requests.adapters.HTTPAdapter.send
def _patched_send(self, request, stream=False, timeout=None, verify=True, cert=None, proxies=None):
    return _orig_send(self, request, stream=stream, timeout=timeout, verify=False, cert=cert, proxies=proxies)
requests.adapters.HTTPAdapter.send = _patched_send

import sys
sys.argv = ["graphrag", "index", "--root", "/workspace"]
from graphrag.cli.main import app
app()
WRAPPER_EOF

# Use quoted heredoc to prevent bash variable expansion.
# GraphRAG resolves ${VAR} from environment variables at runtime.
cat > "${SETTINGS_FILE}" <<'SETTINGS_EOF'
completion_models:
  default_completion_model:
    model_provider: openai
    model: gpt-4o-mini
    auth_method: api_key
    api_key: ${GRAPHRAG_API_KEY}

embedding_models:
  default_embedding_model:
    model_provider: openai
    model: text-embedding-3-small
    auth_method: api_key
    api_key: ${GRAPHRAG_API_KEY}

input:
  type: text

input_storage:
  type: file
  base_dir: /workspace/input

output_storage:
  type: cosmosdb
  connection_string: ${COSMOS_CONNECTION_STRING}
  database_name: graphrag
  container_name: output

cache:
  type: json
  storage:
    type: file
    base_dir: /workspace/cache

vector_store:
  type: lancedb
  db_uri: /workspace/lancedb

snapshots:
  graphml: false
  embeddings: false
  raw_graph: false

extract_graph:
  entity_types:
    - organization
    - technology
    - service
    - concept

chunking:
  size: 300
  overlap: 100
SETTINGS_EOF

echo "[entrypoint-test] settings.yml generated:"
cat "${SETTINGS_FILE}"
echo ""
echo "[entrypoint-test] Starting GraphRAG indexing..."
exec python3 /workspace/graphrag_wrapper.py
