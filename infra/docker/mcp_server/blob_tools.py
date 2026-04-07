from __future__ import annotations

from datetime import datetime
from typing import Any

from azure.core.exceptions import ResourceNotFoundError
from azure.identity import DefaultAzureCredential
from azure.storage.blob import BlobServiceClient


def build_default_credential(client_id: str | None) -> DefaultAzureCredential:
    if client_id:
        return DefaultAzureCredential(managed_identity_client_id=client_id)
    return DefaultAzureCredential()


class BlobFileService:
    def __init__(
        self,
        *,
        account_url: str | None,
        container_name: str,
        client_id: str | None = None,
        connection_string: str | None = None,
        blob_service_client: BlobServiceClient | None = None,
    ) -> None:
        self._account_url = account_url
        self._container_name = container_name
        self._client_id = client_id
        self._connection_string = connection_string
        self._blob_service_client = blob_service_client

    @property
    def container_name(self) -> str:
        return self._container_name

    def list_files(self, prefix: str | None = None) -> list[dict[str, Any]]:
        container_client = self._get_container_client()
        blobs = list(container_client.list_blobs(name_starts_with=prefix or None))
        files = [self._serialize_blob(blob) for blob in blobs]
        return sorted(files, key=lambda file_info: file_info["name"])

    def upload_text(self, filename: str, content: str) -> dict[str, Any]:
        payload = content.encode("utf-8")
        container_client = self._get_container_client()
        container_client.upload_blob(name=filename, data=payload, overwrite=True)
        return {
            "filename": filename,
            "size": len(payload),
            "container": self._container_name,
            "status": "uploaded",
        }

    def delete_file(self, filename: str) -> dict[str, Any]:
        blob_client = self._get_container_client().get_blob_client(filename)
        try:
            blob_client.delete_blob(delete_snapshots="include")
            deleted = True
        except ResourceNotFoundError:
            deleted = False

        return {
            "filename": filename,
            "container": self._container_name,
            "deleted": deleted,
        }

    def _get_container_client(self):
        blob_service_client = self._blob_service_client
        if blob_service_client is None:
            if self._connection_string:
                blob_service_client = BlobServiceClient.from_connection_string(
                    self._connection_string,
                )
            else:
                if not self._account_url:
                    raise ValueError("account_url is required when connection_string is not provided")

                credential = build_default_credential(self._client_id)
                blob_service_client = BlobServiceClient(
                    account_url=self._account_url,
                    credential=credential,
                )
            self._blob_service_client = blob_service_client

        return blob_service_client.get_container_client(self._container_name)

    @staticmethod
    def _serialize_blob(blob: Any) -> dict[str, Any]:
        last_modified = getattr(blob, "last_modified", None)
        if isinstance(last_modified, datetime):
            last_modified_value = last_modified.isoformat()
        else:
            last_modified_value = None

        return {
            "name": getattr(blob, "name", ""),
            "size": getattr(blob, "size", 0),
            "last_modified": last_modified_value,
        }