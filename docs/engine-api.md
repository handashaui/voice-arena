# 游戏引擎给 Agent 的接口

这是 agent 调用游戏的权威说明。
实现以 `contracts/protocol.md` 的信封为准。
本文件写教程这一关引擎必须提供什么、每个技能能调哪些参数、怎样算测过。
不要另开动词。不要为每招加一个 tool。

控制器走 websocket `ws://127.0.0.1:9080`（或 stdio）。
先 `hello`（`actor=c1`，`persona=fox`），再收 `state` / `world_event`，再发 `action` / `speech`。
游戏不阻塞等模型。`time_scale` 永远 1。

## 动词

现有 `action.payload.verb` 只用这些：

| verb | 用途 |
| --- | --- |
| `move` | 走。`dx,dy` 短步，`x,y` 走到点 |
| `stop` | 立刻停 |
| `charge` | 蓄力。火球不需要先蓄 |
| `rest` | 休息回血回蓝 |
| `cast` | 放技能。`skill` 是目录 id，参数见下 |
| `interact` | 碰 `objects[]` 里一件东西 |
| `scene` | `cave`（山谷）或 `desktop`。失败路径禁止切桌面 |

`plan_when` / `combine` / `files` 是控制器工具，不是游戏动词。
游戏只看到后续的 `move` / `cast` / `interact` / `scene`。

## 世界快照

`state` 20 Hz 全量。
agent 每回合真正该看的是压缩后的战场，不是把快照原文塞进模型。
快照里必须能读到：

- `scene`：`cave` 或 `desktop`
- `beat`：`meet` `try` `exit1` `fight1` `fail` `teach` `exit2` `fight2` `pact` `home`
- `cam`：当前镜头配方
- `c1` / `e1`：位置、速度、hp、mp、state、facing、cd
- `e1.phase`：`idle` `windup` `charge` `shell` `peek` `stunned`
- `objects[]`：土墙四面、沼泽、巢石、落石圈，带 `id` `kind` `state` `pos`
- 弹体：`kind` `pos` `vel` `radius` `damage` `ttl`

`world_event.payload.event` 教程要用：

- `beat` 切换（`kind=beat`）
- `boss_charges` `boss_walled` `boss_stunned` `boss_peek` `boss_boulder`
- `wall_melted` `wall_gap`

## 技能目录和可调参数

目录在 `contracts/skills.json`。
手感数字在 `docs/params.md`。
`cast` 时没写的字段用目录默认。
写了的字段覆盖这一发。
这就是语音「小的 / 全力 / 往右 / 脚下」的入口。

所有 `cast` 共用：

| 字段 | 含义 |
| --- | --- |
| `skill` | 目录 id，必填 |
| `dx,dy` | 方向。和 `tx,ty` 互斥 |
| `tx,ty` | 落点或地面目标 |
| `speed` | 弹速或冲刺速度 px/s |
| `damage` | 伤害 |
| `radius` | 命中半径 px |
| `lifetime` | 存活秒（弹体）或持续秒（线、罩） |
| `windup` | 前摇秒。越大出手越慢 |
| `mp_cost` | 这一发蓝。省略用目录 |

教程 Kitsu kit：

| id | 中文 | kind | 额外可调 | 默认用途 |
| --- | --- | --- | --- | --- |
| `flame_dash` | 焰闪 | `dash` | `speed` `lifetime`（时长）`damage` | 短闪。撞墙打 `gap` |
| `fireball` | 火球 | `projectile` | `speed` `damage` `radius` `lifetime` `windup` | 远程。太远由控制器拒，不由游戏发明动词 |
| `magma_fall` | 岩浆瀑 | `ground_aoe` | `radius` `damage` `windup` `tx,ty` | 脚下或指定地面。熔墙、蒸沼泽 |
| `fire_line` | 燃线 | `ground_line` | `lifetime` `damage` `radius`（线宽） | 地上一条火 |
| `flame_bite` | 焰咬 | `melee` | `damage` `radius` | 近身 |
| `heat_ward` | 热幕 | `ward` | `lifetime` `damage`（减伤比例写目录，不另开字段） | 下一发土伤打薄 |

`try` 拍：游戏把 `fireball` / `flame_dash` 强制压到最小力度，忽略过大的覆盖值。
岩浆瀑、燃线、全力覆盖在 `try` 拍 `ack` 失败，`code` 用现有 `busy` 或 `bad_args`。

岩龟不是 `cast`。
它是 `_tick_boss` 状态机。
agent 不能指挥 `e1`。

## 场景服务

命名标记（像素，原点左上）：

- `pocket` 死角
- `yard` 围场
- `nest` 巢心
- `nest_rock` 巢石
- `lowland` 低洼
- `boulder_zone` 落石点（巢边砸痕）
- `rim` 谷壁

土墙 `kind=earth_wall`，每面 `intact` / `gap` / `melted` / `smashed`。
开场死角的墙和战斗围困同一类。

镜头不是动词。
游戏按节拍放 `pocket_tight` / `pull_out` / `push_in` / `full_arena` / `desk`。
训练师也不是动词，只跟节拍走标记点。
屏幕上的人是 `game/trainer.gd`（像素、nearest-neighbor，体型和缩小后的 Kitsu 一样约 38 px）。
测试和 kit clip 用 `--beat=meet` 或 `world.play_beat` 切拍。
普通 kit clip 会把训练师藏起来，火球镜头才干净。
头测：`python3 tools/test_trainer.py`。
录像：`tools/record_skill.sh trainer_enter`。
不要绑定 `e1`。不要把 `runtime/trainer.py` 当成这个人。

`scene=desktop` 只允许 `home` 拍。
桌面文件是 `objects[]` 里 `kind=file` 的行（`notes.txt` / `letter.txt`）。
咬文件用现有 `interact`（`intent` bite/grab），不要新动词。
`fight2` 拍龟倒。
切拍用 `--beat=`、`play_beat`，或 `hello.payload.beat`（仍不是动词）。

## 测试（引擎完成门）

不接麦、不接模型。
入口：`python3 tools/test_engine.py`（`main`）。
它拉起 Godot，按 `tools/kit_script.json` 发 `action`，对 `state` / `ack` / `world_event` 断言，退出码 0 为通过。

脚本必须覆盖：

1. `hello` 绑定 fox
2. `meet`：死角镜头，龟 idle，墙 intact
3. `try`：最小火球打在内墙上灭，龟仍 idle
4. `exit1`：指定墙 `melted`，`pull_out` 后能看见巢心
5. 六招各至少一发，覆盖参数（小火球 vs 较大火球、指定 `tx,ty`）
6. 岩龟围墙、冲锋前摇事件、撞墙或巢石晕、缩壳、探头
7. `fail`：`push_in`，人在死角，不是 desktop
8. `fight2` 龟倒
9. `home`：桌面、咬文件
10. 非法 `cast`（未知 skill、try 拍岩浆瀑）必须 `ack.ok=false`

缺一条就算引擎没做完。
岩龟 FSM 这一片的头测是 `python3 tools/test_turtle.py`（`--no-boss-ai` 不醒，`--boss-ai` 走出围墙/冲锋/晕/探头/落石/沼泽）。
屏幕训练师这一片的头测是 `python3 tools/test_trainer.py`（`--beat=meet|exit1|fail`，无新动词）。
整关完成门是 `python3 tools/test_engine.py`（`tools/kit_script.json`）。
现有 `tools/test_cave.py` 岩浆洞断言要换成山谷，不要两套关卡测试互相打架。

## 演示（无麦）

窗口自己演完战斗引擎 lab：`tools/run_tutorial.sh`。
`--skip-boot --tutorial`，开在整张谷，跑 `game/tutorial_main.gd`。
只看拼好地图、不跑 lab：`tools/run_map.sh`（`--skip-boot --map-watch`，整张谷 idle）。
3D 格子谷（256x160 超大，真的小山坡和低洼盆地，十种土铺在地貌上，火柱/火球壕/岩浆雨有路程，能走、能爬巢、能熔一格砖）：`tools/run_world.sh`（`res://world3d.tscn`，`--skip-boot`）。格 id：`docs/map.md`。土是材料，地形是高低。`melted`/`scorch`/`rubble` 是技能残留，不铺成土。2D 拼图留作参考，不当这条 watch。
技能和运动走现有 `move` / `stop` / `charge` / `rest` / `cast` / `interact`。
`plan_when` 不是线动词：事件到了跑 `tools/if_charge_dodge.py`，再 `cast flame_dash`。
`combine` 是工具队列（先 dash 再 fireball），不是技能融合。
不要 `turtle.enclose()`，不要桌面文件。
`tutorial_main()` 是一个长函数，分段注释，不要再包 `meet()` / `try()` / `exit1()`。
听不到声音是对的。
`python3 tools/test_engine.py` 仍是无窗口协议清单，不当演示。
头测：`python3 tools/test_tutorial.py`。
