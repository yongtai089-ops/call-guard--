# Call Guard — Google Play 公開準備状況

最終確認日：2026-12-10

この文書は、GitHub・Supabaseで確認できた事実と、公開前に人の操作が必要な項目を分けて記録する。未実施の端末試験・外部設定を完了扱いにしない。

## 確認済み

- GitHubリポジトリ：`yongtai089-ops/call-guard--`
- Androidブランチ：`mobile/flutter-foundation`
- Android application ID：`jp.callguard.app`
- Supabase本番プロジェクト：`fqrcycsthmnwhvkmzowy`
- Supabase状態：`ACTIVE_HEALTHY`
- Supabaseデータベースリージョン：Singapore (`ap-southeast-1`)
- 公開報告、本人の投稿履歴、管理者審査、レート制限、アカウント削除用Edge Functionを確認
- Androidネイティブ着信識別インストーラー、Dart解析、Flutterテスト、課金Edge Functionの型チェック、AAB生成をCIで確認済みの成功ビルドあり
- 着信識別サービスは着信を即時許可し、番号が一致した場合に通知する設計。自動拒否・消音を行わない
- 通話履歴・連絡先の読み取り権限は要求しない
- 管理者監査ログの外部キーを `ON DELETE SET NULL` に変更し、管理者がアカウント削除しても監査イベントを保持し、識別子のみ匿名化するマイグレーションを適用済み
- マイグレーションSQL：`supabase/migrations/20261210083501_preserve_admin_audit_when_reviewer_account_deleted.sql`

## Supabase運用上の注意

- 現在の組織プランはFree。Freeプランでは一定期間非アクティブなプロジェクトが一時停止される場合があり、日次バックアップ等の本番運用向け機能も制限される。一般公開前に有料プランへの移行要否を判断する。料金が発生する変更は承認なしに行わない。
- 漏洩済みパスワード保護は無効。Supabase公式仕様ではPro以上の機能であり、Freeプランでは有効化できない。アプリ側は8文字以上を要求するが、これはサーバー側の漏洩パスワード照合の代替ではない。
- Security Advisorの情報レベル項目として、非公開スキーマの課金テーブル2つにRLSがあり、ポリシーがない旨が表示される。これは既定拒否を意図した設計で、anon/authenticatedの直接アクセス権がないことを別途確認済み。
- 既存のSupabaseリモートマイグレーション履歴には複数の過去バージョンがある一方、リポジトリにはそれら全てのSQLソースが揃っていない。履歴とソースを復元・照合するまで、`db reset` や未検証の `db push` を行わない。

## 公開前の必須作業

### Android・Google Play
- [ ] Pixel 9aで着信識別ロール、通知、通常着信、非通知、連絡先登録番号、デュアルSIM、再起動、強制停止、オフラインを検証
- [ ] Android 10以降の実機・エミュレーターでOS差分を確認
- [ ] Google Play用アップロード鍵を作成・安全に保管し、署名済みAABを生成
- [ ] Play Consoleにアプリを登録し、内部テスト・クローズドテスト・必要な審査要件を満たす
- [ ] ストア掲載画像、アイコン、説明、問い合わせ先を確定

### 認証・課金
- [ ] Supabase AuthのRedirect URLsに `jp.callguard.app://auth-callback` を登録
- [ ] メール確認・パスワード再設定を実機でE2E確認
- [ ] Play Consoleに `call_guard_premium_monthly` を作成
- [ ] 30日無料トライアルと日本向け月額680円をPlay Consoleで設定
- [ ] Google Play Developer API、サービスアカウント、Pub/Sub RTDNを設定
- [ ] Supabase Edge Function Secretsを安全なDashboardから登録
- [ ] 初回購入、保留、復元、更新、解約、返金、期限切れをテスト
- [ ] 有料プランで提供する機能範囲を決定してから、アクセス制御を実装
- [ ] アカウント削除画面で、削除してもGoogle Play定期購入は自動解約されないことを明示し、先にPlay Storeから解約する案内を表示

### 法務・運用
- [ ] 運営者名、所在地、問い合わせ先を確定
- [ ] プライバシーポリシー・利用規約を実運用と照合し、専門家確認を受ける
- [ ] Web上のアカウント削除申請ページと問い合わせ導線を用意
- [ ] 第三者の電話番号・誤報・権利侵害に関する訂正・削除窓口を用意
- [ ] Google Play Data Safety、権限申告、データ削除URLを提出
- [ ] 匿名投稿のIP・端末単位の濫用対策を追加検討
- [ ] バックアップ、障害復旧、監視、問い合わせ対応体制を確立

## 課金・価格に関する注意

商品ID `call_guard_premium_monthly` と30日無料トライアル後の月額680円は実装上の予定値であり、Play Console上の商品・オファーが作成され、実購入試験に成功するまでは販売開始済みと表示しない。

## 署名・成果物に関する注意

CIで生成されたAABはビルド検証用。Google Play用のアップロード鍵による署名とPlay App Signingの設定が完了した成果物ではない。CIの成功をGoogle Play公開可能状態と同一視しない。
