"""
test_cosmos_connectivity.py
Cosmos DB エミュレーターへの接続と GraphRAG 用 DB/コンテナ作成テスト
"""
import os
import ssl
import urllib3

# Suppress SSL warnings for emulator self-signed cert
urllib3.disable_warnings(urllib3.exceptions.InsecureRequestWarning)

from azure.cosmos import CosmosClient, PartitionKey

ENDPOINT = os.environ["COSMOS_ENDPOINT"]
KEY = os.environ["COSMOS_KEY"]
DATABASE_NAME = "graphrag"

# GraphRAG v3 required containers (DES-GRMCP-001 §8)
CONTAINERS = [
    "entities",
    "relationships",
    "communities",
    "community_reports",
    "documents",
    "text_units",
    "covariates",
    "cache",
]


def _retry(fn, max_retries=24, retry_delay=5, label="operation"):
    """Retry a Cosmos operation with backoff (emulator may return ServiceUnavailable during init)."""
    import time
    for attempt in range(max_retries):
        try:
            return fn()
        except Exception as e:
            if attempt < max_retries - 1:
                print(f"  ⏳ {label} not ready (attempt {attempt+1}/{max_retries}): {type(e).__name__}")
                time.sleep(retry_delay)
            else:
                print(f"  ❌ {label} failed after {max_retries} attempts")
                raise


def test_connectivity_and_containers():
    # Connect with SSL verification disabled (emulator uses self-signed cert)
    # Use Gateway connection mode for Docker network compatibility
    client = CosmosClient(
        ENDPOINT,
        credential=KEY,
        connection_verify=False,
        connection_mode="Gateway",
    )

    # Create database (with retry — emulator data plane may take longer than healthcheck)
    db = _retry(
        lambda: client.create_database_if_not_exists(id=DATABASE_NAME),
        label="Database create",
    )
    print(f"  ✅ Database '{DATABASE_NAME}' created/verified")

    # Create all 8 GraphRAG containers (with retry for each)
    for container_name in CONTAINERS:
        _retry(
            lambda name=container_name: db.create_container_if_not_exists(
                id=name,
                partition_key=PartitionKey(path="/id"),
            ),
            label=f"Container '{container_name}'",
        )
        print(f"  ✅ Container '{container_name}' created/verified")

    # Verify container count
    containers = list(db.list_containers())
    container_names = {c["id"] for c in containers}
    missing = set(CONTAINERS) - container_names
    if missing:
        raise AssertionError(f"Missing containers: {missing}")

    print(f"  ✅ All {len(CONTAINERS)} containers verified in '{DATABASE_NAME}'")


if __name__ == "__main__":
    test_connectivity_and_containers()
