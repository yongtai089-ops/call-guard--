# Androidアップロードキーの設定

Google Playへ提出するAABは署名が必要です。GitHub Actionsは、以下の4つのRepository Secretがすべて設定されている場合だけAABを署名します。未設定なら検証用の未署名AABを生成します。

## 1. アップロードキーを作成

信頼できるPC上でJDKの`keytool`を実行します。パスワードは長く推測困難なものを設定し、パスワードマネージャーに保存してください。

```bash
keytool -genkeypair -v -keystore call-guard-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias callguard
```

入力を求められたキーストアパスワードとキーのパスワード、aliasを安全に保管してください。キーストアは複数の安全な場所にバックアップし、GitHubへファイルとしてコミットしないでください。

## 2. Base64文字列を作成

macOS / Linux:
```bash
base64 < call-guard-upload.jks | tr -d '\n'
```

Windows PowerShell:
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("call-guard-upload.jks"))
```

出力された文字列は秘密情報です。チャットや公開Issueに貼り付けないでください。

## 3. GitHub Secretsへ登録

GitHubリポジトリの **Settings → Secrets and variables → Actions → New repository secret** で、次の4つを登録します。

| Secret名 | 値 |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Base64化したJKS全体 |
| `ANDROID_KEYSTORE_PASSWORD` | キーストアパスワード |
| `ANDROID_KEY_ALIAS` | `callguard` |
| `ANDROID_KEY_PASSWORD` | キーのパスワード |

設定後、Android build workflowを再実行すると、release AABが署名されます。Actionsのログには秘密値を出力しない設定です。

## 4. Google Play App Signing

初回公開時はGoogle Play App Signingを有効にし、上記キーはアップロードキーとして扱うことを推奨します。アップロードキーを紛失した場合の更新手続きが必要になることがあるため、必ずバックアップを保管してください。

**注意:** 既にGoogle Play Consoleでこのパッケージのアップロードキーを登録済みの場合、新しいキーを勝手に作らず、Consoleに登録済みのキーを使用してください。
