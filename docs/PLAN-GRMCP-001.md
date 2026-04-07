# PLAN-GRMCP-001: GraphRAG Cosmos DB Indexer Installer タスク分解

| 項目 | 値 |
|------|-----|
| **文書ID** | PLAN-GRMCP-001 |
| **バージョン** | 2.2 |
| **作成日** | 2026-04-07 |
| **更新日** | 2026-04-07 |
| **ステータス** | 承認済み |
| **対応要件** | REQ-GRMCP v2.4 |
| **対応設計** | DES-GRMCP-001 v2.5 |

## 1. タスク一覧

| # | タスク | 依存 | ファイル | 規模 | ステータス |
|---|--------|------|----------|------|-----------|
| T-01 | プロジェクト scaffolding | - | `infra/`, `infra/docker/`, `README.md` | S | 未着手 |
| T-02 | 命名規則 abbreviations | - | `infra/abbreviations.json` | S | 未着手 |
| T-03 | main.bicep パラメーター定義 | T-01 | `infra/main.bicep` | M | 未着手 |
| T-04 | networking モジュール | T-03 | `infra/modules/networking.bicep` | M | 未着手 |
| T-05 | managed-identity モジュール | T-03 | `infra/modules/managed-identity.bicep` | S | 未着手 |
| T-06 | log-analytics モジュール | T-03 | `infra/modules/log-analytics.bicep` | S | 未着手 |
| T-07 | storage モジュール | T-04, T-05 | `infra/modules/storage.bicep` | M | 未着手 |
| T-08 | cosmos-db モジュール | T-04, T-05 | `infra/modules/cosmos-db.bicep` | L | 未着手 |
| T-08a | key-vault モジュール | T-04, T-05 | `infra/modules/key-vault.bicep` | M | 未着手 |
| T-09 | openai モジュール | T-04, T-05 | `infra/modules/openai.bicep` | M | 未着手 |
| T-10 | ai-search モジュール | T-04, T-05 | `infra/modules/ai-search.bicep` | M | 未着手 |
| T-11 | container-apps-env モジュール | T-04, T-06 | `infra/modules/container-apps-env.bicep` | M | 未着手 |
| T-12 | graphrag-job モジュール | T-11, T-05 | `infra/modules/graphrag-job.bicep` | L | 未着手 |
| T-12a | entrypoint.sh と settings.yml 生成 | T-12 | `infra/docker/entrypoint.sh` | M | 未着手 |
| T-13 | mcp-server モジュール | T-11, T-05, T-08a | `infra/modules/mcp-server.bicep` | L | 未着手 |
| T-13a | MCP file_list ツール設計反映 | T-13, T-07 | `infra/modules/mcp-server.bicep`, `docs/DES-GRMCP-001.md` | S | 未着手 |
| T-14 | RBAC role assignments | T-05, T-07, T-08, T-08a, T-09, T-10 | `infra/modules/managed-identity.bicep` | M | 未着手 |
| T-15 | main.bicep モジュール結合 | T-04, T-05, T-06, T-07, T-08, T-08a, T-09, T-10, T-11, T-12, T-13, T-13a, T-14 | `infra/main.bicep` | L | 未着手 |
| T-15a | Dockerfile とカスタムイメージ構成 | T-12a | `infra/docker/Dockerfile` | M | 未着手 |
| T-16 | パラメータファイル (dev/staging/prod) | T-15 | `infra/parameters/*.bicepparam` | S | 未着手 |
| T-17 | デプロイスクリプト | T-15, T-15a, T-16 | `scripts/deploy.sh` | M | 未着手 |
| T-18 | 品質ゲート・検証 | T-17 | `package.json`, `scripts/validate.sh` | M | 未着手 |
| T-19 | README.md ドキュメント | T-18 | `README.md` | S | 未着手 |

## 2. 実行順序（依存グラフ）

```
T-01, T-02  (並行)
    │
    ▼
   T-03
    │
    ├──────────┬────────────┐
    ▼          ▼            ▼
  T-04       T-05         T-06
    │          │            │
    ├────┬─────┤            │
    ▼    ▼     ▼            ▼
  T-07 T-08  T-08a   T-09  T-10  T-11
    │    │      │      │     │     │
    └────┴──┬───┴──────┴─────┴─────┘
            │
       ┌────┼───────────┐
       ▼    ▼           ▼
     T-12  T-13        T-14
       │     │           │
       ▼     │           │
     T-12a   │           │
       │     │           │
       ▼     ▼           │
     T-15a T-13a        │
       └─────┬─────┬────┘
             │     │
             ▼     ▼
               T-15
                │
                ▼
               T-16
                │
                ▼
               T-17
                │
                ▼
               T-18
                │
                ▼
               T-19
```

## 3. MCP Server ツール定義

トランスポート: Streamable HTTP（HTTPS）

| ツール名 | 入力パラメーター | 説明 | 対象 |
|----------|---------------|------|------|
| `local_search` | `query: string` | ローカル検索（エンティティベース） | GraphRAG API |
| `global_search` | `query: string` | グローバル検索（コミュニティベース） | GraphRAG API |
| `drift_search` | `query: string` | ドリフト検索 | GraphRAG API |
| `basic_search` | `query: string` | ベーシック検索（標準ベクトル top-k） | GraphRAG API |
| `file_upload` | `filename: string, content: bytes` | Blob Storage input コンテナーへドキュメントアップロード | Blob Storage |
| `file_delete` | `filename: string` | Blob Storage input コンテナーからドキュメント削除 | Blob Storage |
| `file_list` | `prefix: string (optional)` | Blob Storage input コンテナー内のファイル一覧取得（名前・サイズ・最終更新日時、ファイル名昇順、未一致時は空配列） | Blob Storage |
