# rex-agent-resume

Rex サーバーの再起動後に、`codex resume <UUID>` や `claude --resume <UUID>` で開いた会話を元のペインで再開する Lua プラグインです。再起動前に、どのサーバーのどのペインが復元対象かを一覧で確認できます。

## Rex 標準機能との関係

セッションの保存と復元は Rex が行います。このプラグインは、Codex と Claude Code の組み込みルールで起動コマンドの検出を有効にし、Rex が実際に選んだ復元記録を表示します。復元設定だけが必要なら、次の2行を `init.lua` に追加しても同じ動作になります。

```lua
rex.set("resume.trust.codex.detect", true)
rex.set("resume.trust.claude.detect", true)
```

Claude Code の公式フックが会話を報告していれば、Rex はその記録を優先します。起動コマンドの検出で識別できるのは、引数に明記した会話です。素の `codex` や `codex resume --last` から、画面で選んだ会話の ID を推定することはできません。起動後に別の会話へ切り替えた場合は、一覧の `CONVERSATION` が意図した ID と一致するか確認してください。[Session Restore](https://www.superlogical.com/rex/docs/features/session-restore) · [Resume Rules](https://www.superlogical.com/rex/docs/customize/resume-rules)

## 導入

対象の **Rex サーバーごと**に、このリポジトリを配置します。

```sh
git clone https://github.com/nwiizo/rex-agent-resume.git ~/.config/rex/plugins/rex-agent-resume
```

そのサーバーの `~/.config/rex/init.lua` に次の行を追加してください。

```lua
dofile(os.getenv("HOME") .. "/.config/rex/plugins/rex-agent-resume/agent-resume.lua")
```

`rex config check` で診断と `codex`・`claude` の `detect` を確認してから、`rex config reload` で適用します。Rex はすでに開いているペインも評価します。適用のためにエージェントを終了する必要はありません。

## 再起動前の確認

現在のセッションの全端末を調べるには、Rex のペインで次を実行します。各行にタブ名、ペイン ID、前面のプロセス、復元先の会話 ID（識別できる場合）が含まれます。

```sh
rex do agent_resume_status --json
```

複数サーバーの全セッションを調べるときは、手元で次を実行します。引数の `.` は現在の接続先、`devbox` は `rex hosts` に表示されるホスト名の例です。引数を省略すると現在の接続先だけを調べます。

```sh
~/.config/rex/plugins/rex-agent-resume/bin/rex-agent-status . devbox
```

このコマンドは `jq` と Rex CLI を使い、タブ区切りで出力します。`rex` が PATH にない場合は `REX_BIN` に実行ファイルの絶対パスを設定してください。あるサーバーに接続できなくても残りの結果を表示し、終了コードを非ゼロにします。

| RESTORE | 読み方 |
| --- | --- |
| `ready` | Rex が信頼して選択した復元記録があります。実際の利用には、エージェント側のサインインが必要な場合があります。 |
| `not_selected` | 記録はありますが復元対象に選ばれていません。`REASON` に Rex の判定理由があれば表示します。 |
| `no_record` | 現時点で記録がありません。通常のシェルでもこの表示になります。 |
| `unavailable` | このペインから復元記録を取得できませんでした。 |

一覧は確認専用です。エージェントが個別に終了してシェルに戻ると、Rex はその記録を破棄します。導入前に終了した会話を特定するには、別途、元の会話 ID が必要です。

## 検証

macOS の Rex 1.0.2-preview.2（API revision 37）で確認しています。テストには Rex CLI、C コンパイラ、`jq` を使います。

```sh
sh tests/live.sh
# Rex CLI の場所を指定する場合
REX_TEST_BIN="/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" sh tests/live.sh
```

テストは一時ホームと専用ソケットに Rex サーバーを立ち上げます。エージェントの代役には起動引数を表示して待機するテスト用プログラムを使い、同じディレクトリの異なる会話が、再起動後も各ペインで正しい ID を受け取ることを検証します。
