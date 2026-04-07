# COST-GRMCP-001: GraphRAG MCP Azure 構成 コストシミュレーション

| 項目 | 値 |
|------|-----|
| 文書ID | COST-GRMCP-001 |
| 作成日 | 2026-04-07 |
| 対象 | infra/main.bicep および infra/modules/*.bicep |
| リージョン前提 | Japan East |
| 通貨 | USD / 月 |
| 見積もり種別 | 公開料金ベースの概算 |

## 1. 目的

本書は、このリポジトリのBicep構成に対して月額コストを概算するためのシミュレーションである。

対象は以下の3環境とする。

- dev
- staging
- prod

stagingはパラメーターがdevと同一のため、コストもdevと同額とみなす。

## 2. 対象リソース

見積もり対象:

- Azure Cosmos DB for NoSQL
- Azure OpenAI Service
- Azure AI Search
- Azure Container Apps Environment上のJob / MCP Server
- Azure Blob Storage
- Log Analytics Workspace
- Azure Key Vault
- Private Endpoint
- Private DNS Zone

見積もり対象外:

- 既存ACR
- インターネット向け送信帯域
- Private Linkのデータ処理量課金
- AI Search Semantic Rankerの超過リクエスト
- Azure OpenAI以外の外部APIコスト
- 税金、契約割引、為替変動

## 3. Bicep から読み取った構成前提

| 項目 | dev / staging | prod | 根拠 |
|------|---------------|------|------|
| Cosmos DB autoscale max RU/s | 4000 | 10000 | infra/parameters/*.bicepparam |
| Azure OpenAI GPT capacity | 80K TPM | 80K TPM | infra/parameters/*.bicepparam |
| Azure OpenAI Embedding capacity | 120K TPM | 120K TPM | infra/parameters/*.bicepparam |
| AI Search | Standard, 1 replica, 1 partition | Standard, 1 replica, 1 partition | infra/modules/ai-search.bicep |
| MCP Server | 1 vCPU / 2 Gi, minReplicas=1 | 同左 | infra/modules/mcp-server.bicep |
| GraphRAG Job | 4 vCPU / 8 Gi | 4 vCPU / 8 Gi | infra/modules/graphrag-job.bicep |
| Job schedule | 毎日 1 回 | 毎日 1 回 | infra/parameters/*.bicepparam |
| Storage | Standard_LRS | Standard_LRS | infra/modules/storage.bicep |
| Key Vault | Standard | Standard | infra/modules/key-vault.bicep |
| Private Endpoint 数 | 5 | 5 | Storage / Cosmos / Key Vault / OpenAI / Search |
| Private DNS Zone 数 | 5 | 5 | 各 Private Endpoint 用 |

## 4. 料金ソースと単価前提

公開料金ページの2026-04-07時点の表示値を採用した。金額は概算であり、実請求は契約条件と月次換算レートに依存する。

| サービス | 単価前提 | 用途 |
|---------|----------|------|
| Cosmos DB autoscale | 100 RU/s x 1.5 x 1 region = 5.84 USD / 月 | autoscale の基準単価 |
| Cosmos DB storage | 0.25 USD / GB / 月 | 参考。今回の固定費表には未加算 |
| Azure AI Search S1 | 73.73 USD / SU / 月 | 1 replica x 1 partition |
| Azure Container Apps active vCPU | 0.000024 USD / 秒 | Job 実行時 |
| Azure Container Apps active memory | 0.000003 USD / GiB 秒 | Job 実行時 |
| Azure Container Apps idle vCPU | 0.000003 USD / 秒 | MCP Server 常駐 |
| Azure Container Apps idle memory | 0.000003 USD / GiB 秒 | MCP Server 常駐 |
| Azure Container Apps requests | 0.40 USD / 100 万 request | 今回は少量前提で未加算 |
| Log Analytics Analytics Logs | 2.30 USD / GB 取込 | 30 日保持 |
| Blob Storage Hot LRS | 0.15 USD / GB / 月 | input / output 保管 |
| Key Vault secrets operations | 0.03 USD / 1 万 transaction | secret read/write |
| Private Endpoint | 0.01 USD / 時間 | 5 endpoint |
| Azure DNS hosted zone | 0.50 USD / zone / 月 | 5 private zone |
| Azure OpenAI GPT-4o Regional | input 2.75 USD / 100 万 token, output 11 USD / 100 万 token | 変動費 |
| Azure OpenAI text-embedding-3-large | 0.143 USD / 100 万 token 相当 | 変動費 |

## 5. シミュレーション仮定

固定費側の仮定:

- 1か月は730時間で換算
- GraphRAG Jobは毎日2時間動作
- MCP ServerはminReplicas=1のため24時間アイドル常駐
- Blob Storageは平均50GB保管
- Log Analyticsはdev/stagingで5GB/月、prodで15GB/月を取込
- Key Vaultは10万transaction/月

Cosmos DBの評価方法:

- Floor: autoscale最小の10%張り付き
- Simulated: 1日22時間を10%、2時間を100%使用
- Ceiling: 24時間100%使用

Azure OpenAIの評価方法:

- Standard deploymentは固定月額ではなくtoken課金として扱う
- `openAiGptCapacity`と`openAiEmbeddingCapacity`は性能上限として解釈し、固定費には入れない
- OpenAIはworkload依存が大きいため別枠の変動費シナリオとする

## 6. 固定費シミュレーション

### 6.1 コンポーネント別

| コンポーネント | dev / staging | prod | 備考 |
|---------------|---------------|------|------|
| AI Search S1 x 1 SU | 73.73 | 73.73 | 固定 |
| Cosmos DB autoscale | 40.88 | 102.20 | Simulated ケース |
| MCP Server 常駐 | 23.33 | 23.33 | 1 vCPU / 2 Gi idle |
| GraphRAG Job | 25.92 | 25.92 | 4 vCPU / 8 Gi x 2h/日 |
| Private Endpoint x 5 | 36.50 | 36.50 | 0.01 USD/h |
| Private DNS Zone x 5 | 2.50 | 2.50 | query 超過は未加算 |
| Blob Storage 50 GB | 7.50 | 7.50 | Hot LRS |
| Log Analytics | 11.50 | 34.50 | 5 GB / 15 GB |
| Key Vault operations | 0.30 | 0.30 | 10 万 transaction |
| 合計 | 222.48 | 306.80 | OpenAI 変動費を除く |

### 6.2 環境別レンジ

| 環境 | Floor | Simulated | Ceiling |
|------|-------|-----------|---------|
| dev | 204.96 | 222.48 | 415.20 |
| staging | 204.96 | 222.48 | 415.20 |
| prod | 263.00 | 306.80 | 788.60 |

解釈:

- dev / stagingはAI SearchとPrivate Endpointが支配的で、Cosmosは常時maxまで使わない限り中位に留まる
- prodはCosmos DB max RU/s=10000の影響が大きく、負荷が張り付くと急増する
- この構成ではOpenAIを除く固定費だけでも200USD超のベースがある

## 7. Azure OpenAI 変動費シミュレーション

以下はGraphRAGインデキシング量に応じた月額の追加コストである。

| シナリオ | GPT-4o input | GPT-4o output | Embedding | OpenAI 月額 |
|----------|--------------|---------------|-----------|-------------|
| Small | 5M token | 1.5M token | 20M token | 33.11 |
| Medium | 20M token | 6M token | 100M token | 135.30 |
| Large | 80M token | 24M token | 400M token | 541.20 |

## 8. 総額シミュレーション

### 8.1 dev / staging

| ケース | 固定費 | OpenAI | 合計 |
|-------|--------|--------|------|
| Simulated + Small | 222.48 | 33.11 | 255.59 |
| Simulated + Medium | 222.48 | 135.30 | 357.78 |
| Simulated + Large | 222.48 | 541.20 | 763.68 |

### 8.2 prod

| ケース | 固定費 | OpenAI | 合計 |
|-------|--------|--------|------|
| Simulated + Small | 306.80 | 33.11 | 339.91 |
| Simulated + Medium | 306.80 | 135.30 | 442.10 |
| Simulated + Large | 306.80 | 541.20 | 848.00 |

## 9. コスト観点の所見

1. 最初の固定費ドライバーはAI Search S1とPrivate Endpoint群である。
2. Cosmos DBはautoscale maxの設計次第でdev/prodの差が大きくなる。
3. MCP Serverを常時公開する設計は、小規模環境でも月額20USD超のベースを生む。
4. Azure OpenAIは固定費ではなくworkload依存の変動費として見るのが妥当である。
5. 既存ACRを別管理にしているため、本書の金額はアプリ実行基盤のみの見積もりである。

## 10. すぐ効く削減策

| 施策 | 期待効果 |
|------|----------|
| dev / stagingで`enableMcpServer=false` | 約23USD / 月以上削減 |
| dev / stagingのCosmos max RU/sを4000から1000-2000に引下げ | 約17-29USD / 月程度削減余地 |
| Log Analyticsの診断カテゴリを絞る | 取込GBに比例して削減 |
| BlobのoutputをCool tierへライフサイクル移行 | 保管費削減 |
| OpenAIキャッシュヒット率を高める | REQ-GRMCP-014に沿って変動費削減 |

## 11. 結論

この構成の月額目安は、OpenAIを除く固定費で以下となる。

- dev / staging: 約205-222USD / 月、ピーク張り付き時は約415USD / 月
- prod: 約263-307USD / 月、ピーク張り付き時は約789USD / 月

OpenAIを含めると、実運用では以下を初期予算帯として見るのが妥当である。

- dev / staging: 約256-358USD / 月が中心帯、重い再インデキシングで700USD超
- prod: 約340-442USD / 月が中心帯、重い再インデキシングで800USD超

本見積もりはあくまで構成ベースのシミュレーションである。実請求を詰める場合は、Azure Pricing CalculatorでJapan East・契約種別・為替適用後金額を再確認すること。