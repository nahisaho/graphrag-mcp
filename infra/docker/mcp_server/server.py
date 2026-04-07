from __future__ import annotations

import os
import subprocess
from functools import lru_cache

from mcp.server.fastmcp import FastMCP

from mcp_server.blob_tools import BlobFileService


SERVER_HOST = os.getenv("MCP_SERVER_HOST", "0.0.0.0")
SERVER_PORT = int(os.getenv("MCP_SERVER_PORT", "443"))
STREAMABLE_HTTP_PATH = os.getenv("MCP_STREAMABLE_HTTP_PATH", "/mcp")
PROJECT_ROOT = os.getenv("GRAPHRAG_PROJECT_ROOT", "/workspace")
INPUT_CONTAINER_NAME = os.getenv("AZURE_STORAGE_INPUT_CONTAINER_NAME", "input")

mcp = FastMCP(
    name="graphrag-mcp",
    instructions="GraphRAG query and file management MCP server.",
    host=SERVER_HOST,
    port=SERVER_PORT,
    mount_path="/",
    streamable_http_path=STREAMABLE_HTTP_PATH,
)


@lru_cache(maxsize=1)
def get_blob_file_service() -> BlobFileService:
    account_url = os.getenv("AZURE_STORAGE_ACCOUNT_URL")
    connection_string = os.getenv("AZURE_STORAGE_CONNECTION_STRING")
    client_id = os.getenv("AZURE_CLIENT_ID")
    return BlobFileService(
        account_url=account_url,
        container_name=INPUT_CONTAINER_NAME,
        client_id=client_id,
        connection_string=connection_string,
    )


def run_graphrag_query(method: str, query: str) -> dict[str, str]:
    command = [
        "graphrag",
        "query",
        "--root",
        PROJECT_ROOT,
        "--method",
        method,
        "--no-streaming",
        query,
    ]

    data_dir = os.getenv("GRAPHRAG_QUERY_DATA_DIR")
    if data_dir:
        command[2:2] = ["--data", data_dir]

    completed = subprocess.run(command, capture_output=True, text=True, check=False)
    if completed.returncode != 0:
        detail = completed.stderr.strip() or completed.stdout.strip() or "graphrag query failed"
        raise RuntimeError(detail)

    return {
        "method": method,
        "query": query,
        "response": completed.stdout.strip(),
    }


@mcp.tool()
def local_search(query: str) -> dict[str, str]:
    """Run GraphRAG local search."""
    return run_graphrag_query("local", query)


@mcp.tool()
def global_search(query: str) -> dict[str, str]:
    """Run GraphRAG global search."""
    return run_graphrag_query("global", query)


@mcp.tool()
def drift_search(query: str) -> dict[str, str]:
    """Run GraphRAG drift search."""
    return run_graphrag_query("drift", query)


@mcp.tool()
def basic_search(query: str) -> dict[str, str]:
    """Run GraphRAG basic search."""
    return run_graphrag_query("basic", query)


@mcp.tool()
def file_upload(filename: str, content: str) -> dict[str, object]:
    """Upload a UTF-8 text document to the GraphRAG input container."""
    return get_blob_file_service().upload_text(filename, content)


@mcp.tool()
def file_delete(filename: str) -> dict[str, object]:
    """Delete a document from the GraphRAG input container."""
    return get_blob_file_service().delete_file(filename)


@mcp.tool()
def file_list(prefix: str = "") -> list[dict[str, object]]:
    """List files from the GraphRAG input container."""
    return get_blob_file_service().list_files(prefix=prefix or None)


if __name__ == "__main__":
    mcp.run(transport="streamable-http")