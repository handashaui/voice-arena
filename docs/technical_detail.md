# 选角色

本片不开 C 环形选角。
`game/boot_flow.gd` 的海报可以留一帧，出战不要再进 owl / weasel 转盘。
`BootFlow` 结束后直接进山谷死角，不要进现在的岩浆洞开局。
`hello.persona` 锁 `fox`（Kitsu）。
`game/world.gd` 的 `DEFAULT_PERSONA` 已经是 fox，保持。

训练师是场上的人类角色，不是语音，也不是 `runtime/trainer.py`。
`runtime/trainer.py` 是给 e1 下指令的对手回路，这片岩龟不走 LLM，不要拿它当人物。
新增 `game/trainer.gd`（`Node2D` / `CharacterBody2D`）：不受 `move` / `cast` 控制，不被玩家键盘驱动。
位置只跟剧情节拍走，用命名标记，不要每次手写像素。

开场标记：

- `kitsu_pocket`：墙内，大约 `(220, 400)`
- `trainer_watch`：墙外看她，大约 `(420, 400)`，面向死角
- `turtle_nest`：沿用现在 e1 `(980, 360)`
- 镜头：`pocket_tight`（见「地图」）

不要做血蓝速度牌、不要做可点 HUD。
`game/creature.gd` 的血条在死角聊天时关掉（已有 `set_bars_visible`）。
她是谁、龟会什么，只用语音和字幕带出来。
字幕继续走现有 `speech` 气泡，不要另做问卷。

开场 40 秒是聊天节拍，不是战斗。
`match_live` 先关，岩龟 AI 停在巢心 idle。
墙是场景物体，不是装饰图。

# kitsu技能

`contracts/personas.json` 的 fox 行现在是 `fireball` / `iron_claw` / `spark`。
改成下面六招。
`iron_claw` / `spark` 目录行可以留着，本片 kit 不要带。
owl / weasel 本片不登场。

`game/world.gd` `_fire_cast` 现在只认 `melee` / `dash` / 默认弹体。
本片要能落地三种新 kind：`ground_aoe`、`ground_line`、`ward`。
不要为每招加新 va-bus 动词。
还是 `cast`，id 进 `contracts/skills.json`。
数字写进 `docs/params.md`，和目录一起改。

1. `flame_dash`（焰闪）
kind 用现成 `dash`。
短距（大约 160–200 px，0.25–0.35 s），落地留火痕（短寿命地面物体，不是新动词）。
撞上 `kind=earth_wall` 且墙未碎：打出一个缝（`state=gap`），不能拆整面。
口令仍是闪 / 躲开 / 往左跳，走现在的 `move` 短步或 `cast flame_dash`。
第一场默认不主动放（prompt 不点名，也不要硬拒到玩家喊了还没动作）。
第二场 `plan_when event=boss_charges` 的 follow-up 用这一招，不要只用 `move`。

2. `fireball`（火球）
保留现有弹体、`runtime/reach.py` 太远顶嘴、语音改大小方向落点。
打在 `turtle` 且 `phase=shell` 时伤害乘一个壳系数（建议 0.2），不要当免疫。
`min_charge` 保持 0。
第一场允许一出去就放，太远或打壳是设计，不是 bug。

3. `magma_fall`（岩浆瀑）
新 kind `ground_aoe`。
原点是脚下，或 `tx,ty` 指定的地面，不要从手上飞出。
前摇长（建议 ≥ 0.8 s），站桩读条会被土冲锋打断。
命中 `earth_wall`：那一面 `state=melted`，碰撞关掉。
命中 `swamp`：蒸干，走速恢复。
打壳伤害低，和火球同一套壳系数。
开场熔墙、中间再熔同一面，是剧情脚本调用，不是玩家这一句 `cast`。
第一场玩家不会用：prompt 不教，控制器也不替他放。

4. `fire_line`（燃线）
新 kind `ground_line`。
沿 facing 或 `tx,ty` 划一条短火线，寿命数秒。
岩龟 overlap 时减速 / 不愿压线（AI 绕开），Kitsu 踩上去小伤。
不要和「闪了再打」合成混在这一招里。
「闪了再打」是桌上 `combine`（`flame_dash` + `fireball`）。

5. `flame_bite`（焰咬）
kind `melee`，替换本片里的铁抓位置。
近身一口火。
第一场用不上。
第二场在晕或探头后再近。

6. `heat_ward`（热幕）
新 kind `ward`。
短时间给 Kitsu 一层热（建议 1.2–1.8 s），把下一次土伤（冲锋或落石）打薄，不是无敌。
不要做成岩浆洞那块火盾。
中间在墙里口头教，不要拖到桌上才教。

`contracts/tools.json` 的 `cast.skill` 枚举和描述改成这六招。
`runtime/script.py` `_BATTLEFIELD` 里石笋 / 水边 / 火盾怕火的句子删掉，换成围墙、熔墙、等冲再闪、探头再打。
`plan_when` 的演示令牌改成：`boss_charges`、`boss_walled`、`boss_stunned`、`boss_peek`。
不要加 `dodge` / `melt` / `ward` 动词。

不要治疗、飞、隐身、土、从天砸。
再加也必须是火的习性，先改目录再改执行。

# 岩龟技能

岩龟继续规则驱动，写在 `game/world.gd` `_tick_boss`，不要 LLM。
删掉本片用不到的岩浆洞循环：火盾、水池、石笋、opening growl、hidden fruit。
`_spawn_cave_objects` 里的 `water-1` / `stalactite-1` / `hidden-1` / 旧 cover 不要进山谷图。
`runtime/fear.py` 的火盾怕火本片不触发。
`runtime/scared.py` 冲锋躲开喊「好怕……」留下，仍挂在 `move` 上。

AI 节拍（第一场凶、第二场可读）：

1. `earth_wall`（土墙围困）
招牌。
以猎物（Kitsu，必要时连训练师）为中心升四段 `kind=earth_wall` 物体，围成小院子。
每面可单独 `gap` / `melted` / `smashed`。
开场死角的墙和这一招是同一套物体类，不要两套美术两套碰撞。
升起要有前摇（土从地里抬，≥ 1 s），并 `emit_world_event(..., "boss_walled")`。
第一场：墙起来时玩家还在喊火球。
第二场：熔一面或从缝闪出。

2. `swamp`（沼泽）
在 `lowland` 标记上刷一块 `kind=swamp`。
Kitsu 走速乘一个慢系数，`flame_dash` 距离变短。
龟在里面也慢。
岩浆瀑蒸干。
第一场可以不用。
第二场开场来一次。

3. `earth_charge`（土冲锋）
复用现在的 dash 冲锋，但撞的是土墙或 `nest_rock`，不是水、不是石笋。
前摇扬尘直线，`boss_charges` 事件必须在身体启动前 ≥ 1 s 发出，好让语音「等它冲再闪」赶得上。
撞墙或巢石：`stunned`，事件 `boss_stunned`。
第一场：没闪，正中。
第二场：闪，它撞自己砌的墙或巢石。

4. `falling_stone`（落巨石）
龟掀自己，砸点先出影子圈和扬尘，再砸。
这是它的招，不要 `interact` 石笋。
主片第二场最多一次。
事件建议 `boss_boulder`（可选，给闪用）。

5. `shell`（缩壳）
头缩进去，`phase=shell`，火球和岩浆瀑走壳系数。
探头那一下 `phase=peek`，发 `boss_peek`，才能狠打。
第一场：玩家连射，蓝空。
第二场：缩壳时熔墙走位，探头再打。

不要召唤、治疗、飞。
不要第六招空位。

失败不要 `scene=desktop`。
Kitsu 倒下（或本场失败条件）时切 `FAIL` 节拍：原地把墙重新抬起来，运镜推回死角（见「剧情」）。
只有第二场龟倒下才算赢，再进契约。

# 地图

把岩浆洞 F 碗换掉。
`game/world.gd` `_load_arena_map` 现在读 `docs/design/arena/` 的 3/4 碗。
山谷是 1280×720 干土、裂纹、巢石，同一套坐标，不要另进一关。
`scene` 仍只有 `cave`（山谷）和 `desktop`。
死角和整张谷是同一张图加镜头，不要新 `scene=pocket`。

区域做成命名标记（常量或 `objects[]`），给 AI、镜头、训练师用：

1. `pocket` 死角
左中一小块院子，四段 `earth_wall`。
这面墙和战斗围困同一类。
开场镜头只看得见这块，墙外隐约有更大的谷（靠 zoom，不要另画一张小图）。

2. `yard` 围场
中央偏左。
出去后 Kitsu 站这，训练师跟到旁边。
再被围时墙以她当前站位为中心起，不是整图封死。

3. `nest` 巢心
偏右。
岩龟出生、缩壳、掀地。
`nest_rock` 是死石头 / 蛋石，冲锋撞上会晕。
不要做成车道障碍物。

4. `lowland` 低洼
更靠下，不要和死角占同一块左下。
平时就是干裂地，放沼泽才变软。

5. `boulder_zone` 落石区
巢心对应地面的砸点。
先圈后砸。

6. `rim` 谷壁
碗边碰撞可留。
冲锋撞壁也会晕，主片优先让它撞墙或巢石。

没有水池、没有钟乳石、没有点击场景技能。

镜头现在是 `Camera2D`：`ANCHOR_MODE_FIXED_TOP_LEFT`，`position=(0,0)`，`zoom=1`，整局锁死。
新增 `game/camera_director.gd`（或 `world.gd` 里一组 `play_cam`），只做配方，不要每帧跟随。
配方：

- `pocket_tight`：zoom 大约 2.0–2.2，position 对准死角左上，开场和失败后用。
- `pull_out`：墙裂开的同时，1.2–1.6 s 缓动 zoom→1、position→`(0,0)`，看见整张谷。
- `push_in`：失败后墙抬起的同时，反向缓动回 `pocket_tight`。
- `full_arena`：战斗中锁全图，不要跟角色晃。
- `desk`：现有桌面切换可淡入，不要用山谷运镜。

`pull_out` / `push_in` 期间世界继续 tick，不要 `paused`，不要 `time_scale≠1`。
运镜是游戏自己放的，不要等 LLM 回包，不要走 va-bus 新动词。

训练师位移动画（和镜头绑在同一节拍上）：

- 遇见：`trainer_watch` 待机（idle / 呼吸），面向墙内。
- 出去：`pull_out` 开始后沿缺口走到 `trainer_yard`，walk 循环，不要瞬移。
- 战斗：跟在 Kitsu 侧后方一个固定偏移，被围时一起关进院子。
- 失败：`push_in` 时和 Kitsu 走回 `pocket`，训练师停在墙内 `trainer_boxed`。
- 再出发：再走一次缺口。
- 契约：站到 `trainer_pact`（Kitsu 身旁）。
- 回家：人物出画或淡出，桌面只留 Kitsu。

Kitsu 用现有 `game/locomotion.gd`。
训练师可以先用同一套 walk / idle，不要在第一版做 8 向。
墙抬起、墙熔化、冲锋扬尘、沼泽地色变深、落石影子圈，都要能在 1280×720 上读出来。

# 剧情

游戏侧做节拍状态机，不要靠 LLM 自己切段。
建议新 `game/demo_flow.gd`，由 `world.gd` 持有。
节拍：`meet` → `exit1` → `fight1` → `fail` → `teach` → `exit2` → `fight2` → `pact` → `home`。
每拍切换发 `world_event`（`kind=beat`，`event=meet` 这种），给控制器换 prompt，不要新动词。

`meet`（约 40s）
镜头 `pocket_tight`。
Kitsu 在墙内，训练师在墙外，龟在巢心 idle。
`match_live=false`。
聊天走现有 mic → ASR → LLM → TTS。
「你要不要带我出去？」听到肯定（走 / 好 / 带你出去）后进 `exit1`。
默认皮，写进本场 persona 提示，不要问卷。

`exit1` / `exit2`
同一面墙熔化（脚本直接把那一段 `earth_wall` 设为 `melted`，可同时让 Kitsu 播一次岩浆姿）。
不要等玩家喊熔。
并行：`play_cam("pull_out")`，训练师和 Kitsu 走出缺口。
到 `full_arena` 且人站到围场后，才开下一拍战斗。
还没有契约，不要写 `data/memory.json` 的羁绊层，不要 `scene=desktop`。

`fight1`（约 90s）
`match_live=true`，龟 AI 开。
Prompt 不教熔、闪、热幕。
失败条件：Kitsu hp→0，或被连围且没出去直到倒下。
失败时不要 `match_over` 进桌面。

`fail`
龟把墙重新抬起（围困物体，中心用当前站位，抬完再把人送回死角坐标）。
并行 `play_cam("push_in")`。
人走回去，不要 pop 传送。
回死角后回血回蓝，龟回巢心，墙恢复成开场那一面。
不是选单，不是暂停。

`teach`（约 40s）
还在墙里。
把第一场真实指令塞进 prompt（可复用 `runtime/memory.py` 的 `orders_from_script`，但不要当正式羁绊）。
她把第二场口令说死：等它冲再闪、围住了就熔一面、可选热幕。
这里可以口头把焰闪和火球连成一句，不要写桌面文件，不要经验条。
听到再试一次 → `exit2`。

`fight2`（约 90s）
同一张图、同一只龟。
Prompt 带上刚教的口令。
`plan_when` 要对 `boss_charges` / `boss_walled` / `boss_peek` 真正能开火。
龟倒：墙不再关，进 `pact`。

`pact`（约 20s）
`match_live=false`。
她主动说话，不要弹窗，不要玩家念誓词。
听到应一声：控制器写 `data/memory.json` 羁绊第一层「相识」，事件可以用现有 `match_over`（outcome=win），然后进 `home`。

`home`
只在这里 `_apply_scene("desktop")`。
`contracts/tools.json` 的 scene 描述从「岩浆洞」改成「山谷 / 桌面」。
失败路径禁止 `scene=desktop`。
`runtime/loop.py` 若在 `match_over` 后自动回桌，改成只认 `pact` 之后的那一次。

延迟（三层不要混）：

- 龟的前摇、影子圈、墙抬起 ≥ 约 1 s，为的是语音能赶上。
- `plan_when` 触发后的 `move` / `cast` 走控制器，目标 < 100 ms，不要再问模型。
- LLM 理解 0.6–1.2 s 可以慢，世界不要为它 pause。
- 走路和 TTS 可以重叠。
- 运镜和熔墙也不等 LLM。

`runtime/script.py` `compact_world` 要能看见：当前节拍、墙四面状态、是否沼泽、龟 phase（idle/windup/charge/shell/peek/stunned）、镜头配方。
少了模型会瞎放，多了会慢。

# 桌面端

桌不是开场，不是战场，是契约之后的家。
现有 `game/world.gd` `_apply_scene`、`runtime/files.py`、`pose=grab` 咬文件，继续用。
本片 40 秒只要四件事：复盘谷里两场、挪一张笔记、咬到 outbox、把「闪了再打」写成她自己的招（`combine a=flame_dash b=fireball`）。
24 小时听、乱聊天、终端、MCP，都不进这段。

`files` 沙盒仍是 `data/desktop`。
`combine` 仍是控制器工具，不要新动词。
桌上训练师不出场。
Kitsu 用现有 `DESK_PERCH` 和 grab 动画。

记忆：`runtime/memory.py` 只在 `pact` 后写正式条目。
第一场失败的复盘留在 `teach` prompt，不要假装已经回家。
片停在桌上，她还在听，不要自动切回山谷。
