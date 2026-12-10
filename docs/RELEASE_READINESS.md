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
- 実機テストの手順書：docs/PIXEL_9A_QA_GUIDE.md（未実施項目を合格扱いにしない）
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


## 2026-12-10 追加監査（本番Supabase・権限・Edge Functions）

### 本番データベースの確認結果
- 本番プロジェクトは ACTIVE_HEALTHY、PostgreSQL 17.12。公開前の監査時点で主要テーブルのRLSが有効。
- public.published_reports は anon / authenticated にSELECTのみを許可し、RLSでも公開対象の行だけを参照する構成。
- public.reports は匿名・認証済みユーザーにINSERTを許可するが、一般公開SELECTは許可しない。認証済みSELECTは本人の投稿または管理者に限定し、本人のDELETEと管理者によるstatus更新は別ポリシーで制限。
- public.admin_users は本人の管理者所属行だけをSELECT可能。管理者監査ログはAPIロールに対して明示的に拒否。
- private.play_subscription_entitlements と private.play_rtdn_events はRLS有効かつポリシーなし。Security Advisorの指摘は確認済みだが、privateスキーマで直接APIアクセスを許可しない意図的な既定拒否であるため、公開ポリシーを追加しない。
- 課金関連RPCは anon / authenticated にEXECUTE権限がないことを確認。Edge Functionのサーバー側処理から利用する。
- 管理者審査トリガーは auth.uid() と admin_users を再確認して監査ログを記録する。公開報告同期トリガーは承認済みのみ published_reports に反映し、却下・削除時は公開側から取り除く。
- レポート投稿トリガーはDB時刻を強制し、認証ユーザー単位で1時間5件、匿名投稿は電話番号単位で1時間3件に制限する。

### Edge Functionsの稼働確認
- delete-account v1：ACTIVE、JWT必須。トークンから本人を特定し、本人の投稿・管理者所属を削除してからAuthユーザーを削除する。
- verify-play-purchase v4：ACTIVE、JWT必須。Google Play APIで購入を照合し、Call Guardアカウントとの紐付け・商品ID・期限を確認してから権利を保存する。
- get-subscription-status v2：ACTIVE、JWT必須。本人の契約状態を返し、必要なGoogle Play設定が揃わない場合は billingReady を有効にしない。
- google-play-rtdn v4：ACTIVE、プラットフォームJWT検証は無効だが、関数内でGoogle OIDC署名・issuer・audience・メールアドレスを検証する実装を確認。イベント処理失敗時は再配信を促す応答を返す。

### Security Advisorの未解決項目
- 警告：漏洩済みパスワード保護が無効。現在のSupabase Freeプランでは利用できない機能のため、プラン変更を伴う対応は費用承認なしに実施しない。
- 情報：private課金テーブル2つのRLSにポリシーがない。既定拒否の意図した設計であり、公開ポリシー追加は不要。
- 情報：未使用インデックス4件。データ件数が非常に少ない段階の統計に基づくため、現時点では削除しない。利用状況が蓄積してから再評価する。

### 監査後も未実施のまま残す項目
- Pixel 9a等での着信・通知・OSバージョン差分を含む実機試験
- Authのメール確認・リダイレクト・パスワード再設定の実機E2E
- Play Console商品・オファー、Google Play Developer API、サービスアカウント、Pub/Sub OIDC設定と購入ライフサイクル試験
- 正式アップロード鍵・Play App Signingによる署名済みAAB作成
- 運営者情報、問い合わせ・訂正削除窓口、公開URL、法務確認、Data Safety申告
- Freeプランのバックアップ・稼働継続制限への運用判断

この監査は設定・権限・コードの静的確認であり、実際の利用者アカウントを使った認証・投稿・購入・着信のE2E試験を代替しない。


## 2026-12-10 追加作業（全画面スクロール・Web削除導線）

- 全画面共通のスクロール挙動を `CallGuardScrollBehavior` に統一し、`ClampingScrollPhysics` を適用。アカウント画面だけの個別指定を共通設定へ移行した。
- 利用者の実機確認で、アカウント画面の最下部で発生していた引っ張りバウンスが解消したことを確認。ほかの画面にも共通設定を適用済み。履歴画面の引き下げ更新など、個別の操作は引き続き実機確認する。
- Web版に外部アカウント削除ページ `delete-account.html` を開発ブランチとGitHub Pagesの既定ブランチ `main` に追加し、両方のトップページからリンクした。本人のメールアドレス・パスワードで認証後、JWT必須の `delete-account` Edge Functionを呼び出す構成。GitHub Pages上のHTTPS URLが実際に公開・動作していることは未検証のため、Play Console登録前に確認する。
- 既存の `docs/PRIVACY_POLICY_DRAFT.md` を公開前ドラフトとして維持。運営者情報、連絡先、保存期間、国外移転・委託先、匿名投稿の削除受付など未確定項目があるため、公開ポリシーとしては未完成。
- 最新スクロール修正コミット：`b8e70a5cb174ca7a5e8c114b483f36739a0d6a09`。CI run `48528729667` はDart解析、Flutterテスト、Androidネイティブインストーラーテスト、課金Edge Function型チェック、AAB・QA APKビルド、成果物アップロードまで全て成功。QA APK artifact `16398034254`、AAB artifact `16397437961`（GitHub Actions上で2026-12-24まで保管）。ダウンロードしたZIPを展開し、APK/AABともZIP整合性検査に成功。APK SHA-256 `4ba0cf9fd276ff70632ebb3ea77839d9cbaf9c4ba795ede57e0c0d09e98dcf3c`、AAB SHA-256 `3b8f6e03ce067459009c109d054bcdcb0e17872042bb0f2fd84bfc5f7d96a86f`。いずれもCIのデバッグ署名を使う検証用成果物であり、Google Play用アップロード鍵の署名済み成果物ではない。
- Android生成設定は minSdk 29、compileSdk 36、targetSdk 36。2026年8月31日以降のGoogle Play新規アプリ要件（Android 16 / API 36以上）に合わせている。
- 新規の個人開発者アカウント（2023年11月13日以降に作成）に該当する場合、製品版公開申請前にクローズドテストで12人以上が連続14日間オプトインする要件がある。アカウント種別と作成日はPlay Consoleで確認する。

### 追加で必要な公開前確認
- [ ] `https://yongtai089-ops.github.io/call-guard--/delete-account.html` を実際に開き、ログイン・削除確認・削除結果表示をテスト用アカウントで確認
- [ ] 上記URLをPlay Consoleのアカウント削除URL欄へ登録
- [ ] プライバシーポリシーの未確定項目を埋め、公開可能なHTTPSページとして掲載し、アプリ内・Play Consoleの両方から参照可能にする
- [ ] GitHub Pagesの公開元ブランチ・反映状態を確認
- [ ] クローズドテスト要件が適用されるアカウントか確認し、該当する場合は12人・14日間のテストを実施


### 成果物の保管先
- QA APK（端末テスト専用）：GitHub Actions run 48528729667 / artifact 16398034254
- AAB（ビルド検証専用・Play Consoleへ未提出）：GitHub Actions run 48528729667 / artifact 16397437961
- GitHub Actionsの成果物は2026-12-24に期限切れ予定。必要な場合は期限前に保管する。
