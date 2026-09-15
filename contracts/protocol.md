# va-bus v1

Protocol name: **va-bus**.
Version: **1** (integer).
Codec: UTF-8 JSON.

This file is the human-readable wire spec.
`skills.json` is the skill catalog the game loads at runtime.
`personas.json` is the playable character library (stats, locomotion, kit, system prompt).
`tools.json` is the OpenAI function-calling table the Python controller binds to.
The four files must stay mutually consistent.
New skills are rows in `skills.json`, never new message types or verbs.
New playable characters are rows in `personas.json`. The controller selects one with `--persona` and sends that id on `hello`.
Object use is one `interact` tool/verb, never a family of `drink` / `smash` / `look` / `comfort`.
Delayed orders are one controller-only tool: `plan_when`. Never a family of `wait` / `dodge` verbs.
Player-owned combos are one controller-only tool: `combine`. Never a family of `fuse` / `learn` / `craft` verbs. The new skill is a catalog row; `cast` stays the only skill verb.
Fox/Kitsu fire-fear is one controller flag (`runtime/fear.py`). Never a `comfort` verb.
Kitsu charge-scared is extra `speech` on an existing dodge `move` (`runtime/scared.py`). Never a `dodge` / `scared` verb.
Fireball willing range is a controller drop of a doomed `cast` (`runtime/reach.py`). Never a `range` verb.
Companion memory is controller-only (`data/memory.json`). Never a family of `remember` / `recall` / `bond` verbs. After `world_event` `match_over`, the controller inspects player orders plus the outcome and injects a short 羁绊 block into the persona prompt.
Desktop file grab is one controller-only tool: `files`. Never a family of `grab` / `mv` / `file_move` verbs. A success is followed by wire `scene`.
Cave <-> desktop is one wire verb: `scene`. Never a family of `enter` / `leave`.

Envelope `v` stays integer `1`.
Receivers still reject any other `v`.
The additive surface on that same integer is documented as **v1.1**: `state.payload.objects[]`, `type: "world_event"`, `interact`, `scene`, `state.payload.scene`, `state.payload.cam`, `state.payload.beat`, `state.payload.trainer`, optional `hello.payload.beat` (calls `play_beat`; not a verb), `objects[]` `kind: "file"`, `scene=desktop` only on beat `home`, try-beat min `fireball` / `flame_dash` and rejected magma/line/full-power overrides, controller-only `combine` / `files`, fox fire-fear, Kitsu charge-scared, fireball willing range, `match_over`, and companion memory.
Unknown fields stay ignored, so a receiver that does not yet read these still accepts the rest of the envelope.
Do not bump `v` for this surface.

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
| `world_event` | game → controller | object / sense / boss cue (v1.1) |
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
- `beat` is optional. If set to a tutorial beat id (`meet` `try` `exit1` … `home`), the game runs `play_beat`. Beats stay scene service; this is not a new `type` or verb.
- `hello_ok` echoes `persona` and may include `personas` (id list the game loaded).
- Unknown `persona` id → `error` with `code: "unknown_persona"`. The game does not bind.
- Until `hello_ok`, the game ignores `action` / `speech`.
- After bind, the game starts sending `state`. v1.1 may also send `world_event`.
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
    ],
    "objects": [],
    "scene": "cave",
    "cam": "pocket_tight",
    "beat": "meet"
  }
}
```

`payload.scene` is v1.1 additive (`cave` default, `desktop` after `verb: "scene"`).
`payload.cam` is v1.1 additive: the live camera recipe (`pocket_tight` \| `pull_out` \| `push_in` \| `full_arena`).
`payload.beat` is v1.1 additive: the live tutorial beat (`meet` `try` `exit1` `fight1` `fail` `teach` `exit2` `fight2` `pact` `home`).
Beats are scene service like cameras, not a va-bus verb.
`payload.trainer` is v1.1 additive: the on-screen tutorial puppet (`game/trainer.gd`).
It is not `e1` and cannot be commanded.
`payload.c1` / `payload.e1` are v1.1 additive copies of those creature rows.
`payload.e1.phase` is the rock-turtle FSM: `idle` `windup` `charge` `shell` `peek` `stunned`.
A v1 receiver that ignores unknown fields still works.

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
| `pose` | string | Optional. `grab` while the bite clip is playing. Omitted otherwise. |
| `phase` | string | `e1` only. Rock-turtle FSM: `idle` `windup` `charge` `shell` `peek` `stunned`. |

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

### Arena objects (`payload.objects`, v1.1)

Arena props, not creatures, projectiles, or obstacles.
Those stay in `entities`.
`objects` is in every `state` snapshot.
An arena with no props still sends `"objects": []`.
A v1 receiver that ignores unknown fields still works.

Do not put smashable cover, water, drop triggers, or hidden items in `entities`.

| Field | Type | Always | Meaning |
| --- | --- | --- | --- |
| `id` | string | yes | Opaque id. Stable for the object's lifetime. |
| `kind` | string | yes | `water` \| `trigger` \| `hidden` \| `earth_wall` \| `swamp` \| `nest_rock` \| `boulder` |
| `pos` | `[x,y]` float | yes | Center, pixels, top-left origin |
| `radius` | float | no | Interaction / hit radius, px. Game spawn uses this. |
| `state` | string | no | Object-local. Not the creature `state` enum. |
| `visible` | bool | no | Whether the prop is shown. Omitted defaults to `true`. Full snapshots may still include `visible: false` rows. |

`kind` values:

| `kind` | Meaning |
| --- | --- |
| `water` | Puddle / pool. Interact to drink or wet something. |
| `trigger` | Volume or smashable prop. Interact or overlap can smash / fire it. |
| `hidden` | Concealed pickup. Stays on the wire when `visible` is false. |
| `earth_wall` | Dirt wall segment. Tutorial pocket walls and combat enclose walls share this kind. States `intact` / `gap` / `melted` / `smashed`. |
| `swamp` | Ground mud. Slows Kitsu. Magma can set `dry`. |
| `nest` | Shallow nest hollow. Walkable. |
| `nest_rock` | Nest boulder. A turtle charge that overlaps it stuns. |
| `lowland` | Walkable cracked-dirt patch. Many of these; not one pit. |
| `rim` | Valley-edge cliff piece. |
| `boulder` | Falling-stone patch (`boulder_zone`). |
| `file` | Desktop file icon (`notes.txt`, `letter.txt`). Visible on `scene=desktop`. Interact `intent` bite/grab. |

Object `state` is a short string the game sets.
Conventional values: `idle`, `intact`, `smashed`, `hidden`, `revealed`, `wet`, `triggered`, `dry`.
Unknown `state` strings are ignored, not an `error`.

The controller must treat object ids as opaque strings.
The live tutorial room is a stamped dry-dirt valley (`payload.scene` is still `cave`): every `state` snapshot lists four pocket `earth_wall` rows in `objects[]`, plus stamped nest / nest_rock / lowland-* / rim-* / boulder_zone, and may include `payload.markers` (`pocket`, `yard`, `nest`, `nest_rock`, `lowland`, `boulder_zone`, `rim`).
The magma-cave sample array below is the older v1.1 shape (`cover-1`, `water-1`, `stalactite-1`, `hidden-1`); receivers still accept those kinds.
`verb: "scene"` with `scene: "desktop"` swaps in the desk-pet overlay; valley props stay on the wire.
Live spawn ids are the four pocket `earth_wall` rows (`pocket-wall-n/s/e/w`), plus `nest`, `nest_rock`, `boulder_zone`, `lowland-*`, and `rim-*`. Combat enclose adds `combat-wall-n/s/e/w`. Swamp is `swamp-1` when the turtle uses it.
The JSON below is the older magma-cave example, kept so v1.1 receivers still recognize those kinds.

```json
"objects": [
  {
    "id": "cover-1",
    "kind": "trigger",
    "pos": [480.0, 420.0],
    "radius": 32.0,
    "state": "intact",
    "visible": true
  },
  {
    "id": "water-1",
    "kind": "water",
    "pos": [360.0, 540.0],
    "radius": 48.0,
    "state": "idle",
    "visible": true
  },
  {
    "id": "stalactite-1",
    "kind": "trigger",
    "pos": [880.0, 96.0],
    "radius": 40.0,
    "state": "idle",
    "visible": true
  },
  {
    "id": "hidden-1",
    "kind": "hidden",
    "pos": [480.0, 420.0],
    "radius": 12.0,
    "state": "hidden",
    "visible": false
  }
]
```

Older magma-cave sample ids: smashable cover (`cover-1`, plus `cover-2`), one water puddle (`water-1`), one stalactite drop trigger (`stalactite-1`), one hidden item (`hidden-1`).
`cover-1` / `cover-2` are `kind: "trigger"` (interact smashes; a Boulder charge that overlaps also smashes and self-stuns).
Live tutorial spawn ids are `pocket-wall-n`, `pocket-wall-s`, `pocket-wall-e`, `pocket-wall-w` (`kind: "earth_wall"`, `state: "intact"`).
`stalactite-1` is also `kind: "trigger"`.
Interact drops it.
Boulder entering its overhead x-column (not during a charge) also drops it.
Distinguish them by `id`, not by a new `kind`.

## World events (`type: "world_event"`, v1.1)

Game → controller.
On change, not 20 Hz.
Not a skill verb.
Not mixed into `state` or `speech`.
The controller does not ack.
Unknown payload fields stay ignored.

Use this so the controller pending-plan slot (`plan_when`) can fire without parsing chat.

```json
{
  "v": 1,
  "type": "world_event",
  "id": "g-000901",
  "tick": 2400,
  "t_ms": 1756560004000,
  "payload": {
    "kind": "object_changed",
    "event": "smashed",
    "object": "cover-1",
    "pos": [480.0, 420.0]
  }
}
```

Shared payload fields:

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `kind` | string | yes | `object_changed` \| `creature_sense` |
| `event` | string | yes | Stable token the pending-plan slot matches. See tables. |
| `object` | string | `object_changed` | `objects[]` id |
| `actor` | string | `creature_sense` | Who sensed, or the creature the cue is about |
| `source` | string | no | Who/what emitted the cue |
| `pos` | `[x,y]` | no | Where it happened |

### `kind: "object_changed"`

`object` is required.
`event` is what changed:

| `event` | Meaning |
| --- | --- |
| `smashed` | Smashable cover / prop broke |
| `revealed` | Hidden item became visible |
| `wet` | Water applied (puddle used, or something is now wet) |
| `triggered` | Trigger fired (stalactite drop zone, etc.) |

```json
{
  "kind": "object_changed",
  "event": "revealed",
  "object": "hidden-1",
  "pos": [480.0, 420.0]
}
```

```json
{
  "kind": "object_changed",
  "event": "wet",
  "object": "water-1"
}
```

```json
{
  "kind": "object_changed",
  "event": "triggered",
  "object": "stalactite-1",
  "pos": [880.0, 96.0]
}
```

### `kind: "creature_sense"`

`actor` is required.
`event` is what was sensed, or a boss cue token.

Sense tokens:

| `event` | Meaning |
| --- | --- |
| `growl` | Opening / off-screen growl |
| `hidden` | Cue that something hidden is nearby |
| `fear` | Fear-adjacent cue (fire-fear and similar). Fox/Kitsu: one controller flag, not a verb. |

Boss cue tokens. Live valley: rule-driven rock turtle in `game/world.gd` `_tick_boss`.
The pending-plan slot matches `payload.event` (or `payload.kind` plus `payload.event` when the slot set `kind`) without reading `speech`.

| `event` | Meaning |
| --- | --- |
| `boss_charges` | Boss started a charge |
| `boss_walled` | Turtle enclosed the prey in four combat `earth_wall` |
| `boss_stunned` | Boss entered stunned (charge hit an `earth_wall` or `nest_rock`) |
| `boss_peek` | Turtle left `shell` into the `peek` punish window |
| `boss_boulder` | Falling stone smashed `boulder_zone` (or the patch under the prey) |
| `boss_under_stalactite` | Retired magma-cave cue. Live valley does not emit it. |
| `match_over` | A creature in the match dropped (`c1` or `e1`). `actor` is who fell. `source` is the other id. One-shot per match. Not a skill verb. |

```json
{
  "v": 1,
  "type": "world_event",
  "id": "g-000902",
  "tick": 2412,
  "t_ms": 1756560004020,
  "payload": {
    "kind": "creature_sense",
    "event": "growl",
    "actor": "c1",
    "source": "e1"
  }
}
```

```json
{
  "kind": "creature_sense",
  "event": "fear",
  "actor": "c1",
  "source": "p-42"
}
```

```json
{
  "kind": "creature_sense",
  "event": "hidden",
  "actor": "c1",
  "object": "hidden-1"
}
```

```json
{
  "kind": "creature_sense",
  "event": "boss_charges",
  "actor": "e1"
}
```

```json
{
  "kind": "creature_sense",
  "event": "boss_under_stalactite",
  "actor": "e1",
  "object": "stalactite-1",
  "pos": [880.0, 96.0]
}
```

```json
{
  "kind": "creature_sense",
  "event": "boss_stunned",
  "actor": "e1"
}
```

```json
{
  "kind": "creature_sense",
  "event": "match_over",
  "actor": "e1",
  "source": "c1"
}
```

Do not encode these cues as chat for the controller to scrape.
`speech` stays flavor text.
The player controller also treats `match_over` as the end of this arena match: it inspects the spoken orders plus who dropped, writes `data/memory.json`, and injects a short memory block into the next persona prompt.
That file is inspect-then-update (one slot per persona, last few fights), not an unbounded log.
Do not add `remember` / `recall` / `bond` tools or verbs.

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
| `verb` | string | yes | One of `move`, `stop`, `charge`, `rest`, `cast`, `interact`, `scene` |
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
Heavy `cast` may need catalog `min_charge` (tornado 0.5). Fireball is 0 so a spoken 火球术 always fires.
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

Charge gate (game-side, not a new verb): catalog `min_charge` (tornado is `0.5`; fireball is `0`).
`cast` with `actor.charge` below that is rejected `insufficient_charge`.
The meter is not consumed on reject.
Spoken 火球术 must still produce a projectile at charge=0; charge is a damage bonus.
Numbers: `docs/params.md`.

Charge bonus (game-side, not on the wire): if the gate passes and `actor.charge > 0`, `damage *= (1 + charge)` and charge resets to 0.
Full meter is 2× damage.

### Verb: `interact` (v1.1, one object tool)

Use a prop in `objects[]`.
This is the only object verb.
Do not add `drink`, `smash`, `look`, or `comfort` as verbs or as extra tools.
Those words, when useful, ride in `intent`.

```json
{
  "verb": "interact",
  "epoch": 3,
  "actor": "c1",
  "target": "cover-1",
  "intent": "smash"
}
```

```json
{"verb": "interact", "epoch": 3, "target": "water-1", "intent": "drink"}
```

```json
{"verb": "interact", "epoch": 3, "target": "hidden-1", "intent": "look"}
```

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `target` | string | yes | An `objects[]` `id`. Not a creature id. |
| `intent` | string | no | Generic intent (`smash`, `drink`, `look`, `comfort`, …). The game may ignore unknown intent and use `kind` defaults. |

Missing `target` → `bad_args`.
Unknown `target` → `unknown_entity`.
`interact` while `dead` → `dead`.
`interact` while `stunned` or `resting` → `busy`.
The game lane implements `interact`.
Unknown `target` is `unknown_entity`.

`interact` is not a skill.
Skills stay `cast`.

### Verb: `scene` (v1.1, cave <-> desktop)

Switch the live room between the magma-cave and the desk-pet overlay.
This is the only scene verb.
Do not add `enter` or `leave`.

```json
{
  "verb": "scene",
  "epoch": 4,
  "actor": "c1",
  "scene": "desktop",
  "pose": "grab",
  "src": "notes.txt",
  "dest": "outbox/notes.txt"
}
```

```json
{"verb": "scene", "epoch": 4, "scene": "cave"}
```

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `scene` | string | yes | `cave` \| `desktop` |
| `pose` | string | no | `grab` plays the bite clip. The controller sets this after a `files` move. |
| `src` | string | no | File name for the desk icon. Presentation only. |
| `dest` | string | no | File name / folder for the desk icon. Presentation only. |

Unknown `scene` → `bad_args`.
`scene: "desktop"` is rejected with `busy` unless `state.payload.beat` is `home`.
`scene` is allowed while stunned (it is not a combat verb).
The game reports the live room on every `state` as `payload.scene` (`cave` default).
Unknown receivers ignore the field.

`files` is **not** a wire verb. See LLM tools.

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
| `min_charge` | number 0..1 | 0 | 0 | Catalog only. `cast` rejected `insufficient_charge` if `actor.charge` is below this. Fireball is 0 so a spoken 火球术 always fires. |
| `range` | number px | 0 | (n/a) | Melee reach. `dash_cut` uses it for the follow-up hit. |
| `duration` | number s | 0 | (n/a) | Dash length. `eagle_strike` is 3.0. |
| `hits` | int | 1 | (n/a) | Melee pulses (`flurry` is 3). |
| `up_speed` | number px/s | 0 | (n/a) | `eagle_strike` upward kick (`-y`). Catalog 480 px/s; gravity hop, not a ceiling slam. |

Numbers: `docs/params.md`. Catalog row wins for fireball (`speed` 400, `knockback` 120, `min_charge` 0).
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

Keep the verb table orthogonal.
Combat stays `move` / `stop` / `charge` / `rest` / `cast`.
Object use is one more tool: `interact`.
Delayed orders are one more **controller-only** tool: `plan_when`.
It is not a wire verb. The game never sees `verb: "plan_when"`.
Player-owned combos are one more **controller-only** tool: `combine`.
It is not a wire verb. The game never sees `verb: "combine"`.
Desktop file grab is one more **controller-only** tool: `files`.
It is not a wire verb. The game never sees `verb: "files"`.
Cave <-> desktop is one more wire tool/verb: `scene`.
Do not add `move_to` and `move_dir` as two tools.
Do not add `fireball` as a tool.
Do not add `drink` / `smash` / `look` / `comfort` as tools or verbs.
Do not add `wait` / `dodge` / `wait_for` as tools or verbs.
Do not add `fuse` / `learn` / `craft` as tools or verbs.
Do not add `remember` / `recall` / `bond` as tools or verbs.
Do not add `grab` / `mv` / `file_move` as tools or verbs.
Do not add `enter` / `leave` as tools or verbs.

The LLM tool argument names for combat and `interact` are a thin mapping onto the wire `action` payload.
They are not a second protocol.
`plan_when` is one exception: it arms one pending-plan slot on the player loop (`runtime/plan.py`) instead of sending an `action`.
`combine` is the other: it writes a player-owned catalog row (`data/combos.json`) and adds that id to the bound kit. A later `cast` of that id expands to the two source skills. The game still only sees `verb: "cast"` with catalog ids.
`files` is the third: it lists or moves paths inside `data/desktop` (override `VA_DESKTOP_SANDBOX`). Relative names cannot leave that root. An absolute or `~/` path is allowed only when the player named it. On success the controller sends `verb: "scene"` with `scene: "desktop"` and, for a move, `pose: "grab"`.
Companion memory is not a tool: `match_over` inspects-then-updates `data/memory.json`.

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
10. LLM `interact.target` → wire `target`. LLM `interact.intent` → wire `intent` when provided. Missing `target` is dropped before send.
11. LLM `plan_when` does **not** become a wire `action`.
    `event` is the `world_event.payload.event` token to wait for (`boss_charges`, `boss_under_stalactite`, `boss_stunned`, plus the object/sense tokens in the tables above).
    Optional `kind` also has to match `payload.kind`.
    `actions[]` are ordinary tool calls (`move`, `interact`, `cast`, …) stored in **one** pending-plan slot.
    When a `world_event` arrives whose `payload.event` matches, the controller binds those stored actions and sends them immediately. No extra LLM turn.
    One slot. A new `plan_when` replaces it. A new player order (`reply()` / `--text` turn) clears it.
    A later `speech_start` epoch bump does not drop the slot; matching `world_event` still fires.
    If the event never arrives, the slot stays until one of those two replacements. There is no timer.
12. LLM `combine` does **not** become a wire `action`.
    `a` and `b` are two skill ids the bound persona already knows (Chinese names resolve to catalog ids).
    Optional `name` is the player's label (「我的招」).
    The controller writes one row to `data/combos.json` keyed `combo_<a>_<b>`, with `kind: "sequence"`, `steps: [a, b]`, plus a merged numeric descriptor.
    That id joins the kit. A later `cast` of it expands to two `cast` actions of `a` then `b` (same aim / proj overrides).
    Same pair replaces the row (new name overwrites). Unknown or unlearned ids are dropped.
    Survives controller restart because the file is reloaded on boot.
13. Fox/Kitsu fire-fear is one controller flag (`runtime/fear.py`), not a tool and not a wire verb.
    `world_event` `event: fear` (or a fire-shield cue such as `boss_shield` / `fire_shield`) sets it.
    A `state` snapshot may also set it when `e1.phase` / `e1.shield` / `e1.show_shield` says the Boulder fire shield is up.
    While the flag is on, a `move` that walks toward the fire is dropped.
    The controller pulls back (`dx,dy` away from `e1`) and whimpers on `speech` + TTS.
    Player speech containing 别怕 / 没事 / 我们绕到水边 clears the flag.
    The controller then sends `move` toward `water-1` (object pos, else the protocol example `[360, 540]`) and an optional brave bark.
    Do not add a `comfort` tool.
    Owl and weasel do not take this flag.
14. Companion memory is not a tool_call.
    On `world_event` `match_over` (or a state snapshot where `c1` / `e1` has just dropped), the controller inspects the player's orders from this match plus hp/outcome.
    It writes one persona slot to `data/memory.json` (`fights`, `bond`, `last`, bounded `recent`).
    The next LLM system prompt includes that short 羁绊 block so the companion can recall a prior order or shared moment.
    More fights raise `bond` (`相识` → `默契` → `羁绊`).
    After the write, the controller may `speech` one short recall line (visible in the arena bubble).
    Survives controller restart because the file is reloaded on boot.
15. LLM `files` does **not** become a wire `action`.
    `op` is `list` or `move` (`grab` / `mv` count as `move`).
    `src` / `dest` are sandbox-relative names, unless the player named an absolute path.
    Default dest is `outbox/`.
    On success the controller sends `scene` with `scene: "desktop"`; a move also sets `pose: "grab"` plus the src/dest names for the desk icons.
16. LLM `scene.scene` → wire `scene`. Optional `pose` / `src` / `dest` copy through. Unknown room id is dropped before send.
17. Kitsu charge-scared is not a tool_call.
    `world_event` `event: boss_charges` (or `e1` in its charge phase) marks Boulder as charging.
    A dodge / 躲开 / a `plan_when` dodge that now fires / a `move` off the charge line still sends that `move`.
    The controller also `speech` a short scared line (`好怕……`).
    This is not fire-fear: it does not block the sidestep, and it does not whimper `火好烫`.
    Do not add a `dodge` or `scared` tool.
18. Fireball willing range is not a tool_call.
    Opening `cast` fireball from cave spawn (`c1` 200, `e1` 980, gap 780 px) is farther than the documented willing range (640 px in `docs/params.md`).
    The controller `speech` `太远了，打不了` and does not send that `cast`.
    After one or two `MOVE_BURST_PX` (140) close-ins the same 火球术 is in range and `cast` goes out as usual.
    Physics travel (`speed * lifetime` = 1120 px) is longer than the spawn gap, so a raw max-travel check would never trigger this demo beat.
    Melee / spark / tornado only refuse when their own physics honestly cannot reach.
    Do not add a `range` tool.

The runtime advertises only the bound persona's skill ids on the `cast` tool.
Do not add one LLM tool per skill.

The LLM `cast` tool does not expose `origin`, `aim.entity`, `mp_cost`, `hp_cost`, `pierce`, `homing`, `knockback`, or `friendly_fire`.
Those exist on the wire and in `skills.json`.
The controller may set them; the v1 tool table does not ask the model for them.

One LLM turn may yield visible text and zero or more tool_calls.
v1 default is wait-for-orders: no `action` unless the latest player line is a command.
Idle/chat turns may be a rare short line, or silence. Do not ramble. Do not move or cast on your own.
Content deltas stream to TTS.
Tool calls named `move` / `stop` / `charge` / `rest` / `cast` / `interact` / `scene` become `action` messages.
A `plan_when` tool call arms the pending-plan slot instead.
A `combine` tool call writes a player-owned catalog row instead.
A `files` tool call lists or moves sandbox files instead, then sends `scene`.
Fox/Kitsu fire-fear is a controller flag (`runtime/fear.py`), not a tool call.
Kitsu charge-scared is extra `speech` on a dodge `move` (`runtime/scared.py`), not a tool call.
Fireball willing range is a controller drop of a doomed `cast` (`runtime/reach.py`), not a tool call.
Companion memory is not a tool call; `match_over` inspects-then-updates `data/memory.json`.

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
| `unknown_verb` | `verb` not in `move` / `stop` / `charge` / `rest` / `cast` / `interact` |
| `unknown_skill` | `skill` not in catalog |
| `not_learned` | `skill` is in the catalog but not in the bound persona's kit |
| `unknown_entity` | `aim.entity`, `actor`, or `interact.target` not in world |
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
```

`unknown_persona` is an `error` on `hello`, not an `ack`.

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
   Every `state` payload includes `objects` (array; empty when the arena has no props).
3. Accepts `move`, `stop`, `charge`, `rest`, `cast`, and catalog `kind` rows (`projectile`, `melee`, `dash`).
   v1.1 also accepts `interact` (`target` is an `objects[]` id) and `scene` (`cave` \| `desktop`).
   A v1 game that still rejects `interact` or `scene` as `unknown_verb` remains a valid v1 receiver.
4. Acks every action with the same `id`.
5. Speaks NDJSON on stdio and JSON text frames on WS from the same apply-action / export-state functions.
6. v1.1: emits `world_event` for object / sense / boss cues instead of stuffing those tokens into `speech`.

A controller implementation is conformant if it:

1. Sends `hello` then waits for `hello_ok` before actions.
2. Maps the OpenAI tools onto `action` messages, with `cast` advertising only the bound persona's skill ids.
   v1.1 includes `interact` (`name` → `verb`, `target` / `intent` copied through).
   `plan_when` is controller-only: it arms the pending-plan slot and is never a wire `action`.
   `combine` is controller-only: it persists a kit row to `data/combos.json` and is never a wire `action`.
   `cast` of that new id expands to the two source `cast`s.
   Fox fire-fear is one controller flag (`runtime/fear.py`), not a `comfort` verb.
   Kitsu charge-scared is extra `speech` on a dodge `move` (`runtime/scared.py`), not a `dodge` verb.
   Fireball willing range is a controller drop of a doomed `cast` (`runtime/reach.py`), not a `range` verb.
   Companion memory is controller-only: `match_over` inspects-then-updates `data/memory.json` and injects a short block into the persona prompt. Never a wire `action`.
   `files` is controller-only: it lists or moves paths in `data/desktop` and is never a wire `action`.
   A successful `files` call is followed by wire `scene`.
3. Sends `speech` for LLM content on the same bus.
4. Drops stale-epoch sends.
5. Reads state without blocking the VAD/ASR loop.
6. Reconnects the WS path without human input.
7. Consumes `world_event` with one pending-plan slot: matching `payload.event` fires the stored actions with no extra LLM turn. Unknown other types stay ignored.
   `match_over` also closes the fight into companion memory.
