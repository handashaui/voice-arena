# Battle logs

Append-only JSONL of opponent-trainer decisions, for later post-training.
One object per LLM tick.
Written to `data/battles/<battle_id>.jsonl`.
That glob is gitignored. Do not put secrets in the log (no API keys, no Authorization, no env dumps).

## Fields

| Field | Type | Meaning |
| --- | --- | --- |
| `ts` | int | Unix milliseconds when the decision was logged. |
| `battle_id` | string | Id for this trainer process. Shared by every line in the file. |
| `tick` | int | Game physics frame from the latest `state` envelope (`0` if none yet). |
| `model` | string | Gateway model id, or `fake` for `--fake-llm`. |
| `snapshot` | object or null | Full `state` payload used for this decision (arena + entities). Same world that `compact_world(state, "e1")` read. |
| `messages_tail_or_prompt` | string | The user message actually sent: compact world + the short "tools only" line. System prompt lives in `runtime/trainer_prompt.md` and is not repeated every tick. |
| `tool_calls` | array | LLM tool_calls as parsed (`name` + `arguments`). At most 3. May be empty. |
| `acks` | array | Matching `ack` payloads (`id`, `ok`, `verb`, `epoch`, `actor`, optional `code`/`msg`). |
| `hp_after` | object | Creature id → hp after a short ack wait. |

Extra keys (`actor`, `epoch`) may appear. Treat unknown fields as ignorable.

## Example

```json
{"ts":1756620002100,"battle_id":"a1b2c3","tick":840,"model":"dashscope/qwen3.7-flash","snapshot":{"arena":{"w":1280,"h":720},"entities":[]},"messages_tail_or_prompt":"【战场】\nYOU id=e1 ...\n只输出工具。最多 3 个。","tool_calls":[{"name":"move","arguments":{"dx":-1,"dy":0}},{"name":"cast","arguments":{"skill":"fireball","dx":-1,"dy":0}}],"acks":[{"id":"c-000014","ok":true,"verb":"move","epoch":1,"actor":"e1"}],"hp_after":{"c1":80,"e1":100}}
```
