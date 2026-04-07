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
- Azure に対して `az login` 済み
- デプロイ先サブスクリプションを `az account set --subscription <subscription-id>` で選択済み
- Azure OpenAI を利用可能なリージョンと十分なクォータ
- Azure Container Registry (ACR) — 既存利用または事前作成
- Azure サブスクリプション（Owner または Contributor + User Access Administrator）

初回セットアップ時は、少なくとも以下の Resource Provider を登録してください。

```bash
az provider register --namespace Microsoft.App
az provider register --namespace Microsoft.OperationalInsights
az provider register --namespace Microsoft.DocumentDB
az provider register --namespace Microsoft.Search
az provider register --namespace Microsoft.Storage
az provider register --namespace Microsoft.KeyVault
az provider register --namespace Microsoft.CognitiveServices
az provider register --namespace Microsoft.ContainerRegistry
```

ACR を未作成の場合は、アプリ用リソースグループとは別でもよいので先に作成します。

```bash
az group create --name <acr-resource-group> --location japaneast

az acr create \
  --name <your-acr-name> \
  --resource-group <acr-resource-group> \
  --location japaneast \
  --sku Basic
```

## デプロイ手順

### 1. ACR 情報の確認

```bash
az acr show --name <your-acr-name> --query "{id:id,loginServer:loginServer}" --output table
```

`deploy.sh` は ACR 名から `acrResourceId` を自動解決し、Managed Identity に `AcrPull` を割り当てます。

### 2. Docker イメージのビルドとプッシュ

```bash
az acr build \
  --registry <your-acr-name> \
  --image graphrag:latest \
  --file infra/docker/Dockerfile \
  infra/docker/
```

### 3. パラメータファイルの設定

`infra/parameters/dev.bicepparam` の `acrName` を設定:

```bicep
param acrName = 'your-acr-name'
```

### 4. デプロイ実行

```bash
# deploy.sh を使用
ACR_NAME=your-acr-name ./infra/deploy.sh dev

# または直接 az コマンド
ACR_RESOURCE_ID=$(az acr show --name your-acr-name --query id --output tsv)

az deployment sub create \
  --location japaneast \
  --template-file infra/main.bicep \
  --parameters infra/parameters/dev.bicepparam \
  --parameters acrName=your-acr-name \
  --parameters acrResourceId="$ACR_RESOURCE_ID"
```

### 5. デプロイ後の確認

簡易確認は以下で実行できます。

```bash
chmod +x infra/verify-deployment.sh
ACR_NAME=your-acr-name ./infra/verify-deployment.sh
```

`DEPLOYMENT_NAME` を変更した場合は `DEPLOYMENT_NAME=<name>` を付けて実行してください。

スクリプトを使わずに個別確認する場合は次のコマンドを使用します。

```bash
RG_NAME=$(az deployment sub show \
  --name main \
  --query properties.outputs.resourceGroupName.value \
  --output tsv)

MCP_URL=$(az deployment sub show \
  --name main \
  --query properties.outputs.mcpServerUrl.value \
  --output tsv)

az resource list --resource-group "$RG_NAME" --output table
az containerapp list --resource-group "$RG_NAME" --output table
az containerapp job list --resource-group "$RG_NAME" --output table
az containerapp show --resource-group "$RG_NAME" --name $(az containerapp list --resource-group "$RG_NAME" --query "[0].name" --output tsv) --query properties.configuration.ingress.fqdn --output tsv
az storage container list --account-name $(az storage account list --resource-group "$RG_NAME" --query "[0].name" --output tsv) --auth-mode login --output table

echo "$MCP_URL/mcp"
```

確認ポイント:

- Container App が FQDN を持ち、`/mcp` エンドポイントに到達可能であること
- Container Apps Job が作成済みであること
- Storage Account に `input` と `output` コンテナーが存在すること
- 初回デプロイ後、Managed Identity に ACR の `AcrPull` ロールが付与されていること

## パラメータ

| パラメータ | 型 | デフォルト | 説明 |
|-----------|-----|-----------|------|
| `environmentName` | string | — | 環境名 (dev/staging/prod) |
| `location` | string | `japaneast` | Azure リージョン |
| `acrName` | string | — | 既存 ACR 名 |
| `acrResourceId` | string | — | 既存 ACR の Resource ID |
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

## MCP サーバー仕様

MCP サーバーは Streamable HTTP で公開され、Container Apps 上では HTTPS、ローカル確認では Docker Compose 上の HTTP を使用します。

### MCP ツール

| ツール名 | 入力 | 説明 |
|----------|------|------|
| `local_search` | `query: string` | GraphRAG の local search を実行 |
| `global_search` | `query: string` | GraphRAG の global search を実行 |
| `drift_search` | `query: string` | GraphRAG の drift search を実行 |
| `basic_search` | `query: string` | GraphRAG の basic search を実行 |
| `file_upload` | `filename: string, content: string` | Blob Storage input コンテナーへ UTF-8 テキストをアップロード |
| `file_delete` | `filename: string` | Blob Storage input コンテナーからファイルを削除 |
| `file_list` | `prefix: string (optional)` | Blob Storage input コンテナー内のファイル一覧を取得 |

### `file_list` の仕様

- 対象: Blob Storage の `input` コンテナー
- フィルター: `prefix` 指定時は一致パスのみ対象
- 返却項目: `name`, `size`, `last_modified`
- 並び順: ファイル名昇順
- 一致なし: 空配列

### 関連実装

- MCP サーバー本体: [infra/docker/mcp_server/server.py](infra/docker/mcp_server/server.py)
- Blob 操作: [infra/docker/mcp_server/blob_tools.py](infra/docker/mcp_server/blob_tools.py)
- Container Apps 定義: [infra/modules/mcp-server.bicep](infra/modules/mcp-server.bicep)

## MCP ローカル確認手順

MCP のローカル確認では Azurite を Blob Storage 代替として使い、`file_list` の実疎通を確認します。

### 前提条件

- Docker / Docker Compose

### 起動

```bash
docker compose -f docker-compose.e2e.yml up -d azurite mcp-server
docker compose -f docker-compose.e2e.yml ps
```

`mcp-server` は `http://localhost:8000/mcp` を Streamable HTTP エンドポイントとして起動します。

### 統合テスト実行

```bash
docker compose -f docker-compose.e2e.yml run --rm mcp-integration-test
```

この統合テストは以下を確認します。

- Azurite の `input` コンテナーへテストファイルを投入
- MCP クライアントから `file_list(prefix="docs/")` を呼び出し
- `name`, `size`, `last_modified` を含む結果が名前順で返ることを検証

### 停止

```bash
docker compose -f docker-compose.e2e.yml down -v
```

## 電子証明書の設定

本構成では、証明書の扱いが本番系とローカル検証系で異なります。

### MCP Server の HTTPS 証明書

- Azure Container Apps 上の MCP Server は、標準の ingress を使って HTTPS で公開します
- 既定の FQDN を利用する場合、TLS 終端は Azure Container Apps 側で処理されます
- カスタムドメインを使う場合は、Container Apps 側に証明書をバインドする追加設定が必要です
- 本リポジトリの Bicep は MCP Server のアプリ公開までを対象とし、カスタムドメイン証明書の登録までは自動化していません

### ローカル MCP 確認時の証明書

- ローカル確認用の `mcp-server` サービスは `http://localhost:8000/mcp` で起動します
- ローカル確認では HTTPS やローカル証明書を使わず、HTTP で MCP のツール疎通のみを確認します
- Blob Storage 代替の Azurite も HTTP で起動します

### Cosmos DB Emulator の自己署名証明書

- Cosmos DB Emulator は自己署名証明書を使用します
- E2E テストでは Azure Cosmos SDK の通常検証では接続に失敗するため、GraphRAG 実行時のみ SSL 検証を無効化しています
- この無効化は [testing/e2e/entrypoint-test.sh](testing/e2e/entrypoint-test.sh) 内のラッパースクリプトで行っており、本番構成には適用しません
- 本番の Azure Cosmos DB では自己署名証明書は使用しないため、この回避設定は不要です

### 運用上の注意

- 本番では TLS 検証無効化を使用しないこと
- カスタムドメインを MCP Server に割り当てる場合は、Container Apps の証明書登録とドメイン検証を別途実施すること
- ローカル E2E の SSL 回避設定はテスト専用であり、アプリケーション本番イメージへ持ち込まないこと

## セキュリティ

- 全リソース間通信: User-Assigned Managed Identity + Azure RBAC
- ネットワーク分離: VNet + Private Endpoints（全リソース publicNetworkAccess: Disabled）
- Cosmos DB 接続文字列: Key Vault 経由で Container Apps Secrets に注入
- Bicep テンプレート内にシークレットのリテラル値なし

## 仕様文書

- [REQ-GRMCP-001](docs/REQ-GRMCP-001.md) — 要件定義書 (v2.4 承認済み)
- [DES-GRMCP-001](docs/DES-GRMCP-001.md) — 設計書 (v2.5 承認済み)
- [PLAN-GRMCP-001](docs/PLAN-GRMCP-001.md) — 実装計画 (v2.2 承認済み)

### MCP 関連仕様

- [docs/REQ-GRMCP-001.md](docs/REQ-GRMCP-001.md) — REQ-GRMCP-012, REQ-GRMCP-016
- [docs/DES-GRMCP-001.md](docs/DES-GRMCP-001.md) — §3.4 MCP Server
- [docs/PLAN-GRMCP-001.md](docs/PLAN-GRMCP-001.md) — T-13, T-13a
