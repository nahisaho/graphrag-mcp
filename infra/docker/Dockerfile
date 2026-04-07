FROM python:3.12-slim
WORKDIR /workspace
RUN pip install --no-cache-dir azure-identity azure-storage-blob graphrag mcp
COPY entrypoint.sh /workspace/entrypoint.sh
COPY mcp_server /workspace/mcp_server
RUN chmod +x /workspace/entrypoint.sh
ENTRYPOINT ["/workspace/entrypoint.sh"]
