# 本番エラーの拾い方（設計のみ）

この文書は設計です。本番のデータベース、Edge Function、Supabase の設定は変えていません。

## いま拾える場所

| 場所 | 何が残るか | いまの状態 |
|---|---|---|
| アプリの `app_error` | Flutter の例外と、プラットフォーム側の致命的エラー。種類、場所、fatal だけ | 同意した端末から `insert_app_events` で `app_events` に入る |
| アプリの `sync_failure` | 同期の表、手順、エラーの種類、未送信件数 | 同じ経路 |
| Supabase のログ | API、Postgres、Edge Function の失敗 | ダッシュボードとログで見られる。この設計では定期取得しない |
| Edge Function | `delete-account`、`app-store-notifications`、`userlog-notify` などの失敗 | 関数のログ。Slack へ出しているのは利用者チェックポイントの 6 種類だけで、エラー通知ではない |
| 利用者からの連絡 | サポート窓口 | 人が読む |

`userlog-notify` は、新規登録、トライアル開始、有料開始、解約、アカウント削除だけを Slack に出します。エラーの検知には使いません。

## 方針

定期的にログを見に行く方式にはしません。失敗が起きたときに、1回だけ通知します。

1. アプリは、これまでどおり `app_error` と `sync_failure` を `app_events` へ送る。
2. `app_events` に、その2種類の行が増えたときだけ、データベースのトリガーが Edge Function を呼ぶ。既存の `userlog-notify` と同じく `pg_net` を使う。
3. 関数は Slack へ短い文を1通出す。利用者 ID、メール、食事の中身、トークンは出さない。出すのは、イベント名、エラーの種類、場所、fatal、件数、アプリの版。
4. 同じ種類が短時間に続いたときは、関数側でまとめる。1件ごとに連投しない。
5. Edge Function 自身の失敗は、Supabase のログドレン、または関数の失敗通知で拾う。アプリのイベントが届かない障害は、アプリのイベントだけでは分からない。
6. 通知を受けたら、人が再現し、直す PR を作る。審査提出は自動ではしない。

## まだやらないこと

- 本番へのトリガー追加、関数の配備、Slack Webhook の新規作成
- `app_events` の列追加
- ポーリング用の定期ジョブ
- エラー文の全文を Slack に出すこと

## 入れるときの順番（承認後）

1. 通知先の Slack Incoming Webhook を、Edge Function の秘密として置く。名前の案は `SLACK_ERROR_WEBHOOK_URL`。値はリポジトリに書かない。
2. 関数を先に配備する。
3. `app_error` と `sync_failure` の INSERT だけで関数を呼ぶトリガーを足す。既存の行は送らない。
4. テスト用の1件で、Slack に1通だけ届くことを見る。

戻すときは、トリガーを外し、そのあと関数を止める。`app_events` の行は残す。
