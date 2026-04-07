"""
test_cosmos_crud.py
接続文字列を使った Cosmos DB ドキュメント CRUD テスト
(GraphRAG が実行時に行う操作をシミュレート)
"""
import os
import uuid
import urllib3

urllib3.disable_warnings(urllib3.exceptions.InsecureRequestWarning)

from azure.cosmos import CosmosClient

CONNECTION_STRING = os.environ["COSMOS_CONNECTION_STRING"]
DATABASE_NAME = "graphrag"


def test_crud_operations():
    client = CosmosClient.from_connection_string(
        CONNECTION_STRING,
        connection_verify=False,
        connection_mode="Gateway",
    )
    db = client.get_database_client(DATABASE_NAME)

    # --- Test: entities container CRUD ---
    container = db.get_container_client("entities")
    doc_id = str(uuid.uuid4())

    # CREATE
    doc = {
        "id": doc_id,
        "name": "Test Entity",
        "type": "ORGANIZATION",
        "description": "E2E test entity for GraphRAG pipeline validation",
    }
    created = container.create_item(body=doc)
    assert created["id"] == doc_id
    print("  ✅ CREATE: entity document created")

    # READ
    read_doc = container.read_item(item=doc_id, partition_key=doc_id)
    assert read_doc["name"] == "Test Entity"
    print("  ✅ READ: entity document read")

    # UPDATE (replace)
    read_doc["description"] = "Updated description"
    replaced = container.replace_item(item=doc_id, body=read_doc)
    assert replaced["description"] == "Updated description"
    print("  ✅ UPDATE: entity document updated")

    # QUERY (point query similar to GraphRAG)
    query = "SELECT * FROM c WHERE c.type = @type"
    params = [{"name": "@type", "value": "ORGANIZATION"}]
    results = list(
        container.query_items(
            query=query,
            parameters=params,
            enable_cross_partition_query=True,
        )
    )
    assert any(r["id"] == doc_id for r in results)
    print(f"  ✅ QUERY: found {len(results)} entity document(s)")

    # DELETE
    container.delete_item(item=doc_id, partition_key=doc_id)
    print("  ✅ DELETE: entity document deleted")

    # --- Test: cache container write (GraphRAG cache pattern) ---
    cache_container = db.get_container_client("cache")
    cache_id = str(uuid.uuid4())
    cache_doc = {
        "id": cache_id,
        "key": "llm_cache_test",
        "value": '{"result": "cached_response"}',
    }
    cache_container.create_item(body=cache_doc)
    read_cache = cache_container.read_item(item=cache_id, partition_key=cache_id)
    assert read_cache["key"] == "llm_cache_test"
    cache_container.delete_item(item=cache_id, partition_key=cache_id)
    print("  ✅ CACHE: write/read/delete cycle verified")


if __name__ == "__main__":
    test_crud_operations()
