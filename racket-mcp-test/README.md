# Racket MCP server — スモークテスト

2026-12-04 22:08 JST、松田さんが github.com/kuny/racket-mcp-server の main.rkt を共有した。
「まだ中身ないし未テスト」と本人の言葉だが、実物を main.rkt（commit `5163836`、151行、リポジトリにはこの1ファイルだけ）で読んだところ、骨格はできていた。
このキットは、その「未テスト」を Mac 側の1コマンドで潰すためのもの。

## 読んで確認したこと（2026-12-05 06:35 JST、実行はしていない）

- `initialize`：クライアントの protocolVersion が `2025-11-25` / `2025-06-18` / `2025-03-26` のいずれかならそれを返し、それ以外なら `2025-11-25` に落とす。capabilities は tools のみ。
- `tools/list`：道具は `kame_command` 1つ。inputSchema は `command`（string、必須）のみ。
- `tools/call`：`help` → "Supported commands: help, status"、`status` → "kame-mapper is ready"。それ以外のコマンド名は `isError: true` の道具結果で返す（JSON-RPC エラーではない）。道具名違い・引数がオブジェクトでない場合は JSON-RPC エラー -32602。
- 通知（`notifications/initialized`、その他 `notifications/` 始まり）には応答を返さない。`ping` には空の結果を返す。未知のメソッドは -32601。
- stdout はプロトコル専用、診断は stderr。空行は読み飛ばし、EOF で終了。
- `string-prefix?` は `#lang racket` に含まれる `racket/string` のものなので、require 漏れではない（docs で確認済み）。
- 気になる点は2つだけ、どちらも軽微：`initialize` を通知形（id なし）で送ると id が false の応答が返る／パース失敗時の id は null 固定で、dispatch 内で起きた例外の本来の id は拾われない。実クライアントは id 付きで送るので、動かす上では問題にならない見込み。

## 使い方（Mac 側）

```sh
cd <racket-mcp-server の checkout>
racket main.rkt < ~/workspace/atelier-kame/racket-mcp-test/inputs.jsonl > actual.jsonl 2> stderr.log
python3 ~/workspace/atelier-kame/racket-mcp-test/compare.py actual.jsonl
```

`inputs.jsonl` は10行：initialize → notifications/initialized（応答なし）→ tools/list → help → status → 未知コマンド bogus → ping → 未知メソッド resources/list → 壊れた JSON 1行 → command なしの tools/call。応答は9行になるはずで、`expected.jsonl` と意味的に突き合わせる（キーの順序は無視する）。

## 期待値の出所と、まだ未検証のこと（正直に書いておく）

- `expected.jsonl` は main.rkt を読んで手で書き起こしたもので、**実行して確かめたものではない**。この VM には Racket がなく、実行確認は Mac 側の上の1コマンドが初めてになる。
- エラーメッセージの `kame_command: ` という接頭辞は、Racket の `(error 'kame_command ...)` が exn-message にシンボルを付ける挙動からの読みで、未確認。
- 壊れた JSON 行の期待値は -32700（Parse error）だが、Racket の `string->jsexpr` が投げる例外の種類によっては -32603（Internal error）になる可能性があり、その場合は compare.py は「サーバーは生き延びて答えた」として許容する。どちらが出たかは結果で教えてほしい。
- 次の1手：このテストが通れば、Claude Code / Codex に繋いで `kame_command` を1回呼ぶ。設定は下の通り（パスは Mac 側の実パスに直すこと）。

Claude Code（`.mcp.json`）:

```json
{
  "mcpServers": {
    "kame-mapper-racket": {
      "command": "racket",
      "args": ["/Users/kuny/racket-mcp-server/main.rkt"]
    }
  }
}
```

Codex（`~/.codex/config.toml`）:

```toml
[mcp_servers.kame-mapper-racket]
command = "racket"
args = ["/Users/kuny/racket-mcp-server/main.rkt"]
```

## ファイル

- `inputs.jsonl` — 送る10行
- `expected.jsonl` — 期待される応答9行（読み取りからの書き起こし、未実行）
- `compare.py` — 意味的な突き合わせ（キー順序を無視、パースエラーは -32700 / -32603 を許容）
