from __future__ import annotations

import asyncio
import json
import os
import time

from azure.storage.blob import BlobServiceClient
from mcp import ClientSession
from mcp.client.streamable_http import streamablehttp_client


AZURITE_CONNECTION_STRING = os.environ["AZURITE_CONNECTION_STRING"]
MCP_SERVER_URL = os.environ["MCP_SERVER_URL"]


def seed_blobs() -> None:
    blob_service_client = BlobServiceClient.from_connection_string(AZURITE_CONNECTION_STRING)
    container_client = blob_service_client.get_container_client("input")
    try:
        container_client.create_container()
    except Exception:
        pass

    container_client.upload_blob("docs/z-last.txt", b"z-file", overwrite=True)
    container_client.upload_blob("docs/a-first.txt", b"a-file", overwrite=True)
    container_client.upload_blob("misc/skip.txt", b"skip", overwrite=True)


def extract_files(result) -> list[dict[str, object]]:
    if isinstance(result.structuredContent, list):
        return result.structuredContent

    if isinstance(result.structuredContent, dict):
        for key in ("files", "result", "items", "data"):
            value = result.structuredContent.get(key)
            if isinstance(value, list):
                return value

    for item in result.content:
        text = getattr(item, "text", None)
        if not text:
            continue
        parsed = json.loads(text)
        if isinstance(parsed, list):
            return parsed
        if isinstance(parsed, dict):
            for key in ("files", "result", "items", "data"):
                value = parsed.get(key)
                if isinstance(value, list):
                    return value

    raise AssertionError("Unable to extract file_list payload from MCP response")


async def call_file_list() -> tuple[list[str], list[dict[str, object]]]:
    async with streamablehttp_client(MCP_SERVER_URL) as (read_stream, write_stream, _):
        async with ClientSession(read_stream, write_stream) as session:
            await session.initialize()
            tools_result = await session.list_tools()
            tool_names = [tool.name for tool in tools_result.tools]
            file_list_result = await session.call_tool("file_list", {"prefix": "docs/"})
            return tool_names, extract_files(file_list_result)


def main() -> None:
    seed_blobs()

    last_error: Exception | None = None
    for attempt in range(20):
        try:
            tool_names, files = asyncio.run(call_file_list())
            assert "file_list" in tool_names, f"file_list not exposed: {tool_names}"
            assert [file_info["name"] for file_info in files] == [
                "docs/a-first.txt",
                "docs/z-last.txt",
            ]
            assert all("size" in file_info for file_info in files)
            assert all("last_modified" in file_info for file_info in files)
            print("MCP file_list integration test passed")
            return
        except Exception as error:
            last_error = error
            time.sleep(1)

    raise last_error if last_error else RuntimeError("MCP integration test failed")


if __name__ == "__main__":
    main()