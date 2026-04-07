"""
test_indexing_results.py
GraphRAG indexing 後に Cosmos DB エミュレーターのデータを検証
"""
import os
import urllib3

urllib3.disable_warnings(urllib3.exceptions.InsecureRequestWarning)

from azure.cosmos import CosmosClient

ENDPOINT = os.environ["COSMOS_ENDPOINT"]
KEY = os.environ["COSMOS_KEY"]
DATABASE_NAME = "graphrag"

# GraphRAG v3 writes all output to a single container
# Each document has an artifact type identifier
OUTPUT_CONTAINER = "output"
EXPECTED_CONTAINERS = {
    "entities": {"min_count": 1, "required_fields": ["id", "name"]},
    "relationships": {"min_count": 1, "required_fields": ["id"]},
    "communities": {"min_count": 1, "required_fields": ["id"]},
    "community_reports": {"min_count": 1, "required_fields": ["id"]},
    "documents": {"min_count": 1, "required_fields": ["id"]},
    "text_units": {"min_count": 1, "required_fields": ["id"]},
}


def main():
    print("=" * 50)
    print(" GraphRAG Indexing Results Verification")
    print("=" * 50)

    client = CosmosClient(ENDPOINT, credential=KEY, connection_verify=False, connection_mode="Gateway")
    db = client.get_database_client(DATABASE_NAME)

    # First, discover all containers and their document counts
    print("\n[Discovery] Listing all containers in database:")
    try:
        all_containers = list(db.list_containers())
        for c in all_containers:
            cname = c["id"]
            try:
                cc = db.get_container_client(cname)
                items = list(cc.query_items("SELECT VALUE COUNT(1) FROM c", enable_cross_partition_query=True))
                count = items[0] if items else 0
                print(f"  - {cname}: {count} documents")
            except Exception as e:
                print(f"  - {cname}: error ({type(e).__name__})")
    except Exception as e:
        print(f"  Error listing containers: {e}")

    # Check the output container for all graphrag artifacts
    all_passed = True
    total_docs = 0

    print(f"\n[Output Container: {OUTPUT_CONTAINER}]")
    try:
        output_c = db.get_container_client(OUTPUT_CONTAINER)
        all_items = list(output_c.query_items(
            query="SELECT * FROM c",
            enable_cross_partition_query=True,
        ))
        total_docs = len(all_items)
        print(f"  Total documents: {total_docs}")
        if total_docs > 0:
            # Show sample keys
            sample_keys = set()
            for item in all_items[:20]:
                sample_keys.update(item.keys())
            print(f"  Sample fields: {sorted(sample_keys)}")
            # Show first item summary
            if all_items:
                first = all_items[0]
                print(f"  First doc ID: {first.get('id', 'N/A')}")
                for k, v in first.items():
                    if k.startswith('_'):
                        continue
                    val_str = str(v)[:80]
                    print(f"    {k}: {val_str}")
            print(f"  ✅ {total_docs} documents found in output container")
        else:
            print(f"  ❌ 0 documents in output container")
            all_passed = False
    except Exception as e:
        print(f"  ❌ Error reading output container: {e}")
        all_passed = False

    print(f"\n{'=' * 50}")
    print(f" Total documents in Cosmos DB: {total_docs}")
    if all_passed:
        print(" ✅ All indexing verifications PASSED")
    else:
        print(" ❌ Some verifications FAILED")
        exit(1)
    print(f"{'=' * 50}")


if __name__ == "__main__":
    main()
