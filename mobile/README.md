# Call Guard Mobile

FlutterベースのAndroid/iOS共通アプリ基盤です。Android版を先行してGoogle Play公開し、将来のiOS版にも同じUI・データアクセス層を活用します。

## 現在の実装
- Supabase初期化（Publishable Keyのみ）
- Androidホーム画面のアプリ名を「Call Guard」に設定
- Android CallScreeningServiceによる報告番号の着信識別（Android 10以降、ユーザーによるロール許可が必要）
- 警告通知は着信を拒否・消音せず、ロック画面のプレビューに電話番号を表示しない。発信時には警告しない
- 連絡先に登録済みの番号はAndroid仕様上、連絡先権限を別途付与しない限り識別対象外となる場合がある
- 承認済み番号の端末内キャッシュと手動更新（Supabaseの取得上限を考慮して500件単位でページ取得、最大5,000件。同期失敗時は直前の正常キャッシュを維持）
- 管理者アカウント限定の投稿審査・承認・却下
- メールアドレス登録・ログイン・ログアウト・パスワード再設定
- 承認済み電話番号の検索（published_reports）
- 迷惑電話報告の送信（reports、pendingで保存）
- ログインユーザー自身の投稿履歴
- 自分の投稿の削除（確認ダイアログ付き。承認済み投稿は公開検索データからも同期削除）
- アカウント完全削除（認証済みJWTを検証するEdge Function経由。本人の投稿・管理者権限・Authユーザーをサーバー側で削除）
- 電話番号入力の正規化と文字数チェック
- Supabase側の投稿レート制限（ログインユーザーは1時間5件、匿名は同一電話番号につき1時間3件。認証IDの偽装とクライアント時刻の偽装を防止）
- Google Play定期購入UI（商品・オファー取得、30日無料トライアルの表示、月額価格表示、購入・復元ストリーム）
- 購入トークンのサーバー検証、契約状態取得、Google Pub/Sub RTDNのEdge Functionを実装・デプロイ済み。購入確定まで有料権限は付与しない

## CIビルド確認（2026-12-10 最新）
- GitHub Actions run `48495331847`（run #106、commit `54ef8f9aa176a9ea8b4354831dd8235cfedf9204`）：全工程成功
- Androidネイティブ導入テスト、Flutter依存関係解決、Dart解析、Flutterテスト、課金Edge Function型チェック、Android App Bundleビルド、成果物アップロードがすべて成功
- 成果物 `call-guard-android-aab`：AAB約53.3 MB（ZIP成果物53,117,146 bytes）、2026-12-24 07:29 UTCまで保存
- 対象コミットには、着信識別が着信のみを対象とし、処理直後に通話を許可してからローカル照合すること、拒否・消音を行わないこと、ロック画面で番号を表示しないこと、READ_CALL_LOG権限を要求しないことを確認する回帰テストを含む
- このCI成果物はビルド確認用です。署名鍵の設定・署名証明書の照合・実機テスト・Play Console審査は未完了です。提出前に運営者が管理するアップロード鍵で署名したAABを作成・検証してください。署名鍵や秘密情報をリポジトリへ登録してはいけません。

## 課金実装状況
- Flutter購入画面・購入更新ストリーム・復元処理を追加。商品IDは `call_guard_premium_monthly`（Play Consoleで同じIDを作成する必要あり）
- Supabase Edge Function `verify-play-purchase` / `get-subscription-status` をJWT必須でデプロイ済み
- Supabase Edge Function `google-play-rtdn` をGoogle OIDC認証付きでデプロイ済み。重複イベントの冪等処理、失敗イベントの再試行、返金・取り消し通知による権限失効を実装
- 購入検証・契約状態取得・RTDNのSecrets、Google Play商品、Google Cloud Pub/Subは未設定。課金は未稼働で、実購入テスト未実施

## 実機テスト・課金設計
- 公開前チェック：[RELEASE_TEST_PLAN.md](RELEASE_TEST_PLAN.md)
- Google Play Billingの実装設計：[GOOGLE_PLAY_BILLING_IMPLEMENTATION_PLAN.md](../docs/GOOGLE_PLAY_BILLING_IMPLEMENTATION_PLAN.md)

課金機能はサーバー検証とPlay Console設定が完了するまで未稼働として扱います。

## 公開前に必須の確認
- 実機で着信識別ロールの許可・解除、警告通知、番号非通知、デュアルSIM、Android各バージョンを確認
- Play App Signing／アップロード鍵を設定し、署名済みAABを検証
- Google Play Consoleに購読商品 `call_guard_premium_monthly`、月額680円の基本プラン、30日無料体験オファーを設定し、Playテスターで購入・復元・更新・解約・返金を検証
- 利用規約、プライバシーポリシー、運営者情報、問い合わせ先、投稿の訂正・削除窓口を整備
- アカウント削除、投稿削除申請、迷惑投稿対策、バックアップ・復旧手順を検証

## 未完了・公開前の必須作業
- Play Console商品とGoogle Cloudサービスアカウント・Pub/Sub・Supabase Secretsの設定。購入検証とRTDNはコード実装済みだが、本番設定と実購入テストは未完了
- 有料会員に提供する機能範囲・無料利用範囲の最終決定。現状は購入画面を用意した段階で、アプリの主要機能に対する有料アクセス制御はまだ有効化していない
- 匿名投稿の複数電話番号・自動化対策（CAPTCHA等）は未実装。現在の電話番号単位制限だけでは回避余地がある
- 投稿レート制限トリガーの実リクエストE2E試験（DBトリガー作成・存在確認済みだが、専用テストアカウントでの上限到達試験は未実施）
- アカウント削除の実機E2E検証（通常ユーザー・管理者・削除失敗時の挙動、Authセッション消去を確認）
- 利用規約・プライバシーポリシー・削除申請窓口
- Android実機テスト、リリース署名、Play Console申請
- 通知権限拒否時・番号非通知時・デュアルSIM等の端末別挙動確認

## セットアップ
Flutter stable（Dart 3.13以上。`material_ui 1.13.0` の最低要件に合わせています）。Google Play新規アプリ要件に合わせ、compileSdk / targetSdk はAPI 36、minSdkは29に設定を使用してください。Google Play Billing依存パッケージ `in_app_purchase_android 0.5.5` のSDK要件に合わせています。
mobileディレクトリでFlutterプロジェクトのAndroid/iOSプラットフォーム雛形を生成し、既存のlib/main.dartとpubspec.yamlを上書きしないようにしてください。
AndroidのGoogle Play向けビルドではtargetSdk 36以上が必要です。

## バックエンド
既存のSupabaseプロジェクトを利用します。フロントエンドにはPublishable Keyのみを使用し、Secret/Service Role Keyは絶対に含めないでください。

- 課金準備用の非公開テーブル `private.play_subscription_entitlements` / `private.play_rtdn_events` を作成済み。RLS有効、anon/authenticatedの直接参照不可を検証済み。
- 課金検証・契約状態取得Edge FunctionをJWT必須でデプロイ済み。Google Play RTDN WebhookもGoogle OIDC認証付きでデプロイ済み。Google Playのサービスアカウント秘密情報・Pub/Sub設定は未登録のため、課金はまだ有効化されていません。
- 課金の全体設計・未実装項目は [Google Play Billing implementation plan](../docs/GOOGLE_PLAY_BILLING_IMPLEMENTATION_PLAN.md) を参照。テーブル作成SQLの参照記録は [SUPABASE_BILLING_SCHEMA.sql](../docs/SUPABASE_BILLING_SCHEMA.sql)。


## アカウント削除のバックエンド
- Supabase Edge Function: `delete-account`（有効、JWT検証必須）
- 関数はリクエスト本文のユーザーIDを信用せず、AuthorizationのJWTをAuth APIで検証して対象ユーザーを決定します。
- サーバー側の `SUPABASE_SERVICE_ROLE_KEY` のみを使用し、Flutterアプリには特権キーを含めません。
- 本人の `reports` と `admin_users` を削除した後、Authユーザーを削除します。既存トリガーにより承認済み投稿は `published_reports` からも削除されます。
- Storageオブジェクトは現時点で0件を確認済みです。
- 削除処理の本番E2E確認は、実ユーザーを消さない専用テストアカウントで実施してください。
