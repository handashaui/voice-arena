# va-bus v1

Protocol name: **va-bus**.
Version: **1**.
Codec: UTF-8 JSON.

This file is the human-readable wire spec.
`skills.json` is the skill catalog the game loads at runtime.
`personas.json` is the playable character library (stats, locomotion, kit, system prompt).
`tools.json` is the OpenAI function-calling table the Python controller binds to.
The four files must stay mutually consistent.
New skills are rows in `skills.json`, never new message types or verbs.
New playable characters are rows in `personas.json`. The controller selects one with `--persona` and sends that id on `hello`.

Feel numbers (move bands, jump cap, fireball speed, charge/rest) live in `docs/params.md`.
When a documented default in this file disagrees with `docs/params.md` on a combat value, patch this file.

Transcribed from the va-arch-1 scout report.
One catalog rule stays: fireball `knockback` is the catalog row (`120` in v1), while the omitted-field default for any skill is `0`.

## Transports

Both transports are in v1.
The same envelope objects travel over either channel.
Action/state handling is transport-agnostic.

- **stdio:** NDJSON. One object, then `\n`. No pretty-print. Logs go to **stderr**.
- **websocket:** one JSON object per **text** frame. Binary frames are a protocol error.

stdio (local dev):

- Python is the parent.
- It spawns `godot --path game -- --bus=stdio`.
- Python writes actions/speech to the child's stdin.
- Python reads state/ack from the child's stdout.
- Godot reads stdin off the main thread and never blocks physics on the bus.

websocket (real-time, and the PvP path):

- Godot listens on `127.0.0.1:9080` by default (`--bus=ws --port=9080`).
- Python is the client (`ws://127.0.0.1:9080`).
- Godot never awaits the socket.
- On `STATE_CLOSED`, Godot keeps ticking and accepts a new client.
- Python reconnects with exponential backoff (0.2s, 0.5s, 1s, 2s, cap 2s) and re-sends `hello`.

The game never blocks on the controller.
The controller never waits on an ack before sending the next action.

Both sides ignore unknown fields.
Both sides reject a missing `v` or `type`.
`v` must be `1` or the receiver sends `error` with `code: "bad_version"` and ignores the rest.

## Coordinate space and time

- 2D Cartesian.
- Origin: top-left of the arena, matching Godot 2D (`Node2D.position`).
- `+x` right, `+y` down.
- Unit: **pixel**. 1 world unit = 1 pixel at camera zoom 1.
- Arena default: `w=1280`, `h=720`. Reported in every `state` so the controller does not hardcode it.
- Positions are floats. Round-trip at 0.01 px is enough.
- Directions are **not** required to be unit length on the wire. The game normalizes. `(0,0)` is invalid for a direction.
- Physics tick: 60 Hz. `time_scale = 1.0` always. No pause, no slow-mo.
- `tick` is the Godot physics frame count (`Engine.get_physics_frames()`): monotonic u64, starts at 0 on boot.
- `t_ms` is Unix epoch milliseconds from the sender's clock. Do not use it for gameplay. Use `tick`.
- State snapshots are **throttled to 20 Hz** (every 3 physics ticks). The world still steps at 60 Hz.
- Snapshots are **full**, not deltas.

## Envelope

Every message is this object:

```json
{
  "v": 1,
  "type": "hello",
  "id": "c-000001",
  "tick": 0,
  "t_ms": 1756560000000,
  "payload": {}
}
```

| Field | Who sets | Required | Meaning |
| --- | --- | --- | --- |
| `v` | sender | yes | Protocol version. Integer `1`. |
| `type` | sender | yes | One of the types below. |
| `id` | sender | yes | Correlation id. String. Controller uses `c-<seq>`. Game uses `g-<seq>`. An `ack` **reuses the action's `id`**. |
| `tick` | game | on game→controller | Physics frame when the game produced the message. Controller may omit. |
| `t_ms` | sender | yes | Unix ms, diagnostic only. |
| `payload` | sender | yes | Object. May be empty. |

The envelope example above includes `tick` for illustration.
Controller→game messages may omit `tick`.

`type` values:

| type | direction | payload |
| --- | --- | --- |
| `hello` | controller → game | bind + protocol |
| `hello_ok` | game → controller | bind result + arena |
| `state` | game → controller | world snapshot |
| `action` | controller → game | one verb |
| `ack` | game → controller | accept/reject of one action |
| `speech` | controller → game | creature line (text only) |
| `error` | either | fatal/protocol error (not an action reject) |
| `ping` | either | keepalive |
| `pong` | other | echo `id` |

## Handshake

Controller sends:

```json
{
  "v": 1,
  "type": "hello",
  "id": "c-000001",
  "t_ms": 1756560000000,
  "payload": {
    "role": "controller",
    "protocol": 1,
    "actor": "c1",
    "persona": "fox"
  }
}
```

Game replies:

```json
{
  "v": 1,
  "type": "hello_ok",
  "id": "c-000001",
  "tick": 12,
  "t_ms": 1756560000010,
  "payload": {
    "role": "game",
    "protocol": 1,
    "actor": "c1",
    "persona": "fox",
    "personas": ["fox", "owl", "weasel"],
    "tick_hz": 60,
    "state_hz": 20,
    "arena": {"w": 1280, "h": 720, "origin": "top_left", "y_down": true, "unit": "px"}
  }
}
```

Rules:

- `actor` is the creature this connection is allowed to command.
- Default 1v1: `c1` is the player creature, `e1` is the opponent.
- If `actor` is omitted, game binds the first unbound creature.
- If `actor` is unknown or already bound to a live connection, `error` with `code: "bind_failed"`.
- `persona` is optional. Default `"fox"`. The game loads that row from `personas.json` and applies `stats` / `locomotion` / `skills` to the bound actor.
- `hello_ok` echoes `persona` and may include `personas` (id list the game loaded).
- Unknown `persona` id → `error` with `code: "unknown_persona"`. The game does not bind.
- Until `hello_ok`, the game ignores `action` / `speech`.
- After bind, the game starts sending `state`.
- Reconnect: a new `hello` with the same `actor` steals the bind. The old socket is closed. World is not reset. A different `persona` on reconnect rebinds the kit and refills hp/mp to the new maxima.

## World-state report (`type: "state"`)

Game → controller, 20 Hz, full snapshot.

```json
{
  "v": 1,
  "type": "state",
  "id": "g-000840",
  "tick": 840,
  "t_ms": 1756560001400,
  "payload": {
    "dt": 0.0166667,
    "arena": {"w": 1280, "h": 720, "origin": "top_left", "y_down": true, "unit": "px"},
    "entities": [
      {
        "id": "c1",
        "type": "creature",
        "team": 0,
        "pos": [200.0, 360.0],
        "vel": [200.0, 0.0],
        "facing": [1.0, 0.0],
        "hp": 80.0,
        "hp_max": 100.0,
        "mp": 35.0,
        "mp_max": 50.0,
        "state": "moving",
        "charge": 0.0,
        "cd": {"fireball": 0.4},
        "persona": "fox",
        "fly": false,
        "jump": true
      },
      {
        "id": "e1",
        "type": "creature",
        "team": 1,
        "pos": [980.0, 360.0],
        "vel": [0.0, 0.0],
        "facing": [-1.0, 0.0],
        "hp": 100.0,
        "hp_max": 100.0,
        "mp": 50.0,
        "mp_max": 50.0,
        "state": "idle",
        "charge": 0.0,
        "cd": {},
        "persona": "",
        "fly": false,
        "jump": false
      },
      {
        "id": "p-42",
        "type": "projectile",
        "kind": "fireball",
        "owner": "c1",
        "team": 0,
        "pos": [340.0, 360.0],
        "vel": [400.0, 0.0],
        "facing": [1.0, 0.0],
        "hp": 1.0,
        "hp_max": 1.0,
        "mp": 0.0,
        "mp_max": 0.0,
        "state": "moving",
        "radius": 14.0,
        "damage": 16.0,
        "ttl": 1.15
      },
      {
        "id": "wall-n",
        "type": "obstacle",
        "pos": [640.0, 8.0],
        "vel": [0.0, 0.0],
        "facing": [0.0, 1.0],
        "hp": 0.0,
        "hp_max": 0.0,
        "mp": 0.0,
        "mp_max": 0.0,
        "state": "idle",
        "size": [1280.0, 16.0]
      }
    ]
  }
}
```

### Entity object (every entity)

| Field | Type | Always | Meaning |
| --- | --- | --- | --- |
| `id` | string | yes | Stable id for the lifetime of the entity. |
| `type` | string | yes | `creature` \| `projectile` \| `obstacle` \| `pickup` |
| `team` | int | creatures, projectiles | `0` player, `1` opponent, `-1` none |
| `pos` | `[x,y]` float | yes | Center, pixels, top-left origin |
| `vel` | `[x,y]` float | yes | px/s |
| `facing` | `[x,y]` float | yes | Unit-ish look direction |
| `hp` | float | yes | `0` if N/A |
| `hp_max` | float | yes | `0` if N/A |
| `mp` | float | yes | 蓝量. `0` if N/A |
| `mp_max` | float | yes | `0` if N/A |
| `state` | string | yes | See table below |

The controller must treat ids as opaque strings.
Conventional ids: creatures `c1`, `e1`, …; projectiles `p-<n>` monotonic; obstacles `wall-*`.

### `state` enum (creature)

| value | 中文 | Meaning |
| --- | --- | --- |
| `idle` | 待机 | Not moving, not charging, not resting |
| `moving` | 移动 | Has a move intent |
| `charging` | 蓄力 | Charge meter filling |
| `resting` | 休息 | Regen, locked out of move/cast |
| `casting` | 施法 | Wind-up of a skill (readable telegraph) |
| `stunned` | 硬直 | Hitstun. Controller actions queue-fail with `busy` |
| `dead` | 倒下 | `hp <= 0`. Actions fail with `dead` |

Projectile `state` is `moving` or `dead` (about to free).
Obstacle `state` is `idle`.

### Per-type extra fields

**creature**

| Field | Type | Meaning |
| --- | --- | --- |
| `charge` | float 0..1 | 蓄力进度. 0 when not charging |
| `cd` | object string→float | Remaining cooldown seconds keyed by skill id |
| `persona` | string | Bound persona id. Empty if none. Unknown fields remain ignored. |
| `fly` | bool | `locomotion.fly` from the persona row |
| `jump` | bool | `locomotion.jump` from the persona row. No `jump` verb: `move` with mostly `-y` hops (cap 120 px). |

**projectile**

| Field | Type | Meaning |
| --- | --- | --- |
| `kind` | string | Skill id that spawned it (`fireball`, …) |
| `owner` | string | Entity id of the caster |
| `radius` | float | Hit radius, px |
| `damage` | float | Damage applied on hit |
| `ttl` | float | Seconds of lifetime left |

**obstacle**

| Field | Type | Meaning |
| --- | --- | --- |
| `size` | `[w,h]` | Axis-aligned box |

## Control actions (`type: "action"`)

Controller → game.
One verb per message.
Do not batch verbs in one payload.
The LLM may emit several tool_calls in one turn; the controller sends them in order as separate `action` messages.

```json
{
  "v": 1,
  "type": "action",
  "id": "c-000014",
  "t_ms": 1756560002100,
  "payload": {
    "verb": "move",
    "epoch": 3,
    "actor": "c1",
    "x": 640.0,
    "y": 200.0
  }
}
```

Shared action fields:

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `verb` | string | yes | One of `move`, `stop`, `charge`, `rest`, `cast` |
| `epoch` | int | yes | Controller generation. Game **echoes** it on ack. Game does **not** drop stale epochs. The controller does. |
| `actor` | string | no | Defaults to the hello bind |

Game applies an accepted action on the **next physics tick**.
It does not rewind.

`cast` is the **only** skill verb.
A skill is selected by name + params, not a new verb.

### Verb: `move`

Move the actor toward a point **or** along a direction.
Exactly one of (point, direction) must be present.

Point (go to a place: 冲向敌人, 去那个点):

```json
{"verb": "move", "epoch": 3, "x": 640.0, "y": 200.0}
```

A point on the arena clamp (`x=0`, `y=0`, the far wall) is treated as a **short burst** toward that edge, not a run to the wall.
Voice "go left / jump" must not be encoded as the opposite wall.

Direction is a **short burst** (~140 px at persona `move_speed`), then stop.
It is not "keep going until `stop` or the clamp".

```json
{"verb": "move", "epoch": 3, "dx": 1.0, "dy": 0.0}
```

If `dx,dy` is mostly **-y** (up) and the bound persona `jump` is true, the game hops:
timed `-y` impulse, `JUMP_HEIGHT_MAX` 120 px, `HOP_GRAVITY` 1600, then back down.
Persistent `-y` velocity with no gravity is forbidden (it slams the north wall).
Owl (`fly`, no `jump`) still gets a short vertical burst, not a hop.

```json
{"verb": "move", "epoch": 3, "dx": 0.0, "dy": -1.0}
```

Optional `speed` (px/s) overrides the bound creature's persona `move_speed` (fox / v1 default `200`).
Clamped to `[0, 300]`.
Bands, burst distance, hop cap: `docs/params.md`.
There is still no `jump` verb; hop is `move` semantics.

A new `move` replaces the previous move intent (latest-command-wins).
`move` cancels `charging` and `resting`.

### Verb: `stop`

```json
{"verb": "stop", "epoch": 3}
```

Clears move intent.
Velocity goes to 0 on the next tick.
Does not cancel `charging` or `resting`.

### Verb: `charge` (蓄力)

```json
{"verb": "charge", "epoch": 3, "on": true}
```

`on: true` enters `charging`.
`on: false` exits to `idle` (charge meter stays until a `cast` consumes it or 2s idle decay, game-side).
`charge` cancels `moving` and `resting`.
Illegal while `dead` or `stunned`.

### Verb: `rest` (休息)

```json
{"verb": "rest", "epoch": 3, "on": true}
```

`on: true` enters `resting`.
`on: false` exits to `idle`.
`rest` cancels `moving` and `charging` (charge meter dumped).
While `resting`, `move` and `cast` are rejected with `busy`.
A new `rest {on:false}` or `charge` or (after rest ends) `move` is the way out.
Regen rates are game-side (+15 hp/s, +20 mp/s; `docs/params.md`).
Heavy `cast` also needs catalog `min_charge`.
Not on the wire.

### Verb: `cast` (spawn a skill / projectile)

```json
{
  "verb": "cast",
  "epoch": 3,
  "skill": "fireball",
  "origin": "self",
  "aim": {"dx": 1.0, "dy": 0.0},
  "proj": {
    "speed": 400,
    "damage": 16,
    "lifetime": 2.8,
    "radius": 14,
    "mp_cost": 12,
    "pierce": 0,
    "homing": false,
    "windup": 0.45
  }
}
```

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `skill` | string | yes | Catalog id. Unknown id → ack `unknown_skill`. Known id not in the bound persona's kit → ack `not_learned`. |
| `origin` | `"self"` or `[x,y]` | no | Default `"self"` = actor center + 32 px along facing |
| `aim` | object | yes | Exactly one of: `dx,dy` direction; `x,y` target point; `entity` id to aim at now (not homing unless `proj.homing`) |
| `proj` | object | no | Overrides merged onto the catalog row |

Cast while `resting` or `stunned` or `dead` → `busy` / `dead`.
Cast while `moving` is allowed (fireball from current pos).
Cast while `charging` is allowed and consumes the charge if the gate passes.

Charge gate (game-side, not a new verb): catalog `min_charge` (fireball and tornado are `0.5`).
`cast` with `actor.charge` below that is rejected `insufficient_charge`.
The meter is not consumed on reject.
Numbers: `docs/params.md`.

Charge bonus (game-side, not on the wire): if the gate passes and `actor.charge > 0`, `damage *= (1 + charge)` and charge resets to 0.
Full meter is 2× damage.

## Projectile / skill descriptors

Each `skills.json` row has a `kind`. `cast` stays the only skill verb.

| `kind` | Skills | Execution |
| --- | --- | --- |
| `projectile` | `fireball`, `spark`, `tornado`, `gust`, `dart` | Traveling hit circle. Same path as v1 fireball. Opposite-team shots of similar power fizzle both; see clash below. |
| `melee` | `iron_claw`, `flurry` | Short-lived hitbox at the caster. No traveling bullet. `hits` > 1 pulses the same target. |
| `dash` | `eagle_strike`, `dash_cut` | Timed velocity toward aim. `eagle_strike` lasts **3.0s**; a hit stops the dash and applies `up_speed` on **-y** (up; +y is down). A miss applies that same kick at t=3s. `dash_cut` is a short dash, then a melee hit. |

`proj` on the wire is merged onto the catalog row. `cooldown` is catalog-only.

| Field | Type | Omitted default | fireball (`skills.json`) | Meaning |
| --- | --- | --- | --- | --- |
| `kind` | string | `projectile` | `projectile` | `projectile` \| `melee` \| `dash` |
| `name` | string | (id) | 火球术 | Chinese label. Catalog only. |
| `speed` | number px/s | 400 | 400 | Travel or dash speed. Fireball is **2×** fox move (200). |
| `damage` | number | 16 | 16 | HP subtracted on hit (per melee pulse) |
| `lifetime` | number s | 2.8 | 2.8 | Projectile / melee hitbox lifetime |
| `radius` | number px | 14 | 14 | Hit circle |
| `mp_cost` | number | 12 | 12 | Reject `insufficient_mp` if actor.mp < cost |
| `hp_cost` | number | 0 | 0 | Same for hp |
| `pierce` | int | 0 | 0 | Extra projectile hits after the first. 0 = die on first hit |
| `homing` | bool | false | false | If true and `aim.entity` set, steer toward that id each tick |
| `knockback` | number | 0 | 120 | px/s impulse on hit |
| `friendly_fire` | bool | false | false | If false, ignore same `team` |
| `cooldown` | number s | (none) | 0.8 | Catalog only. Remaining time is `cd[skill]` on the creature |
| `windup` | number s | 0 | 0.45 | Casting state time before the skill releases. Copied from the catalog; voice may raise it. |
| `min_charge` | number 0..1 | 0 | 0.5 | Catalog only. `cast` rejected `insufficient_charge` if `actor.charge` is below this. |
| `range` | number px | 0 | (n/a) | Melee reach. `dash_cut` uses it for the follow-up hit. |
| `duration` | number s | 0 | (n/a) | Dash length. `eagle_strike` is 3.0. |
| `hits` | int | 1 | (n/a) | Melee pulses (`flurry` is 3). |
| `up_speed` | number px/s | 0 | (n/a) | `eagle_strike` upward kick (`-y`). Catalog 480 px/s; gravity hop, not a ceiling slam. |

Numbers: `docs/params.md`. Catalog row wins for fireball (`speed` 400, `knockback` 120, `min_charge` 0.5).
The omitted-field default for `knockback` remains `0` for skills that do not set it.
The omitted-field default for `speed` is 400.

Projectile clash (game-side): two **traveling** projectiles on opposite teams whose hit circles overlap.
`power = damage * radius`.
If `max(power) / min(power) <= 1.5`, both fizzle (`state: dead`, then free).
If not similar, the weaker fizzles and the stronger continues.
Same-team shots do not clash.
Melee hitboxes and dashes are not in this band.
Tune the ratio in `docs/params.md` / `game/world.gd` `CLASH_RATIO`.

Adding a skill: append a key to `contracts/skills.json` and, if a persona should know it, add that id to `personas.json`.
No new message type.
The LLM tool description lists known `skill` ids.
The game rejects unknown ids rather than inventing behavior.
A persona may only `cast` ids in its `skills` list.

v1 ships nine skills: `fireball`, `spark`, `iron_claw`, `eagle_strike`, `tornado`, `gust`, `flurry`, `dash_cut`, `dart`.
Feel numbers live in `docs/params.md`.

## LLM tools (`contracts/tools.json`)

This is what the runtime puts in `tools=` and what the voice layer binds to.
Shape matches UserSimulator's OpenAI `type: "function"` objects (`delta.tool_calls[].function.name` / `.arguments`).

Keep it five verbs, orthogonal.
Do not add `move_to` and `move_dir` as two tools.
Do not add `fireball` as a tool.

The LLM tool argument names are a thin mapping onto the wire `action` payload.
They are not a second protocol.

Controller mapping from a tool_call to a wire `action`:

1. `name` → `payload.verb`.
2. `arguments` JSON → payload fields.
3. LLM `cast.tx` / `cast.ty` → wire `aim: {x: tx, y: ty}`.
4. LLM `cast.dx` / `cast.dy` → wire `aim: {dx, dy}`.
5. LLM `speed` / `damage` / `lifetime` / `radius` / `windup` → wire `proj: {…}` (only provided keys).
6. Missing `skill` → the bound persona's first kit id. Callers without a persona (tests) still default to `"fireball"`.
7. Missing aim → actor `facing` (wire `aim: {dx, dy}` from current facing).
8. Allocate `id`, stamp `epoch`.
9. If the controller knows the kit, a `cast` whose `skill` is not in that list is dropped before send.

The runtime advertises only the bound persona's skill ids on the `cast` tool.
Do not add one LLM tool per skill.

The LLM `cast` tool does not expose `origin`, `aim.entity`, `mp_cost`, `hp_cost`, `pierce`, `homing`, `knockback`, or `friendly_fire`.
Those exist on the wire and in `skills.json`.
The controller may set them; the v1 tool table does not ask the model for them.

One LLM turn may yield visible text and zero or more tool_calls.
v1 default is wait-for-orders: no `action` unless the latest player line is a command.
Idle/chat turns may be a rare short line, or silence. Do not ramble. Do not move or cast on your own.
Content deltas stream to TTS.
Tool calls become `action` messages.

## Speech (`type: "speech"`)

Same channel, different `type`.
Not a separate socket, not mixed into `action`, not audio.
Text-only, fire-and-forget.
The game acks nothing.

```json
{
  "v": 1,
  "type": "speech",
  "id": "c-000015",
  "t_ms": 1756560002105,
  "payload": {
    "actor": "c1",
    "text": "看招！",
    "epoch": 3
  }
}
```

Controller rule:

- `speech_start` increments `epoch` and cancels the in-flight reply (and therefore further actions/speech from the old epoch).
- After cancel, do not send leftover `speech` or `action` from the cancelled epoch.
- Send `speech` as soon as the first TTS flush boundary would have fired (punctuation `。！？!?；;` plus first-segment `，,、`).
- Do not wait for TTS audio to finish before sending `action`s.
- Actions go out when the tool_call is parsed, in parallel with TTS.
- TTS PCM stays in Python. It must not ride this bus.

Game rule:

- Show `text` on `actor` (label, 2.5s or until the next `speech`).
- Do not pause gameplay.
- Unknown `actor` → ignore (no `error`).

## Ack and error

Every `action` gets exactly one `ack` with the **same `id`**.

Success:

```json
{
  "v": 1,
  "type": "ack",
  "id": "c-000014",
  "tick": 902,
  "t_ms": 1756560002116,
  "payload": {
    "ok": true,
    "verb": "move",
    "epoch": 3,
    "actor": "c1"
  }
}
```

Reject:

```json
{
  "v": 1,
  "type": "ack",
  "id": "c-000014",
  "tick": 902,
  "t_ms": 1756560002116,
  "payload": {
    "ok": false,
    "verb": "cast",
    "epoch": 3,
    "actor": "c1",
    "code": "insufficient_mp",
    "msg": "mp 35 < 10"
  }
}
```

| `code` | When |
| --- | --- |
| `bad_args` | Missing aim, both point and direction, non-finite number |
| `unknown_verb` | `verb` not in the five |
| `unknown_skill` | `skill` not in catalog |
| `not_learned` | `skill` is in the catalog but not in the bound persona's kit |
| `unknown_entity` | `aim.entity` or `actor` not in world |
| `insufficient_mp` | mp < `mp_cost` |
| `insufficient_hp` | hp < `hp_cost` |
| `insufficient_charge` | `actor.charge` < catalog `min_charge` |
| `busy` | resting/stunned and the verb is not a legal cancel |
| `dead` | actor `hp <= 0` |
| `on_cooldown` | `cd[skill] > 0` |
| `out_of_bounds` | origin outside arena (move-to is clamped, not rejected) |
| `not_bound` | action before `hello_ok` |
| `bad_version` | `v != 1` |

Correlation: controller keeps `id → (verb, epoch, t_sent)` until ack or 1s timeout.
Timeout is a controller log line, not a retry.
The controller does **not** block the LLM/TTS loop on ack.

`error` (not `ack`) is for the bus itself: malformed JSON, binary WS frame, version mismatch on a non-action, bind failure, unknown persona.

```json
{
  "v": 1,
  "type": "error",
  "id": "g-000003",
  "tick": 12,
  "t_ms": 1756560000012,
  "payload": {
    "code": "bind_failed",
    "msg": "actor already bound"
  }
}

`unknown_persona` is an `error` on `hello`, not an `ack`.
```

After a protocol `error` with `code: "bad_version"` the sender must stop.

`bad_version` appears in both tables because an `action` with `v != 1` is rejected with `ack`, while a non-action version mismatch is an `error`.

## ping / pong

Either side may send `ping` every 2s.
The other replies `pong` with the same `id`.
`payload` may be empty.

```json
{"v": 1, "type": "ping", "id": "c-000100", "t_ms": 1756560003000, "payload": {}}
```

```json
{"v": 1, "type": "pong", "id": "c-000100", "tick": 1020, "t_ms": 1756560003004, "payload": {}}
```

Missed pong for 5s: Python closes and reconnects.
Godot does not pause.

## Epoch / latest-command-wins

- One in-flight LLM reply per connection.
- A new user utterance bumps `epoch` and cancels the old reply (TTS abort, no more actions).
- Wire `payload.epoch` is that integer.
- Game applies every well-formed action it receives.
- If a cancelled task still emits an action (race), the controller must drop it **before** send (`if my_epoch != epoch: return`).
- On the game, a later `move` replaces the earlier `move` because there is only one move intent slot.
- Same for `charge` / `rest` booleans.
- `cast` is instant and stacks (two fireballs is legal).

## Conformance

A game implementation is conformant if it:

1. Ticks at 60 Hz regardless of bus state.
2. Emits `state` at 20 Hz after `hello_ok`.
3. Accepts the five verbs and catalog `kind` rows (`projectile`, `melee`, `dash`).
4. Acks every action with the same `id`.
5. Speaks NDJSON on stdio and JSON text frames on WS from the same apply-action / export-state functions.

A controller implementation is conformant if it:

1. Sends `hello` then waits for `hello_ok` before actions.
2. Maps the five OpenAI tools onto `action` messages, with `cast` advertising only the bound persona's skill ids.
3. Sends `speech` for LLM content on the same bus.
4. Drops stale-epoch sends.
5. Reads state without blocking the VAD/ASR loop.
6. Reconnects the WS path without human input.
