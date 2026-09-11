# 教程 main 设计（先看，未开工）

不涉及 agent、麦、TTS。
引擎把技能和运动收成函数。
`tutorial_main()` 按时间直接调用这些函数。
分段用注释标明在演哪一段。
不要再包一层 `meet()` / `try()` 这种拍名函数。

## 狐狸技能

- `kitsu.fireball(size, dir_or_point)`
- `kitsu.flame_dash(dir)`
- `kitsu.magma_fall(point)` 熔近处土墙、蒸沼泽
- `kitsu.fire_line(dir)`
- `kitsu.flame_bite()`
- `kitsu.heat_ward()`

## 岩龟技能

- `turtle.sleep()` 墙里试指挥时不醒
- `turtle.enclose()` 以猎物为中心起一圈土墙
- `turtle.swamp(point)` 地变软
- `turtle.charge(dir)` 直线撞；撞墙或巢石会晕
- `turtle.boulder(point)` 落石
- `turtle.shell()` / `turtle.peek()` 缩壳、探头
- `turtle.fall()` 倒下

## 运动和交互

- `kitsu.move_to(point)` / `kitsu.stop()`
- `trainer.stand_outside()` / `trainer.walk_in()` / `trainer.follow()` / `trainer.back_to_pocket()`
- `cam.pocket()` / `cam.pull_out()` / `cam.push_in()` / `cam.arena()`
- `wall.melt(east)` 进出死角用同一面
- `wall.rise_pocket()` 失败时把死角墙抬回来
- `subtitle(text)` 引擎画字，不发声
- `scene.desktop()` / `kitsu.bite("notes.txt")`

## tutorial_main()

```
func tutorial_main() -> void:
	# 遇见：死角，龟睡，训练师墙外
	cam.pocket()
	turtle.sleep()
	trainer.stand_outside()
	kitsu.stop()
	subtitle("你怎么在这？")
	await wait(2.0)
	subtitle("被那只土龟圈了好几天。")
	await wait(38.0)

	# 试指挥：最小火球打在内墙上灭，龟不醒
	subtitle("用最小力度试一下，别惊动它。")
	await kitsu.fireball("min", Vector2.RIGHT)
	# 球打在东墙上灭。龟仍 sleep。
	await wait(4.0)
	subtitle("你要不要带我出去？")
	await wait(2.0)

	# 出去：熔同一面东墙，镜头拉开，训练师走进来
	await wall.melt("east")
	await cam.pull_out()
	await trainer.walk_in()
	await kitsu.move_to(YARD)

	# 第一场：按剧本输。出去就打太远，被围，被冲，对着壳砸
	turtle.enclose()
	await kitsu.fireball("full", turtle.position)  # 太远或打壳
	await turtle.charge(kitsu.position)            # 没闪，正中
	turtle.shell()
	await kitsu.fireball("full", turtle.position)  # 对着壳泄愤
	await kitsu.down()
	turtle.enclose()  # 倒地同时墙再抬

	# 失败：镜头推进，走回死角，不是桌面
	await cam.push_in()
	await kitsu.move_to(POCKET)
	await trainer.back_to_pocket()
	await wall.rise_pocket()
	turtle.sleep()

	# 中间教：字幕复盘，不开口令系统
	subtitle("等它冲再闪，让它撞墙。围住了就熔一面。")
	await wait(40.0)

	# 再出去：同一面墙，同一座谷
	await wall.melt("east")
	await cam.pull_out()
	await trainer.walk_in()
	await kitsu.move_to(YARD)

	# 第二场：真打到龟倒。围了熔，冲了闪让它撞墙，壳不打，探头再打
	turtle.enclose()
	await kitsu.magma_fall(wall.nearest())
	await kitsu.flame_dash(Vector2.RIGHT)
	turtle.charge(kitsu.position)
	await kitsu.flame_dash(off_line)
	# 龟撞自己砌的墙或巢石，晕
	turtle.shell()
	await wait_until(turtle.peeking)
	await kitsu.fireball("mid", turtle.feet)
	await turtle.fall()

	# 契约：她开口，字幕，不弹窗
	subtitle("你愿意的话，我跟你走。")
	await wait(20.0)

	# 回家：这才进桌面，咬文件
	await scene.desktop()
	await kitsu.bite("notes.txt")
```

人验收：开窗口，跑 `tutorial_main()`，看这一段自己演完。
听不到声音是对的。
`python3 tools/test_engine.py` 仍是无窗口协议清单，不当演示。
