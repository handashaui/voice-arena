extends Node

## Combat-engine lab. One long function. Section comments name the slice.
## Same tools an agent will call. No story arc. No desktop. No new cage.

const POCKET := Vector2(220, 400)
const YARD := Vector2(520, 400)
const NEST := Vector2(980, 360)
const NEST_ROCK := Vector2(1060, 430)
const LOWLAND := Vector2(480, 600)
const BOULDER_ZONE := Vector2(760, 220)
const CHARGE_LINE := Vector2(1020, 410)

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


func tutorial_main() -> void:
	# 开场：整张谷
	cam.arena()
	turtle.sleep()
	kitsu.stop()
	subtitle("整张谷 · combat lab")
	await wait(0.45)

	# 一段：默认能用
	subtitle("move x,y")
	await kitsu.move_to(Vector2(248, 410))
	subtitle("interact pocket-wall-e")
	await kitsu.interact("pocket-wall-e", "smash")
	subtitle("move x,y yard")
	await kitsu.move_to(YARD)
	subtitle("move dx,dy")
	await kitsu.move_step(1.0, 0.0)
	subtitle("move hop dy<0")
	await kitsu.move_step(0.0, -1.0)
	subtitle("stop while moving")
	kitsu.start_move_to(Vector2(720, 360))
	await wait(0.32)
	kitsu.stop()
	await wait(0.22)

	subtitle("charge on")
	await kitsu.charge(true)
	await wait(0.65)
	subtitle("charge off")
	await kitsu.charge(false)
	subtitle("rest on")
	await kitsu.rest(true)
	await wait(0.65)
	subtitle("rest off")
	await kitsu.rest(false)

	subtitle("cast flame_dash")
	await kitsu.cast("flame_dash", Vector2.RIGHT)
	subtitle("cast fireball")
	await kitsu.cast("fireball", Vector2.RIGHT)
	subtitle("cast magma_fall")
	await kitsu.cast("magma_fall", kitsu.position + Vector2(48, 8))
	subtitle("cast fire_line")
	await kitsu.cast("fire_line", Vector2.RIGHT)
	subtitle("cast flame_bite")
	await kitsu.cast("flame_bite", Vector2.RIGHT)
	subtitle("cast heat_ward")
	await kitsu.cast("heat_ward", Vector2.RIGHT)

	turtle.swamp(LOWLAND)
	await kitsu.move_to(Vector2(500, 560))
	subtitle("interact swamp-1")
	await kitsu.interact("swamp-1", "look")
	turtle.boulder(BOULDER_ZONE)
	await wait(0.55)
	await kitsu.move_to(Vector2(1000, 400))
	subtitle("interact nest_rock")
	await kitsu.interact("nest_rock", "look")

	subtitle("plan_when if 撞过来: 闪开")
	await kitsu.move_to(CHARGE_LINE)
	kitsu.plan_when({"event": "boss_charges", "script": "tools/if_charge_dodge.py"})
	turtle.charge(NEST_ROCK)
	await kitsu.run_plan()
	await wait_until(func() -> bool:
		if api.world == null:
			return true
		return str(api.world._boss_phase) != "charge"
	, 4.0)
	await turtle.shell()
	await wait(0.55)
	turtle.peek()
	await wait_until(turtle.peeking, 3.0)
	await wait(0.4)

	subtitle("combine dash then fireball")
	await kitsu.combine("flame_dash", "fireball", Vector2.LEFT)

	# 二段：改参数还能用
	subtitle("fireball small")
	await kitsu.cast("fireball", Vector2.LEFT, {
		"damage": 6.0, "radius": 8.0, "speed": 280.0, "windup": 0.2, "lifetime": 0.9,
	})
	subtitle("fireball full")
	await kitsu.cast("fireball", Vector2.LEFT, {
		"damage": 32.0, "radius": 18.0, "speed": 420.0, "windup": 0.7, "lifetime": 2.8,
	})
	subtitle("fireball tx,ty")
	await kitsu.cast("fireball", NEST_ROCK, {"speed": 360.0, "damage": 18.0, "radius": 16.0})
	subtitle("dash duration")
	await kitsu.cast("flame_dash", Vector2(0, 1), {
		"speed": 260.0, "duration": 0.5, "lifetime": 0.5, "damage": 10.0,
	})
	subtitle("magma radius")
	await kitsu.cast("magma_fall", LOWLAND, {"radius": 110.0, "damage": 24.0, "windup": 0.18})
	subtitle("line width")
	await kitsu.cast("fire_line", Vector2.LEFT, {"radius": 16.0, "lifetime": 2.0, "damage": 12.0})
	subtitle("flame_bite / heat_ward")
	await kitsu.cast("flame_bite", Vector2.LEFT, {"damage": 22.0, "radius": 36.0})
	await kitsu.cast("heat_ward", Vector2.LEFT, {"lifetime": 1.8})

	await turtle.fall()
	subtitle("lab done")
	await wait(0.55)
