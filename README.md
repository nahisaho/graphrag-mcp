# GraphRAG Cosmos DB Indexer — Azure Infrastructure

Cosmos DB をグラフストレージとして使用する Microsoft GraphRAG のインデキシング基盤を Azure 上に構築する Bicep テンプレート。

## アーキテクチャ

```
┌─────────────── Azure Resource Group ───────────────────────────────┐
│                                                                    │
│  VNet (10.0.0.0/16)                                                │
│  ├── snet-infra (10.0.0.0/23)                                      │
│  │   └── Container Apps Environment                                │
│  │       ├── GraphRAG Job (Cron: UTC 17:00 = JST 2:00)             │
│  │       └── MCP Server (Streamable HTTP, HTTPS)                   │
│  │                                                                 │
│  └── snet-services (10.0.2.0/24) — Private Endpoints               │
│      ├── Cosmos DB NoSQL (graphrag DB, 8 containers)               │
│      ├── Azure OpenAI (GPT-4o + text-embedding-3-large)            │
│      ├── AI Search (Standard, semantic + vector)                   │
│      ├── Blob Storage (input/output containers)                    │
│      ├── Key Vault (Cosmos DB connection string)                   │
│      └── Log Analytics Workspace                                   │
│                                                                    │
│  User-Assigned Managed Identity + RBAC                             │
└────────────────────────────────────────────────────────────────────┘
```

## 前提条件

- Azure CLI (`az`) + Bicep CLI
- Azure Container Registry (ACR) — 事前作成済み
- Azure サブスクリプション（Owner または Contributor + User Access Administrator）

## デプロイ手順

### 1. Docker イメージのビルドとプッシュ

```bash
az acr build \
  --registry <your-acr-name> \
  --image graphrag:latest \
  --file infra/docker/Dockerfile \
  infra/docker/
```

### 2. パラメータファイルの設定

`infra/parameters/dev.bicepparam` の `acrName` を設定:

```bicep
param acrName = 'your-acr-name'
```

### 3. デプロイ実行

```bash
# deploy.sh を使用
ACR_NAME=your-acr-name ./infra/deploy.sh dev

# または直接 az コマンド
az deployment sub create \
  --location japaneast \
  --template-file infra/main.bicep \
  --parameters infra/parameters/dev.bicepparam \
  --parameters acrName=your-acr-name
```

## パラメータ

| パラメータ | 型 | デフォルト | 説明 |
|-----------|-----|-----------|------|
| `environmentName` | string | — | 環境名 (dev/staging/prod) |
| `location` | string | `japaneast` | Azure リージョン |
| `acrName` | string | — | 既存 ACR 名 |
| `cosmosDbMaxThroughput` | int | `4000` | Autoscale 最大 RU/s |
| `openAiGptCapacity` | int | `80` | GPT-4o TPM (千単位) |
| `openAiEmbeddingCapacity` | int | `120` | Embedding TPM (千単位) |
| `graphragImage` | string | `{acr}.azurecr.io/graphrag:latest` | Docker イメージ |
| `cronSchedule` | string | `0 17 * * *` | Cron (UTC) |
| `enableMcpServer` | bool | `true` | MCP Server 有効化 |
| `graphragJobCpu` | string | `4.0` | Job CPU |
| `graphragJobMemory` | string | `8Gi` | Job メモリ |
| `enableIncrementalIndexing` | bool | `false` | 差分インデキシング |

## ファイル構成

```
infra/
├── main.bicep                    # オーケストレーター (subscription-level)
├── abbreviations.json            # リソース命名規則
├── deploy.sh                     # デプロイスクリプト
├── docker/
│   ├── Dockerfile                # GraphRAG カスタムイメージ
│   └── entrypoint.sh             # settings.yml 生成 + GraphRAG 起動
├── modules/
│   ├── networking.bicep          # VNet + Subnets
│   ├── managed-identity.bicep    # User-Assigned MI
│   ├── rbac.bicep                # Azure RBAC ロール割当
│   ├── log-analytics.bicep       # Log Analytics Workspace
│   ├── storage.bicep             # Blob Storage + PE
│   ├── cosmos-db.bicep           # Cosmos DB NoSQL + SQL RBAC + PE
│   ├── key-vault.bicep           # Key Vault + Cosmos secret + PE
│   ├── openai.bicep              # Azure OpenAI + PE
│   ├── ai-search.bicep           # AI Search + PE
│   ├── container-apps-env.bicep  # Container Apps Environment
│   ├── graphrag-job.bicep        # Container Apps Job (Cron)
│   └── mcp-server.bicep          # Container App (MCP Server)
└── parameters/
    ├── dev.bicepparam
    ├── staging.bicepparam
    └── prod.bicepparam
```

## ローカル E2E テスト（Cosmos DB エミュレーター）

Azure にデプロイせずに、Cosmos DB エミュレーターを使ったローカル E2E テストが可能です。

### 前提条件

- Docker / Docker Compose
- OpenAI API キー（`OPENAI_API_KEY` 環境変数に設定済み）

### テスト実行

```bash
# ユニットテストのみ（OpenAI 不要）
./testing/e2e/run-e2e.sh

# フル E2E（ユニットテスト + GraphRAG インデキシング + Cosmos DB 検証）
./testing/e2e/run-e2e.sh --full
```

### テスト内容

| # | テスト | 内容 |
|---|--------|------|
| 1 | settings.yml 生成 | entrypoint.sh が環境変数から正しい YAML を生成するか |
| 2 | YAML 構文検証 | model_provider:azure, output_storage.type:cosmosdb 等の構造チェック |
| 3 | DB/コンテナ作成 | エミュレーターに graphrag DB + 8 コンテナを作成できるか |
| 4 | ドキュメント CRUD | entities/cache コンテナへの Create/Read/Update/Query/Delete |

`--full` フラグ追加時:

| # | テスト | 内容 |
|---|--------|------|
| 5 | GraphRAG インデキシング | OpenAI (gpt-4o-mini + text-embedding-3-small) で全 10 ワークフロー実行 |
| 6 | Cosmos DB ドキュメント検証 | output コンテナにインデキシング結果が格納されているか |

### テスト構成

- **LLM**: OpenAI gpt-4o-mini（テスト用、本番は Azure OpenAI gpt-4o）
- **Embedding**: OpenAI text-embedding-3-small（テスト用、本番は Azure OpenAI text-embedding-3-large）
- **Vector Store**: LanceDB（ローカル、本番は Azure AI Search）
- **Graph Store**: Cosmos DB エミュレーター（ローカル、本番は Azure Cosmos DB NoSQL）

## セキュリティ

- 全リソース間通信: User-Assigned Managed Identity + Azure RBAC
- ネットワーク分離: VNet + Private Endpoints（全リソース publicNetworkAccess: Disabled）
- Cosmos DB 接続文字列: Key Vault 経由で Container Apps Secrets に注入
- Bicep テンプレート内にシークレットのリテラル値なし

## 仕様文書

- [REQ-GRMCP-001](docs/REQ-GRMCP-001.md) — 要件定義書 (v2.4 承認済み)
- [DES-GRMCP-001](docs/DES-GRMCP-001.md) — 設計書 (v2.5 承認済み)
- [PLAN-GRMCP-001](docs/PLAN-GRMCP-001.md) — 実装計画 (v2.2 承認済み)
