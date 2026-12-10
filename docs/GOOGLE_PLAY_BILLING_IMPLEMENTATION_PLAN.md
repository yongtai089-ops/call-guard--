# Google Play Billing 実装設計

この文書はCall Guard Android版の購読課金を実装するための設計基準です。Play Consoleの商品作成・Google Cloudのサービスアカウント設定・署名鍵設定が完了するまでは、課金を有効化したと表示しません。

## 1. 商品仕様

- 対象ストア：Google Play
- 商品種別：自動更新の定期購入
- 日本向け価格目標：30日間無料トライアル終了後、月額680円
- 無料期間：Play Consoleの定期購入オファーで30日間に設定する。端末時計やアプリ内タイマーでは無料期間を管理しない
- 商品ID：Play Consoleで作成時に確定する。候補は `call_guard_premium_monthly`。作成前にアプリへ固定値として組み込まない
- 表示価格：Play Billingから取得したローカライズ済み価格を表示し、アプリ内で価格を推測・計算しない
- 無料トライアル対象外の利用者には、試用が適用されないことと初回請求額・請求時期を明示する

## 2. アプリ側

Flutter公式 `in_app_purchase` パッケージを候補とする。2026-12-10時点の公開版は3.3.1だが、同版はDart 3.10以上を要求するため、現在のCIが使用するFlutter/Dartバージョンと整合を確認してから依存関係を固定する。

アプリ側の責務：
1. ログイン済みユーザーにのみ購入・復元UIを提供する。
2. Play Storeから商品情報を取得し、Play Storeが返す価格・期間・オファー情報を表示する。
3. 購入更新ストリームをアプリ起動直後から監視する。
4. 購入トークンをSupabase Edge Functionへ、ユーザーJWT付きHTTPSで送る。
5. サーバー検証が成功するまでプレミアム権限を付与しない。
6. 保留中・失敗・キャンセルを購入完了として扱わない。
7. 購入の復元はPlay Storeの購入情報を再取得し、同じサーバー検証へ流す。
8. 購入の完了処理（acknowledge / completePurchase）を二重処理せず、未完了購入を放置しない。
9. 契約状態の表示はサーバーから取得する。端末内のフラグだけで権限を維持しない。
10. 購読管理はGoogle Playの定期購入管理画面へ案内する。

## 3. サーバー側の信頼境界

### 購入検証 Edge Function

例：`verify-play-purchase`（JWT必須）

- AuthorizationのSupabaseユーザーJWTを検証し、ユーザーIDはJWTから取得する。リクエスト本文のuser_idは認可に使用しない。
- 購入トークン、商品IDを受け取り、Google OAuthのサービスアカウント認証でGoogle Play Developer APIを呼び出す。
- 購入開始時にSupabaseユーザーUUIDのSHA-256ハッシュをGoogle PlayのobfuscatedAccountIdへ設定し、API応答の`externalAccountIdentifiers.obfuscatedExternalAccountId`と一致することを確認する。メールアドレスなどの個人情報は渡さない。
- `purchases.subscriptionsv2.get` を使用し、パッケージ名・商品ID・契約状態・有効期限・購入トークンを照合する。
- 対象商品以外、別パッケージ、期限切れ、保留中、無効・取り消し済みの購入を拒否する。
- 有効な購入だけをサーバーDBへ反映する。トークンが別アカウントへ既に紐付いている場合は拒否する。
- トークン本体はログ・レスポンス・通常テーブルへ保存しない。照合用にSHA-256ハッシュを保存する。
- Google APIの障害・認証設定不足・検証不能時は fail closed（権限を付与しない）。

### 契約状態取得 Edge Function

例：`get-subscription-status`（JWT必須）

- JWTから本人を特定し、そのユーザーのサーバー側契約状態だけを返す。
- クライアントから任意のuser_idを指定させない。
- 応答に購入トークンやGoogleサービスアカウント情報を含めない。

### RTDN Webhook

実装・デプロイ済み：`google-play-rtdn`（Google Pub/Sub push専用、Supabase側のJWT検証はOFFにし、関数内でGoogle OIDC署名を検証）。本番イベントを受けるにはPub/Sub側のpush認証設定とSecrets登録が必要。

例：`google-play-rtdn`（Google Pub/Sub push専用）

- SupabaseユーザーJWTではなく、Google Pub/Sub pushのOIDC署名・issuer・audience・service account identityを検証する。
- 検証なしの公開Webhookとして実装しない。
- Pub/SubのmessageIdを一意キーとして重複イベントを無害化する。
- 通知内の購入トークンを使ってGoogle Play Developer APIから最新状態を再取得し、通知本文だけを根拠に権限を変更しない。
- 更新、解約、猶予期間、アカウント保留、一時停止、期限切れ、返金・取り消しを反映する。
- 受信イベントは再試行される前提で冪等に処理する。

## 4. データモデル案（private schema）

公開Data APIへ直接公開しない。RLSと明示的な権限を設定し、クライアントから直接INSERT/UPDATEさせない。

### `private.play_subscription_entitlements`

- `user_id`：Supabase Auth user UUID（主キーまたは一意）
- `product_id`：Play Consoleで確定した商品ID
- `purchase_token_hash`：購入トークンのSHA-256ハッシュ（UNIQUE）
- `subscription_state`：Google Play APIの状態を正規化した値
- `expiry_time`：Google APIが返す有効期限
- `auto_renew_enabled`：APIが返す自動更新状態（不明値はNULL）
- `updated_at`：サーバー時刻

### `private.play_rtdn_events`

- `message_id`：Pub/Sub messageId（主キー）
- `received_at`：受信時刻
- `processed_at`：処理完了時刻
- `processing_result`：最小限の結果コード。トークン・JWT・個人情報は保存しない

アプリはこれらのテーブルを直接読み書きしない。Edge Function経由で必要最小限の契約状態のみを取得する。

## 5. 必要な外部設定

### Google Play Console / Cloud

- Androidアプリのパッケージ名：`jp.callguard.app`
- 定期購入商品IDと自動更新基本プランを作成
- 30日間無料トライアルのオファーを設定
- 日本向け継続価格を月額680円に設定し、Play Consoleの表示を確認
- Google Play Developer APIを有効化
- Play Consoleの適切な権限を持つサービスアカウントを作成・連携
- Pub/SubトピックとRTDN連携を設定
- Pub/Sub push認証のaudienceとサービスアカウントを固定

### Supabase Edge Function Secrets

- `GOOGLE_PLAY_PACKAGE_NAME`
- `GOOGLE_PLAY_SUBSCRIPTION_PRODUCT_ID`
- `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`（秘密鍵を含む。チャットやGitHubへ貼らない）
- `GOOGLE_PLAY_PUBSUB_AUDIENCE`
- `GOOGLE_PLAY_PUBSUB_SERVICE_ACCOUNT_EMAIL`（Pub/Sub push用OIDCサービスアカウント）

SupabaseのSecret/Service RoleキーもFlutterアプリやGitHubのソースコードへ置かない。秘密情報はSupabaseの安全なSecrets設定から登録する。現時点で利用可能な連携ツールにはEdge Function Secretを安全に登録する操作がないため、認証情報の登録はSupabase Dashboard側で行う。

## 6. 状態の扱い

- ACTIVE：有効期限内なら有料権限を有効化
- CANCELED：自動更新停止後も有効期限内なら期限までは有効。期限後は無効
- IN_GRACE_PERIOD：Google APIが猶予期間中と確認できる間はポリシーに従って有効
- ON_HOLD / PAUSED / EXPIRED / REVOKED：有効権限を付与しない
- PENDING：購入確定まで有効権限を付与しない
- API照会不能：最後に検証済みの有効期限を超えて権限を延長しない

## 7. 必須テスト

- 無料トライアル対象者・対象外利用者
- 初回購入、購入保留、購入失敗、購入キャンセル
- トライアル終了後の初回請求と通常更新
- 解約直後・有効期限到来後
- 支払い失敗、猶予期間、アカウント保留、一時停止
- 返金・取り消し
- 同一トークンの別アカウント再利用
- 重複RTDN、順不同RTDN、Webhook再試行
- 再インストール・機種変更・購入復元
- サーバー障害・Google API障害時に誤って有料権限を付与しないこと

## 8. 現在の実装状況

- Supabase Edge Function `verify-play-purchase`：デプロイ済み（JWT必須）。Googleサービスアカウント秘密情報が未設定の場合は503でfail closed。
- Supabase Edge Function `get-subscription-status`：デプロイ済み（JWT必須）。契約情報がなければ非契約を返す。
- Google Play RTDN Webhook：実装・デプロイ済み。Pub/Sub接続とSecrets設定は未完了
- 課金用の非公開DBテーブル（`private.play_subscription_entitlements` / `private.play_rtdn_events`）を既存Supabase本番プロジェクトへ作成済み
- 両テーブルでRLS有効化済み。anon/authenticatedのSELECT権限なし、service_roleのみSELECT権限ありをSQLで検証済み
- テーブル作成SQLの参照記録：[SUPABASE_BILLING_SCHEMA.sql](SUPABASE_BILLING_SCHEMA.sql)。CLI生成の正式migration履歴への取り込みは未実施
- Flutterの購入UI・購入ストリーム：未実装
- 購入検証Edge Function：未実装
- RTDN Webhook：未実装
- Play Console商品・Cloudサービスアカウント：未設定
- Google Play Billingは未稼働。公開前に上記すべての実装・設定・テストが必要。
