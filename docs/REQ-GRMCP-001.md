# REQ-GRMCP: GraphRAG Cosmos DB Indexer Installer 要件定義書

| 項目 | 値 |
|------|-----|
| **文書ID** | REQ-GRMCP |
| **バージョン** | 2.4 |
| **作成日** | 2026-04-07 |
| **更新日** | 2026-04-07 |
| **ステータス** | 承認済み |

## 1. プロジェクト概要

Microsoft GraphRAG のインデキシングパイプラインを Azure 上にデプロイするための Bicep ベースのインストーラー。
Cosmos DB をコンテキストストアとして使用し、Azure Container Apps Job で夜間バッチによりインデックスを構築する。
MCP サーバーを通じて GraphRAG クエリおよびファイル操作を公開する。

## 2. EARS 形式 要件一覧

### 2.1 UBIQUITOUS 要件

| ID | 要件 |
|---|---|
| REQ-GRMCP-001 | THE システム SHALL Bicep テンプレートにより Azure リソース一式をワンコマンドでデプロイできること |
| REQ-GRMCP-002 | THE システム SHALL Azure Cosmos DB (NoSQL API) をグラフインデックスのストレージとしてプロビジョニングすること |
| REQ-GRMCP-003 | THE システム SHALL Azure OpenAI Service をエンティティ抽出・要約に使用する LLM バックエンドとしてプロビジョニングすること |
| REQ-GRMCP-004 | THE システム SHALL Azure Container Apps (または ACI) を GraphRAG インデキシングジョブの実行環境としてプロビジョニングすること。GraphRAG は公式 Docker イメージを発行していないため、カスタム Dockerfile からビルドしたイメージを使用する |
| REQ-GRMCP-005 | THE システム SHALL Azure Blob Storage を入力ドキュメントの格納先としてプロビジョニングすること（GraphRAG input storage: blob タイプ） |
| REQ-GRMCP-007 | THE システム SHALL Azure AI Search をベクトル検索エンドポイント（vector_store タイプ: azure_ai_search）としてプロビジョニングし、text_unit_text / entity_description / community_full_content の 3 種のエンベディングインデックスを格納すること |
| REQ-GRMCP-008 | THE システム SHALL Managed Identity を使用し、全リソース間認証にシークレットレス接続を採用すること。ただし Cosmos DB は GraphRAG の設定制約により接続文字列が必要なため、Key Vault 経由で注入する例外とする |
| REQ-GRMCP-010 | THE システム SHALL パラメータファイルにより環境（dev/staging/prod）を切り替えられること |
| REQ-GRMCP-011 | THE システム SHALL VNet 統合によるネットワーク分離をサポートすること |
| REQ-GRMCP-013 | THE システム SHALL GraphRAG settings.yml を Cosmos DB / Azure OpenAI / AI Search / Blob Storage の接続情報で自動生成し、Container Apps Job の起動時にコンテナ内ファイルシステムへ配置すること |
| REQ-GRMCP-014 | THE システム SHALL GraphRAG の LLM 結果キャッシュ（cache storage）を Cosmos DB 上に構成し、再インデキシング時の LLM コストを削減すること |

### 2.2 EVENT-DRIVEN 要件

| ID | 要件 |
|---|---|
| REQ-GRMCP-006 | WHEN 設定された Cron スケジュールに達した場合、THE システム SHALL GraphRAG インデキシングジョブをバッチ実行すること（Cron は UTC で評価し、デフォルト値は Japan Standard Time の毎日 AM 2:00 に相当する UTC `0 17 * * *` とし、パラメータで変更可能） |

### 2.3 UNWANTED 要件

| ID | 要件 |
|---|---|
| REQ-GRMCP-009 | THE システム SHALL NOT ハードコードされたシークレットやキーをテンプレート内に含まないこと |

### 2.4 OPTIONAL 要件

| ID | 要件 |
|---|---|
| REQ-GRMCP-012 | WHERE MCP サーバー機能が有効な場合、THE システム SHALL GraphRAG クエリおよびファイル操作を MCP ツールとして公開できること。トランスポートは MCP 仕様（2025-06-18）準拠の Streamable HTTP を使用し、HTTPS で通信すること |
| REQ-GRMCP-015 | WHERE 差分インデキシング機能が有効な場合、THE システム SHALL GraphRAG の incremental indexing（update_output_storage）を利用して変更分のみ再インデキシングできること |
| REQ-GRMCP-016 | WHERE MCP サーバー機能が有効な場合、THE システム SHALL `file_list` ツールを提供し、Azure Blob Storage の input コンテナ内のファイル一覧を返却できること。`prefix` が指定された場合は一致するパスのみを対象とし、返却結果には各ファイルの名前、サイズ（バイト）、最終更新日時を含め、ファイル名の昇順で返却し、一致するファイルが存在しない場合は空配列を返却すること |

## 3. デプロイ対象リソース一覧

| # | リソース | 用途 |
|---|----------|------|
| 1 | Resource Group | リソースグループ |
| 2 | Azure Cosmos DB (NoSQL) | グラフインデックス永続化 |
| 3 | Azure OpenAI Service | LLM（エンティティ抽出・要約） |
| 4 | Azure Container Apps Environment + Job | GraphRAG バッチ実行 |
| 5 | Azure Blob Storage | 入力ドキュメント格納 |
| 6 | Azure AI Search | ベクトル検索 |
| 7 | User-Assigned Managed Identity | サービス間認証 |
| 8 | Virtual Network + Subnets | ネットワーク分離 |
| 9 | Log Analytics Workspace | 監視・ログ |
| 10 | MCP Server (Container App) | GraphRAG クエリ・ファイル操作 API |
| 11 | GraphRAG settings.yml ※ | GraphRAG 実行設定（Azure リソースではなく起動時生成される成果物） |
| 12 | Azure Key Vault | Cosmos DB 接続文字列の安全な保管 |

## 4. MCP ツール定義

トランスポート: **Streamable HTTP**（MCP 仕様 2025-06-18 準拠）

| ツール名 | 入力パラメータ | 説明 |
|----------|---------------|------|
| `local_search` | `query: string` | ローカル検索（エンティティベース） |
| `global_search` | `query: string` | グローバル検索（コミュニティベース） |
| `drift_search` | `query: string` | ドリフト検索 |
| `basic_search` | `query: string` | ベーシック検索（標準ベクトル top-k） |
| `file_upload` | `filename: string, content: bytes` | Blob Storage input コンテナへドキュメントアップロード |
| `file_delete` | `filename: string` | Blob Storage input コンテナからドキュメント削除 |
| `file_list` | `prefix: string (optional)` | Blob Storage input コンテナ内のファイル一覧取得（名前・サイズ・最終更新日時） |

注記: `file_list` は v1 ではページネーションを持たず、対象ファイルを単一レスポンスで返却する。

## 5. アーキテクチャ概要

```
┌─────────────────────────────────────────────────────┐
│                    Azure Resource Group              │
│                                                      │
│  ┌──────────┐    ┌───────────────┐    ┌───────────┐ │
│  │  Blob    │───▶│ Container App │───▶│ Cosmos DB │ │
│  │ Storage  │    │  Job (Cron)   │    │ (NoSQL)   │ │
│  └──────────┘    └───────┬───────┘    └───────────┘ │
│                          │                           │
│       ┌──────────────────┤                           │
│       ▼                  ▼                           │
│  ┌───────────┐   ┌───────────────┐                  │
│  │ MCP Server│   │ Azure OpenAI  │                  │
│  │ (CApp)    │   │ (GPT-4o +     │                  │
│  │           │   │  Embedding)   │                  │
│  └───────────┘   └───────────────┘                  │
│                          │                           │
│                          ▼                           │
│                  ┌───────────────┐                   │
│                  │ AI Search     │                   │
│                  │ (Vector)      │                   │
│                  └───────────────┘                   │
│                                                      │
│  ┌──────────────────────────────────────────────┐    │
│  │ Managed Identity + VNet + Key Vault          │    │
│  └──────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────┘
```

## 6. GraphRAG 出力テーブル（Cosmos DB コンテナ）

GraphRAG v3 公式出力テーブルに準拠:

| テーブル名 | 説明 |
|-----------|------|
| `entities` | LM が検出した全エンティティ |
| `relationships` | エンティティ間リレーション（グラフのエッジ） |
| `communities` | Leiden クラスタリングによるコミュニティ階層 |
| `community_reports` | コミュニティサマリレポート |
| `documents` | インポート済みドキュメント |
| `text_units` | ドキュメントから分割されたテキストチャンク |
| `covariates` | （オプション）claims 抽出が有効な場合のみ作成されるクレーム抽出結果 |
| `cache` | LLM 結果キャッシュ（REQ-GRMCP-014） |

## 7. 制約事項

- リージョン: Japan East
- GraphRAG Docker イメージ: 公式イメージは未発行。カスタム Dockerfile からビルドし ACR にプッシュ。タグはパラメータで切り替え可能
- Cosmos DB API: NoSQL（GraphRAG output storage: cosmosdb タイプ）
- ネットワーク: VNet 統合必須
- 認証: Managed Identity（シークレットレス）。GraphRAG は LiteLLM 経由で LLM を呼び出し、`auth_method: azure_managed_identity` で認証。Cosmos DB のみ接続文字列を Key Vault 経由で注入
- インデックス実行: 夜間バッチ（Cron は UTC 評価。既定値は JST 2:00 相当の `0 17 * * *`、パラメータで変更可能）
- キャッシュ: LLM 結果キャッシュを Cosmos DB に格納し、再実行時のコスト削減
- settings.yml: GraphRAG 設定ファイルを自動生成し、Container Apps Job の起動時にコンテナ内へ配置
