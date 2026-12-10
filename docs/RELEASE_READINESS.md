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
- Androidネイティブ着信識別インストーラー、Dart解析、Flutterテスト、課金Edge Functionの型チェック、AAB・QA APKの生成と成果物アップロードをCIで確認済み（2026-12-10、run `48514827426`、commit `b62523bc8a6c6bdf02df36269a9f44975b3f5b77`）。QA APK artifact `16389785639`（APK SHA-256 `3a3594e62d11a45dbeff555ee401f2838282c1bfcbddfd26e8050fe4511a65d1`）、AAB artifact `16389130974`（AAB SHA-256 `d47f6ac8e407338f3e3f1ce9ce6247382b76afd0ce65c78d1d8e70cb0116ab85`）。ZIP整合性検査は両方成功。成果物は2026-12-24まで保管予定。APKとAABはCI検証用のAndroid Debug証明書による試験成果物であり、Google Play用アップロード鍵／Play App Signingの公開用成果物ではない。
- 着信識別サービスは着信を即時許可し、番号が一致した場合に通知する設計。自動拒否・消音を行わない
- 通話履歴・連絡先の読み取り権限は要求しない
- 管理者監査ログの外部キーを `ON DELETE SET NULL` に変更し、管理者がアカウント削除しても監査イベントを保持し、識別子のみ匿名化するマイグレーションを適用済み
- Google Play購入検証Edge Function v4とRTDN Webhook v4を本番Supabaseへデプロイし、バージョン・稼働状態・JWT検証設定・ソース反映を再取得して確認済み。購入検証はJWT必須、RTDNはGoogle OIDCを関数内で検証するためJWT検証を無効に維持。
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
- [x] ストア掲載文の日本語ドラフトを作成（`docs/GOOGLE_PLAY_STORE_LISTING_DRAFT.md`）。運営者情報・URL・画像・データセーフティとの最終照合は未完了
- [ ] ストア掲載画像、アイコン、問い合わせ先を確定

### 認証・課金
- [ ] Supabase AuthのRedirect URLsに `jp.callguard.app://auth-callback` を登録
- [ ] メール確認・パスワード再設定を実機でE2E確認
- [ ] Play Consoleに `call_guard_premium_monthly` を作成
- [ ] 30日無料トライアルと日本向け月額680円をPlay Consoleで設定
- [ ] Google Play Developer API、サービスアカウント、Pub/Sub RTDNを設定
- [ ] Supabase Edge Function Secretsを安全なDashboardから登録
- [ ] 初回購入、保留、復元、更新、解約、返金、期限切れをテスト
- [ ] 有料プランで提供する機能範囲を決定してから、アクセス制御を実装（現状は購入・復元UIと契約状態同期が中心で、プレミアム機能の利用制限は未実装）
- [x] アカウント削除画面で、削除してもGoogle Play定期購入は自動解約されないことを明示し、先にPlay Storeから解約する案内を表示

### 法務・運用
- [ ] 運営者名、所在地、問い合わせ先を確定
- [ ] プライバシーポリシー・利用規約を実運用と照合し、専門家確認を受ける
- [ ] Web上のアカウント削除申請ページと問い合わせ導線を用意
- [ ] 第三者の電話番号・誤報・権利侵害に関する訂正・削除窓口を用意
- [ ] Google Play Data Safety、権限申告、データ削除URLを提出
- [ ] 匿名投稿のIP・端末単位の濫用対策を追加検討
- [ ] バックアップ、障害復旧、監視、問い合わせ対応体制を確立

## 今回の課金実装チェック

- アプリはGoogle Playから返された商品価格を表示し、価格を画面上に固定値で決め打ちしない。
- 30日無料オファーは、価格フェーズがちょうど2段階で、初回が0円・期間が `P30D`、次回以降が正額・期間が `P1M` の場合だけ採用する。
- 通常プランは、1段階のみ・正額・期間 `P1M` の基本プランだけを採用する。
- 想定外の無料期間、複数の追加価格フェーズ、月額以外の請求期間は購入候補から除外する。
- 購入検証APIはContent-Lengthヘッダーを信用せず、実際に読み取った本文のUTF-8バイト数を12,000バイト以下に制限し、JSONオブジェクト以外を拒否する。
- Google Play RTDNは、イベント処理結果のDB保存に失敗した場合に成功応答（204）を返さず、Pub/Sub側の再配信につなげる。
- 価格フェーズの判定はFlutterのユニットテストで検証済み。最新コードのCI run `48514827426` でAABとQA APKの生成・アップロードも成功済み。ただし実機・Play Consoleでの課金試験は未実施。
- 実際の30日無料トライアル適格性、680円の日本向け価格、Play Consoleのオファー条件は、Play Console内部テストでの確認が必要。コード上の判定だけでは販売設定を保証しない。

## 課金・価格に関する注意

商品ID `call_guard_premium_monthly` と30日無料トライアル後の月額680円は実装上の予定値であり、Play Console上の商品・オファーが作成され、実購入試験に成功するまでは販売開始済みと表示しない。

## 署名・成果物に関する注意

CIで生成されたAABはビルド検証用。Google Play用のアップロード鍵による署名とPlay App Signingの設定が完了した成果物ではない。CIの成功をGoogle Play公開可能状態と同一視しない。
