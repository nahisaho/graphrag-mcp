# DES-GRMCP-001: GraphRAG Cosmos DB Indexer Installer 設計書

| 項目 | 値 |
|------|-----|
| **文書ID** | DES-GRMCP-001 |
| **バージョン** | 2.5 |
| **作成日** | 2026-04-07 |
| **更新日** | 2026-04-07 |
| **ステータス** | 承認済み |
| **対応要件** | REQ-GRMCP v2.4 |

## 1. Bicep モジュール構成

```
infra/
├── main.bicep                    # オーケストレーター
├── abbreviations.json            # 命名規則
├── docker/
│   ├── Dockerfile                # GraphRAG カスタムイメージ
│   └── entrypoint.sh             # settings.yml 生成 + GraphRAG 起動
├── modules/
│   ├── key-vault.bicep           # Key Vault + Secrets 参照
│   ├── networking.bicep          # VNet + Subnets
│   ├── managed-identity.bicep    # User-Assigned MI + Role Assignments
│   ├── log-analytics.bicep       # Log Analytics Workspace
│   ├── storage.bicep             # Blob Storage (入力ドキュメント)
│   ├── cosmos-db.bicep           # Cosmos DB NoSQL (グラフインデックス)
│   ├── openai.bicep              # Azure OpenAI (GPT-4o + Embedding)
│   ├── ai-search.bicep           # AI Search (ベクトル検索)
│   ├── container-apps-env.bicep  # Container Apps Environment
│   ├── graphrag-job.bicep        # Container Apps Job (夜間バッチ)
│   └── mcp-server.bicep          # Container App (MCP Server)
└── parameters/
    ├── dev.bicepparam             # Dev 環境パラメータ
    ├── staging.bicepparam         # Staging 環境パラメータ
    └── prod.bicepparam            # Prod 環境パラメータ
```

## 2. C4 Container Diagram

```
┌──────────────────────────────────────────────────────────────────────┐
│                      Azure Resource Group                           │
│                                                                      │
│  ┌──────────── VNet (10.0.0.0/16) ────────────────────────────────┐  │
│  │                                                                │  │
│  │  Subnet: snet-infra (10.0.0.0/23)                              │  │
│  │  ┌──────────────────────────────────────────────────────────┐  │  │
│  │  │           Container Apps Environment                     │  │  │
│  │  │                                                          │  │  │
│  │  │  ┌───────────────────┐    ┌───────────────────────────┐  │  │  │
│  │  │  │ GraphRAG Job      │    │ MCP Server (Container     │  │  │  │
│  │  │  │ (Cron: 設定可能)  │    │  App, always-on)          │  │  │  │
│  │  │  │                   │    │  Streamable HTTP (HTTPS)  │  │  │  │
│  │  │  │ graphrag index    │    │  Tools:                   │  │  │  │
│  │  │  │  --root /workspace│    │  - local_search           │  │  │  │
│  │  │  │                   │    │  - global_search          │  │  │  │
│  │  │  │                   │    │  - drift_search           │  │  │  │
│  │  │  │                   │    │  - basic_search           │  │  │  │
│  │  │  │                   │    │  - file_upload            │  │  │  │
│  │  │  │                   │    │  - file_delete            │  │  │  │
│  │  │  │                   │    │  - file_list              │  │  │  │
│  │  │  └───────┬───────────┘    └─────────┬─────────────────┘  │  │  │
│  │  │          │                           │                    │  │  │
│  │  └──────────┼───────────────────────────┼────────────────────┘  │  │
│  │             │                           │                       │  │
│  │  Subnet: snet-services (10.0.2.0/24)    │                       │  │
│  │  ┌─────────┼───────────────────────────┼─────────────────────┐  │  │
│  │  │         ▼                           ▼                     │  │  │
│  │  │  ┌────────────┐  ┌──────────┐  ┌───────────────────┐     │  │  │
│  │  │  │ Cosmos DB   │  │AI Search │  │ Azure OpenAI      │     │  │  │
│  │  │  │ (NoSQL)     │  │(Vector)  │  │ • GPT-4o          │     │  │  │
│  │  │  │ DB: graphrag│  │ §3.5 参照│  │ • text-embed-3-lg │     │  │  │
│  │  │  │ §8 参照     │  └──────────┘  └───────────────────┘     │  │  │
│  │  │  └────────────┘                                            │  │  │
│  │  │                                                           │  │  │
│  │  │  ┌────────────┐  ┌───────────────────┐  ┌──────────────┐  │  │  │
│  │  │  │ Blob       │  │ Log Analytics     │  │ Key Vault    │  │  │  │
│  │  │  │ Storage    │  │ Workspace         │  │ cosmos-conn  │  │  │  │
│  │  │  │ • input/   │  └───────────────────┘  │ string secret│  │  │  │
│  │  │  │ • output/  │                         └──────────────┘  │  │  │
│  │  │  └────────────┘                                            │  │  │
│  │  └───────────────────────────────────────────────────────────┘  │  │
│  └────────────────────────────────────────────────────────────────┘  │
│                                                                      │
│  ┌───────────────────────────────────────────────┐                   │
│  │ User-Assigned Managed Identity                │                   │
│  │  Roles:                                       │                   │
│  │  • Cosmos DB SQL Role (§3.9 参照)             │                   │
│  │  • Key Vault Secrets User                     │                   │
│  │  • Storage Blob Data Contributor              │                   │
│  │  • Cognitive Services OpenAI User             │                   │
│  │  • Search Index Data Contributor              │                   │
│  │  • Search Service Contributor                 │                   │
│  └───────────────────────────────────────────────┘                   │
└──────────────────────────────────────────────────────────────────────┘
```

## 3. モジュール設計詳細

### 3.1 Cosmos DB (`cosmos-db.bicep`)

| 項目 | 値 | 対応要件 |
|------|-----|---------|
| API | NoSQL | REQ-GRMCP-002 |
| Consistency | Session | - |
| Database | `graphrag` | - |
| Containers | §8 参照（output 6 コンテナ + cache 1 コンテナ） | REQ-GRMCP-002, REQ-GRMCP-014 |
| Throughput | Autoscale 400–4000 RU/s (DB レベル) | - |
| Backup | Continuous (7 日) | - |
| Private Endpoint | VNet 統合 | REQ-GRMCP-011 |

### 3.2 Azure OpenAI (`openai.bicep`)

| 項目 | 値 | 対応要件 |
|------|-----|---------|
| Models | `gpt-4o` (chat/extraction), `text-embedding-3-large` (embedding) | REQ-GRMCP-003 |
| Capacity | gpt-4o: 80K TPM, embedding: 120K TPM | - |
| Private Endpoint | VNet 統合 | REQ-GRMCP-011 |

### 3.3 Container Apps Job (`graphrag-job.bicep`)

| 項目 | 値 | 対応要件 |
|------|-----|---------|
| Type | Scheduled (Cron) | REQ-GRMCP-006 |
| Schedule | パラメータ `cronSchedule` で設定。Cron は UTC 評価（デフォルト: `0 17 * * *` = JST 2:00 相当） | REQ-GRMCP-006 |
| Image | パラメータ `graphragImage` で設定（デフォルト: ACR にビルド済みのカスタムイメージ。§3.10 参照） | REQ-GRMCP-004 |
| Working Root | GraphRAG プロジェクトルートは `/workspace` を使用 | REQ-GRMCP-013 |
| Startup Command | コンテナ起動時に `/workspace/settings.yml` を生成後、`graphrag index --root /workspace` を実行 | REQ-GRMCP-013 |
| Command | `graphrag index --root /workspace` | - |
| CPU/Memory | 4 vCPU / 8 Gi | - |
| Timeout | 7200s (2h) | - |
| Retry | 1 | - |
| Environment Variables | `AZURE_CLIENT_ID`(MI 識別), `COSMOS_CONNECTION_STRING`(Secret 参照), `AZURE_OPENAI_ENDPOINT`, `AZURE_OPENAI_GPT_DEPLOYMENT`, `AZURE_OPENAI_EMBEDDING_DEPLOYMENT`, `AZURE_STORAGE_ACCOUNT_URL`, `AI_SEARCH_ENDPOINT` | REQ-GRMCP-008 |

### 3.4 MCP Server (`mcp-server.bicep`)

| 項目 | 値 | 対応要件 |
|------|-----|---------|
| Type | Container App (always-on) | REQ-GRMCP-012 |
| Transport | Streamable HTTP（MCP 仕様 2025-06-18 準拠） | REQ-GRMCP-012 |
| Ingress | HTTPS (port 443), external | REQ-GRMCP-012 |
| Min/Max replicas | 1/3 | - |
| Tools | `local_search`, `global_search`, `drift_search`, `basic_search`, `file_upload`, `file_delete`, `file_list` | REQ-GRMCP-012, REQ-GRMCP-016 |
| `file_list` behavior | Azure Blob Storage `input` コンテナを列挙し、`prefix` 指定時は一致パスのみ返却する。レスポンスは `name`, `size`, `last_modified` を含み、ファイル名昇順、未一致時は空配列 | REQ-GRMCP-016 |
| Environment Variables | `AZURE_CLIENT_ID`(MI 識別), `COSMOS_CONNECTION_STRING`(Secret 参照), `AZURE_OPENAI_ENDPOINT`, `AZURE_OPENAI_GPT_DEPLOYMENT`, `AZURE_OPENAI_EMBEDDING_DEPLOYMENT`, `AZURE_STORAGE_ACCOUNT_URL`, `AI_SEARCH_ENDPOINT` | REQ-GRMCP-008 |
| Conditional | `enableMcpServer` パラメータで有効/無効 | REQ-GRMCP-012 |

### 3.5 AI Search (`ai-search.bicep`)

| 項目 | 値 | 対応要件 |
|------|-----|---------|
| SKU | Standard | REQ-GRMCP-007 |
| Semantic | Enabled | - |
| Vector | HNSW, 3072 dimensions (text-embedding-3-large) | - |
| Indexes | `text_unit_text`, `entity_description`, `community_full_content` | REQ-GRMCP-007 |
| Private Endpoint | VNet 統合 | REQ-GRMCP-011 |

### 3.6 Networking (`networking.bicep`)

| Subnet | CIDR | 用途 | 対応要件 |
|--------|------|------|---------|
| `snet-infra` | 10.0.0.0/23 | Container Apps Environment | REQ-GRMCP-011 |
| `snet-services` | 10.0.2.0/24 | Private Endpoints | REQ-GRMCP-011 |

### 3.7 Storage (`storage.bicep`)

| 項目 | 値 | 対応要件 |
|------|-----|---------|
| Kind | StorageV2 | REQ-GRMCP-005 |
| SKU | Standard_LRS | - |
| Containers | `input` (ドキュメント格納), `output` (結果出力) | - |
| Private Endpoint | VNet 統合 | REQ-GRMCP-011 |

### 3.8 Key Vault (`key-vault.bicep`)

| 項目 | 値 | 対応要件 |
|------|-----|---------|
| Purpose | Cosmos DB 接続文字列の安全な保管と Container Apps からの Key Vault 参照 | REQ-GRMCP-009 |
| Secret | `cosmos-connection-string` | REQ-GRMCP-009 |
| Access Model | User-Assigned Managed Identity + Key Vault Secrets User | REQ-GRMCP-008 |
| Network | Private Endpoint + VNet 統合 | REQ-GRMCP-011 |

### 3.9 RBAC Role Assignments (`managed-identity.bicep`)

**Azure RBAC ロール**（`Microsoft.Authorization/roleAssignments` で割り当て）:

| ロール | ロール定義 ID | 対象リソース | 対応要件 |
|--------|--------------|-------------|--------|
| Key Vault Secrets User | `4633458b-17de-408a-b874-0445c86b69e6` | Key Vault | REQ-GRMCP-008 |
| Storage Blob Data Contributor | `ba92f5b4-2d11-453d-a403-e96b0029c9fe` | Storage Account | REQ-GRMCP-008 |
| Cognitive Services OpenAI User | `5e0bd9bd-7b93-4f28-af87-19fc36ad61bd` | OpenAI Account | REQ-GRMCP-008 |
| Search Index Data Contributor | `8ebe5a00-799e-43f5-93ac-243d3dce84a7` | AI Search | REQ-GRMCP-008 |
| Search Service Contributor | `7ca78c08-252a-4471-8644-bb5ff32d4ba0` | AI Search | REQ-GRMCP-008 |

**Cosmos DB SQL RBAC**（`Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments` で割り当て）:

| ロール | ロール定義 ID | 対象リソース | 対応要件 |
|--------|--------------|-------------|--------|
| Cosmos DB Built-in Data Contributor | `00000000-0000-0000-0000-000000000002` | Cosmos DB Account | REQ-GRMCP-008 |

> **注**: Cosmos DB のデータプレーン RBAC は Azure RBAC とは別のシステム。Bicep では `sqlRoleAssignments` リソースを使用する。

### 3.10 Docker イメージ（`infra/docker/Dockerfile`）

GraphRAG は公式 Docker イメージを発行していない（PyPI パッケージのみ）。カスタム Dockerfile を用意する:

```dockerfile
FROM python:3.12-slim
WORKDIR /workspace
RUN pip install --no-cache-dir graphrag
COPY entrypoint.sh /workspace/entrypoint.sh
RUN chmod +x /workspace/entrypoint.sh
ENTRYPOINT ["/workspace/entrypoint.sh"]
```

`entrypoint.sh` は settings.yml を環境変数から生成した後、`graphrag index --root /workspace` を実行する。

| 項目 | 値 | 対応要件 |
|------|-----|----------|
| ベースイメージ | `python:3.12-slim` | REQ-GRMCP-004 |
| 補助ファイル | `infra/docker/entrypoint.sh` を同梱 | REQ-GRMCP-013 |
| ビルド方式 | デプロイ前に `az acr build` で ACR にプッシュ | REQ-GRMCP-004 |
| イメージタグ | `graphragImage` パラメータで指定 | REQ-GRMCP-010 |

> **注**: ACR（Azure Container Registry）はインフラ Bicep のスコープ外。デプロイ手順で事前ビルドとして記述する。

## 4. パラメータ定義

| パラメータ | 型 | 必須 | デフォルト | 説明 |
|-----------|-----|------|-----------|------|
| `environmentName` | string | Yes | - | 環境名 (dev/staging/prod) |
| `location` | string | Yes | `japaneast` | Azure リージョン |
| `acrName` | string | Yes | - | 既存 Azure Container Registry 名 |
| `cosmosDbMaxThroughput` | int | No | `4000` | Autoscale 最大 RU/s |
| `openAiGptCapacity` | int | No | `80` | GPT-4o TPM (千単位) |
| `openAiEmbeddingCapacity` | int | No | `120` | Embedding TPM (千単位) |
| `graphragImage` | string | No | `${acrName}.azurecr.io/graphrag:latest` | GraphRAG Docker イメージ（ACR にプッシュ済みのカスタムイメージ） |
| `cronSchedule` | string | No | `0 17 * * *` | Cron 式（UTC 評価。既定値は JST 2:00 相当） |
| `enableMcpServer` | bool | No | `true` | MCP Server 有効化フラグ |
| `graphragJobCpu` | string | No | `4.0` | Job CPU |
| `graphragJobMemory` | string | No | `8Gi` | Job メモリ |
| `enableIncrementalIndexing` | bool | No | `false` | 差分インデキシング有効化フラグ (REQ-GRMCP-015) |

## 5. デプロイコマンド

```bash
# Step 1: Docker イメージを ACR にビルド（初回またはイメージ更新時）
az acr build \
  --registry <acrName> \
  --image graphrag:latest \
  --file infra/docker/Dockerfile \
  infra/docker/

# Step 2: Dev 環境デプロイ
az deployment sub create \
  --location japaneast \
  --template-file infra/main.bicep \
  --parameters infra/parameters/dev.bicepparam

# Production 環境
az deployment sub create \
  --location japaneast \
  --template-file infra/main.bicep \
  --parameters infra/parameters/prod.bicepparam
```

## 6. セキュリティ設計

- **認証**: 全サービス間通信は User-Assigned Managed Identity を使用（REQ-GRMCP-008）
- **シークレット**: テンプレート内にハードコードなし（REQ-GRMCP-009）
- **ネットワーク**: VNet + Private Endpoint による分離（REQ-GRMCP-011）
- **データ暗号化**: Azure 既定のサービスサイド暗号化
- **アクセス制御**: RBAC による最小権限原則

## 7. settings.yml 自動生成設計（REQ-GRMCP-013）

Container Apps Job の起動スクリプトで以下を実行:

1. 環境変数から Cosmos DB / OpenAI / AI Search / Blob Storage の接続情報を取得
2. テンプレートから `settings.yml` を生成し `/workspace/settings.yml` へ配置
3. GraphRAG の `output.type`, `input.storage.type`, `cache.storage.type`, `vector_store.type` を正しく設定

```yaml
# 生成される settings.yml の構造（抜粋）
completion_models:
  default_completion_model:
    model_provider: azure
    model: gpt-4o
    deployment_name: ${AZURE_OPENAI_GPT_DEPLOYMENT}
    api_base: ${AZURE_OPENAI_ENDPOINT}
    api_version: "2024-12-01-preview"
    auth_method: azure_managed_identity

embedding_models:
  default_embedding_model:
    model_provider: azure
    model: text-embedding-3-large
    deployment_name: ${AZURE_OPENAI_EMBEDDING_DEPLOYMENT}
    api_base: ${AZURE_OPENAI_ENDPOINT}
    api_version: "2024-12-01-preview"
    auth_method: azure_managed_identity

input:
  storage:
    type: blob
    account_url: ${AZURE_STORAGE_ACCOUNT_URL}
    container_name: input

output:
  type: cosmosdb
  connection_string: ${COSMOS_CONNECTION_STRING}
  database_name: graphrag

cache:
  type: json
  storage:
    type: cosmosdb
    connection_string: ${COSMOS_CONNECTION_STRING}
    database_name: graphrag

vector_store:
  type: azure_ai_search
  url: ${AI_SEARCH_ENDPOINT}
  audience: https://search.azure.com
  index_schema:
    text_unit_text:
      index_name: text-unit-text
      vector_size: 3072
    entity_description:
      index_name: entity-description
      vector_size: 3072
    community_full_content:
      index_name: community-full-content
      vector_size: 3072
```

### 7.1 Cosmos DB 接続方式（REQ-GRMCP-008, REQ-GRMCP-009 準拠）

GraphRAG の Cosmos DB ストレージ型は接続文字列を要求するため、以下の方式でテンプレートへのシークレット埋め込みを回避する:

1. Cosmos DB のプライマリキーを **Key Vault** に格納（Bicep でプロビジョニング時に自動設定）
2. Container Apps Job の Secrets で **Key Vault 参照** を定義
3. 起動スクリプトが環境変数 `${COSMOS_CONNECTION_STRING}` として受け取り settings.yml に注入
4. **Bicep テンプレート内にシークレットのリテラル値は一切含まない**

> **注**: Azure OpenAI / AI Search / Storage は Managed Identity を使用する。Cosmos DB は GraphRAG 側の設定制約により接続文字列を Key Vault 経由で注入する。

### 7.2 差分インデキシング設定（REQ-GRMCP-015）

`enableIncrementalIndexing=true` の場合、settings.yml に以下を追加:

```yaml
update_output_storage:
  type: cosmosdb
  connection_string: ${COSMOS_CONNECTION_STRING}
  database_name: graphrag
```

## 8. GraphRAG 出力テーブル（REQ-GRMCP-002）

Cosmos DB `graphrag` データベース内のコンテナ（GraphRAG v3 公式準拠）:

| コンテナ名 | PK | 説明 |
|-----------|-----|------|
| `entities` | /id | LM が検出した全エンティティ |
| `relationships` | /id | エンティティ間リレーション |
| `communities` | /id | Leiden コミュニティ階層 |
| `community_reports` | /id | コミュニティサマリレポート |
| `documents` | /id | インポート済みドキュメント |
| `text_units` | /id | テキストチャンク |
| `covariates` | /id | claims 抽出が有効な場合のみ作成されるオプション出力 |
| `cache` | /id | LLM 結果キャッシュ |
