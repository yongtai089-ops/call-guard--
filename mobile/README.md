# Call Guard Mobile

FlutterベースのAndroid/iOS共通アプリ基盤です。Android版を先行してGoogle Play公開し、将来のiOS版にも同じUI・データアクセス層を活用します。

## 現在の実装
- Supabase初期化（Publishable Keyのみ）
- Android CallScreeningServiceによる報告番号の着信識別（Android 10以降、ユーザーによるロール許可が必要）
- 報告番号一致時の通知警告（自動拒否・消音は行わない）
- 承認済み番号の端末内キャッシュと手動更新
- 管理者アカウント限定の投稿審査・承認・却下
- メールアドレス登録・ログイン・ログアウト・パスワード再設定
- 承認済み電話番号の検索（published_reports）
- 迷惑電話報告の送信（reports、pendingで保存）
- ログインユーザー自身の投稿履歴
- 電話番号入力の正規化と文字数チェック

## 未実装
- Google Play Billingによる30日無料体験・月額680円の購読
- サーバー側投稿レート制限・不正対策
- 利用規約・プライバシーポリシー・削除申請窓口
- Android実機テスト、リリース署名、Play Console申請
- 通知権限拒否時・番号非通知時・デュアルSIM等の端末別挙動確認

## セットアップ
Flutter stableとDart 3.9以上を使用してください。
mobileディレクトリでFlutterプロジェクトのAndroid/iOSプラットフォーム雛形を生成し、既存のlib/main.dartとpubspec.yamlを上書きしないようにしてください。
AndroidのGoogle Play向けビルドではtargetSdk 36以上が必要です。

## バックエンド
既存のSupabaseプロジェクトを利用します。フロントエンドにはPublishable Keyのみを使用し、Secret/Service Role Keyは絶対に含めないでください。
