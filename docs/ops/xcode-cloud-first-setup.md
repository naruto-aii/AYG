# Xcode Cloud を初めてつなぐ手順

対象: Xcode に慣れていない人。カロナビ（バンドル ID `com.narutoaii.ayg`）の iOS アプリ。

この文書の操作は、次の Apple 公式ページで確認した内容だけを書いています。

- [Configuring your first Xcode Cloud workflow](https://developer.apple.com/documentation/xcode/configuring-your-first-xcode-cloud-workflow)
- [Writing custom build scripts](https://developer.apple.com/documentation/xcode/writing-custom-build-scripts)
- [Environment variable reference](https://developer.apple.com/documentation/xcode/environment-variable-reference)
- [Sharing environment variables across Xcode Cloud workflows](https://developer.apple.com/documentation/xcode/sharing-environment-variables-across-xcode-cloud-workflows)
- [Setting the next build number for Xcode Cloud builds](https://developer.apple.com/documentation/xcode/setting-the-next-build-number-for-xcode-cloud-builds)

秘密の値は、この文書にもリポジトリにも書きません。

## 先に知っておくこと

- 最初のワークフローは Xcode で作ります。App Store Connect だけでは最初の接続はできません。
- リポジトリには `ios/ci_scripts/ci_post_clone.sh` があります。Xcode Cloud は、Xcode プロジェクトと同じ階層の `ci_scripts` にあるこの名前のスクリプトを、clone の直後に自動で実行します。
- スクリプトは値をログに出しません。環境変数は Secret（Keep value redacted）にしてください。
- 審査への提出は、この接続だけでは始まりません。提出は社長の確認のあとです。

## 1. Mac で Xcode を開く

1. Mac に Xcode を入れる。
2. このリポジトリを Mac に置く。
3. `ios/Runner.xcworkspace` を Xcode で開く。`Runner.xcodeproj` ではなく workspace を開く。

## 2. Archive できるスキームか見る

1. メニューの Product → Scheme → Edit Scheme を開く。
2. 左の Build を選ぶ。
3. Runner の Archive にチェックがあることを確認する。

Apple の説明では、Xcode Cloud でビルドする製品は、スキームの Archive が選ばれている必要があります。

## 3. 最初のワークフローを作る

1. 右側の Report navigator を開く（吹き出しのアイコン）。
2. Cloud のボタンを押す。
3. Get Started を押す。
4. 製品の一覧から、カロナビ（`com.narutoaii.ayg`）を選んで Next。
5. チームを聞かれたら、TestFlight と App Store に出すチームを選ぶ。
6. Review Workflow で Edit Workflow を押し、スキームが Runner で、Archive になっていることを見る。問題なければ保存する。
7. Next を押し、Grant Access で GitHub の `naruto-aii/AYG` へのアクセスを許可する。
8. App Store Connect にアプリの記録が無ければ、Xcode の案内に従って作る。すでにあれば自動で使われる。
9. ブランチを選び、Start Build を押す。

最初のビルドは、環境変数がまだ無いと `ci_post_clone.sh` で止まります。止まったら、次の節で変数を入れてから、もう一度 Start Build します。

## 4. 環境変数を入れる

値は手元の秘密の保管場所から貼る。チャットやこの文書には書かない。

Xcode で入れる場合:

1. Report navigator の Cloud ボタンを押す。
2. プロジェクト名を Control-クリックし、Manage Environment Variables を選ぶ。
3. 左下の Add を押す。
4. 名前を入れ、値を貼る。
5. Secret の「Keep value redacted」にチェックを入れる。
6. Next を押し、使うワークフローを選んで Save。

App Store Connect で入れる場合:

1. App Store Connect に入り、カロナビのページを開く。
2. Xcode Cloud タブを開く。
3. 左の Settings を開く。
4. Shared Environment Variables の Add を押す。
5. 名前と値を入れ、Secret にチェックを入れる。
6. Next を押し、ワークフローを選んで Save。

### 必ず入れる名前

| 名前 | 用途 |
|---|---|
| `SUPABASE_URL` | Supabase の URL。`https://` で始まり、末尾に `/rest/v1` を付けない |
| `SUPABASE_ANON_KEY` | Supabase の公開キー |
| `GOOGLE_WEB_CLIENT_ID` | Google の Web クライアント ID |
| `GOOGLE_IOS_CLIENT_ID` | Google の iOS クライアント ID。Web と同じプロジェクト |
| `OFF_CONTACT_EMAIL` | Open Food Facts へ送る連絡先メール |

### 任意の名前

空なら、アプリに入っている既定の URL を使います。

| 名前 | 用途 |
|---|---|
| `TERMS_URL` | 利用規約 |
| `PRIVACY_URL` | プライバシーポリシー |
| `SUPPORT_URL` | サポート |
| `ACCOUNT_DELETION_URL` | アカウント削除の案内 |
| `TOKUSHOHO_URL` | 特定商取引法に基づく表記 |

`CALONAVI_TEST_PURCHASE` は入れない。入れると、購入せずに有料機能が開くビルドになります。

## 5. ビルド番号

Xcode Cloud のビルド番号は、最初は 1 から増えます。iOS では、新しいバージョン文字列なら、前のバージョンより小さいビルド番号でも App Store Connect は受け付けます。公開中の 1.0.0 はビルド 13 です。今回の版は 1.0.1 です。

番号を 14 以上から始めたい場合だけ、Admin または App Manager が次を行います。

1. App Store Connect でカロナビのページを開く。
2. Xcode Cloud タブの Settings を開く。
3. Build Number タブを開く。
4. Next Build Number の Edit を押し、次の番号を入れて保存する。

`ci_post_clone.sh` は、Xcode Cloud の `CI_BUILD_NUMBER` を Flutter のビルド番号に使います。

## 6. TestFlight まで

1. ワークフローの Archive が成功することを確認する。
2. 必要なら、ワークフローの Post-Action で TestFlight への配布を足す。
3. ビルドが TestFlight に上がったら、社長へ「申請していいですか」と確認する。
4. 了承のあとだけ、`tool/asc_submit/submit.py` を `--submit` 付きで実行する。`--submit` が無い実行は dry-run で、App Store Connect は変わらない。

審査提出スクリプトが読む環境変数（値は置かない）:

- `ASC_ISSUER_ID`
- `ASC_KEY_ID_ADMIN`
- `ASC_PRIVATE_KEY_ADMIN`

## 7. 失敗したとき

1. Xcode の Report navigator で、失敗したビルドを開く。
2. Logs を開く。
3. `ci_post_clone.sh` のログに、足りない環境変数の名前だけが出ていないか見る。値は出ない。
4. App Store Connect の Xcode Cloud タブからも、同じビルドの Logs を開ける。
