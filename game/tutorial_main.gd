extends Node

## Captain-approved tutorial. One long function. Section comments name the beat.
## Do not wrap this in meet() / try() / exit1() helpers.

const YARD := Vector2(520, 400)
const POCKET := Vector2(220, 400)

var kitsu
var turtle
var trainer
var cam
var wall
var scene
var api


func boot(p_world: Node) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	api = preload("res://tutorial_api.gd").new()
	api.name = "TutorialApi"
	add_child(api)
	api.boot(p_world)
	kitsu = api.kitsu
	turtle = api.turtle
	trainer = api.trainer
	cam = api.cam
	wall = api.wall
	scene = api.scene


func wait(secs: float) -> void:
	await api.wait(secs)


func wait_until(cond, timeout: float = 8.0) -> void:
	await api.wait_until(cond, timeout)


func subtitle(text: String) -> void:
	api.subtitle(text)


var off_line: Vector2:
	get:
		var along: Vector2 = kitsu.position - turtle.position
		if along.length() <= 0.001:
			return Vector2.DOWN
		return Vector2(-along.y, along.x).normalized()


func tutorial_main() -> void:
	# 遇见：死角，龟睡，训练师墙外
	cam.pocket()
	turtle.sleep()
	trainer.stand_outside()
	kitsu.stop()
	subtitle("你怎么在这？")
	await wait(2.0)
	subtitle("被那只土龟圈了好几天。")
	await wait(6.0)

	# 试指挥：最小火球打在内墙上灭，龟不醒
	subtitle("用最小力度试一下，别惊动它。")
	await kitsu.fireball("min", Vector2.RIGHT)
	await wait(2.5)
	subtitle("你要不要带我出去？")
	await wait(2.0)

	# 出去：熔同一面东墙，镜头拉开，训练师走进来
	await wall.melt("east")
	await cam.pull_out()
	await trainer.walk_in()
	await kitsu.move_to(YARD)

	# 第一场：按剧本输。出去就打太远，被围，被冲，对着壳砸
	turtle.enclose()
	await kitsu.fireball("full", turtle.position)
	await turtle.charge(kitsu.position)
	turtle.shell()
	await kitsu.fireball("full", turtle.position)
	await kitsu.down()
	turtle.enclose()

	# 失败：镜头推进，走回死角，不是桌面
	await cam.push_in()
	await kitsu.move_to(POCKET)
	await trainer.back_to_pocket()
	await wall.rise_pocket()
	turtle.sleep()

	# 中间教：字幕复盘
	subtitle("等它冲再闪，让它撞墙。围住了就熔一面。")
	await wait(8.0)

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
	turtle.shell()
	await wait_until(turtle.peeking)
	await kitsu.fireball("mid", turtle.feet)
	await turtle.fall()

	# 契约
	subtitle("你愿意的话，我跟你走。")
	await wait(4.0)

	# 回家：这才进桌面，咬文件
	await scene.desktop()
	await kitsu.bite("notes.txt")
