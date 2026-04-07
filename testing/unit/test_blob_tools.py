from __future__ import annotations

import sys
import unittest
from datetime import datetime, timezone
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock


PROJECT_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT_ROOT / "infra" / "docker"))

from mcp_server.blob_tools import BlobFileService  # noqa: E402


class BlobFileServiceTest(unittest.TestCase):
    def test_list_files_sorts_and_serializes_results(self) -> None:
        blob_service_client = Mock()
        container_client = Mock()
        blob_service_client.get_container_client.return_value = container_client
        container_client.list_blobs.return_value = [
            SimpleNamespace(
                name="z-last.txt",
                size=30,
                last_modified=datetime(2026, 4, 7, 12, 0, tzinfo=timezone.utc),
            ),
            SimpleNamespace(
                name="a-first.txt",
                size=10,
                last_modified=datetime(2026, 4, 7, 10, 30, tzinfo=timezone.utc),
            ),
        ]

        service = BlobFileService(
            account_url="https://example.blob.core.windows.net",
            container_name="input",
            blob_service_client=blob_service_client,
        )

        files = service.list_files(prefix="docs/")

        container_client.list_blobs.assert_called_once_with(name_starts_with="docs/")
        self.assertEqual([file_info["name"] for file_info in files], ["a-first.txt", "z-last.txt"])
        self.assertEqual(files[0]["size"], 10)
        self.assertEqual(files[0]["last_modified"], "2026-04-07T10:30:00+00:00")

    def test_delete_file_reports_missing_blob(self) -> None:
        blob_service_client = Mock()
        container_client = Mock()
        blob_client = Mock()
        blob_service_client.get_container_client.return_value = container_client
        container_client.get_blob_client.return_value = blob_client

        from azure.core.exceptions import ResourceNotFoundError

        blob_client.delete_blob.side_effect = ResourceNotFoundError("missing")

        service = BlobFileService(
            account_url="https://example.blob.core.windows.net",
            container_name="input",
            blob_service_client=blob_service_client,
        )

        result = service.delete_file("missing.txt")

        self.assertEqual(
            result,
            {
                "filename": "missing.txt",
                "container": "input",
                "deleted": False,
            },
        )

    def test_upload_text_overwrites_existing_file(self) -> None:
        blob_service_client = Mock()
        container_client = Mock()
        blob_service_client.get_container_client.return_value = container_client

        service = BlobFileService(
            account_url="https://example.blob.core.windows.net",
            container_name="input",
            blob_service_client=blob_service_client,
        )

        result = service.upload_text("notes/doc.txt", "hello")

        container_client.upload_blob.assert_called_once_with(
            name="notes/doc.txt",
            data=b"hello",
            overwrite=True,
        )
        self.assertEqual(result["size"], 5)
        self.assertEqual(result["status"], "uploaded")


if __name__ == "__main__":
    unittest.main()