#!/bin/bash
set -euo pipefail

# ============================================================================
# run-e2e.sh — Cosmos DB エミュレーター E2E テスト実行
#
# Usage:
#   ./testing/e2e/run-e2e.sh          # Cosmos DB 接続/CRUD テストのみ
#   ./testing/e2e/run-e2e.sh --full   # GraphRAG indexing → Cosmos DB 検証フル E2E
# ============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
FULL_MODE=false

if [[ "${1:-}" == "--full" ]]; then
  FULL_MODE=true
fi

echo "========================================"
echo " GraphRAG E2E Test Suite"
echo " Mode: $(${FULL_MODE} && echo 'FULL (IndexIng + Verify)' || echo 'Unit (Cosmos DB only)')"
echo "========================================"

cd "${PROJECT_ROOT}"

# Validate API key for full mode
if ${FULL_MODE}; then
  if [[ -z "${OPENAI_API_KEY:-}" ]]; then
    echo "❌ OPENAI_API_KEY is required for --full mode"
    echo "   export OPENAI_API_KEY=sk-..."
    exit 1
  fi
  echo " OpenAI API Key: ...${OPENAI_API_KEY: -4}"
fi

# Cleanup on exit
cleanup() {
  echo ""
  echo "[cleanup] Stopping containers..."
  docker compose -f docker-compose.e2e.yml down -v 2>/dev/null || true
}
trap cleanup EXIT

# Build and run
echo ""
echo "[1/4] Building test containers..."
if ${FULL_MODE}; then
  docker compose -f docker-compose.e2e.yml build e2e-test graphrag-indexing verify-indexing
else
  docker compose -f docker-compose.e2e.yml build e2e-test
fi

echo ""
echo "[2/4] Starting Cosmos DB emulator (this may take 60-90s)..."
docker compose -f docker-compose.e2e.yml up cosmosdb -d

echo ""
echo "[2/4] Waiting for emulator to be healthy..."
timeout=180
elapsed=0
while ! docker compose -f docker-compose.e2e.yml ps cosmosdb | grep -q "healthy"; do
  if [[ $elapsed -ge $timeout ]]; then
    echo "  ❌ Emulator failed to start within ${timeout}s"
    docker compose -f docker-compose.e2e.yml logs cosmosdb
    exit 1
  fi
  sleep 5
  elapsed=$((elapsed + 5))
  echo "  ... waiting (${elapsed}s)"
done
echo "  ✅ Emulator is healthy"

echo ""
echo "[3/4] Running Cosmos DB connectivity & CRUD tests..."
docker compose -f docker-compose.e2e.yml run --rm e2e-test
echo "  ✅ Unit tests passed"

if ${FULL_MODE}; then
  echo ""
  echo "[4/4] Running GraphRAG indexing (OpenAI + Cosmos DB Emulator)..."
  echo "  ⏳ This may take 3-10 minutes depending on OpenAI response times..."
  docker compose -f docker-compose.e2e.yml run --rm graphrag-indexing

  echo ""
  echo "[4/4] Verifying indexing results in Cosmos DB..."
  docker compose -f docker-compose.e2e.yml run --rm verify-indexing
else
  echo ""
  echo "[4/4] Skipped (use --full for GraphRAG indexing test)"
fi

echo ""
echo "========================================"
echo " E2E Tests PASSED ✅"
echo "========================================"
