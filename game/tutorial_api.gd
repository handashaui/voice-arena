extends Node

## Thin engine API over existing VFX, camera, earth walls, and turtle FSM.
## Not a second combat system. Not va-bus verbs.

const YARD := Vector2(520, 400)
const POCKET := Vector2(220, 400)
const ARRIVE := 16.0
const KIT := ["fireball", "flame_dash", "magma_fall", "fire_line", "flame_bite", "heat_ward"]

var world: Node
var kitsu: KitsuApi
var turtle: TurtleApi
var trainer: TrainerApi
var cam: CamApi
var wall: WallApi
var scene: SceneApi
var _epoch := 2000


func boot(p_world: Node) -> void:
	world = p_world
	process_mode = Node.PROCESS_MODE_ALWAYS
	kitsu = KitsuApi.new(self)
	turtle = TurtleApi.new(self)
	trainer = TrainerApi.new(self)
	cam = CamApi.new(self)
	wall = WallApi.new(self)
	scene = SceneApi.new(self)


func wait(secs: float) -> void:
	var t: float = maxf(0.0, secs)
	if t <= 0.001:
		if get_tree():
			await get_tree().process_frame
		return
	var until: int = Time.get_ticks_msec() + int(t * 1000.0)
	while Time.get_ticks_msec() < until:
		if get_tree() == null:
			return
		await get_tree().process_frame


func wait_until(cond, timeout: float = 8.0) -> void:
	var until: int = Time.get_ticks_msec() + int(maxf(0.0, timeout) * 1000.0)
	if cond is Callable:
		while Time.get_ticks_msec() < until:
			if bool(cond.call()):
				return
			if get_tree() == null:
				return
			await get_tree().process_frame
		return
	if bool(cond):
		return
	await wait(timeout)


func subtitle(text: String) -> void:
	if world and world.has_method("show_subtitle"):
		world.show_subtitle(text)


func actor_pos(eid: String) -> Vector2:
	if world and world.creatures.has(eid):
		return world.creatures[eid].position
	return Vector2.ZERO


func _next_epoch() -> int:
	_epoch += 1
	return _epoch


func _aim(dir_or_point: Vector2) -> Dictionary:
	if dir_or_point.length() <= 2.0:
		var d := dir_or_point
		if d.length() <= 0.0001:
			d = Vector2.RIGHT
		return {"dx": d.x, "dy": d.y, "aim": {"dx": d.x, "dy": d.y}}
	return {
		"tx": dir_or_point.x,
		"ty": dir_or_point.y,
		"aim": {"x": dir_or_point.x, "y": dir_or_point.y},
	}


func _size_proj(skill: String, size: String) -> Dictionary:
	var s := str(size)
	if skill == "fireball":
		match s:
			"min":
				return {"damage": 6.0, "radius": 8.0, "speed": 280.0, "lifetime": 0.9, "windup": 0.28}
			"full":
				return {"damage": 32.0, "radius": 18.0, "speed": 420.0, "lifetime": 2.8}
			_:
				return {}
	if skill == "flame_dash" and s == "min":
		return {"speed": 300.0, "lifetime": 0.12, "duration": 0.12, "damage": 8.0}
	return {}


func _prep_kitsu() -> void:
	if world == null or not world.creatures.has("c1"):
		return
	var c = world.creatures["c1"]
	if c.has_method("force_idle"):
		c.force_idle()
	elif c.has_method("clear_down"):
		c.clear_down()
	c.mp = c.mp_max
	c.hp = maxf(c.hp, 1.0)
	for sid in KIT:
		c.cd[sid] = 0.0
	if c.cstate == "dead" and c.hp > 0.0:
		c.cstate = "idle"


func cast_kitsu(skill: String, size: String, dir_or_point: Vector2) -> void:
	_prep_kitsu()
	var payload := {
		"verb": "cast",
		"epoch": _next_epoch(),
		"actor": "c1",
		"skill": skill,
	}
	payload.merge(_aim(dir_or_point))
	var proj := _size_proj(skill, size)
	if not proj.is_empty():
		payload["proj"] = proj
	world.apply_action(payload, "c1")
	var windup := 0.2
	if world.skills.has(skill) and typeof(world.skills[skill]) == TYPE_DICTIONARY:
		windup = float(world.skills[skill].get("windup", windup))
	var extra := 0.45
	match skill:
		"fireball":
			extra = 0.7 if size == "min" else 1.1
		"flame_dash":
			extra = 0.45
		"magma_fall":
			extra = 0.85
		"fire_line":
			extra = 0.7
		"flame_bite":
			extra = 0.35
		"heat_ward":
			extra = 0.4
	await wait(windup + extra)


func move_actor(eid: String, pt: Vector2, timeout: float = 5.0) -> void:
	if world == null or not world.creatures.has(eid):
		return
	var c = world.creatures[eid]
	if c.has_method("clear_down"):
		c.clear_down()
	c.apply_move_point(pt, float(c.native_speed))
	var until: int = Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < until:
		if c.position.distance_to(pt) <= ARRIVE:
			c.apply_stop()
			return
		await get_tree().process_frame
	c.apply_stop()


func wait_node(node, pt: Vector2, timeout: float = 5.0) -> void:
	if node == null:
		return
	var until: int = Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < until:
		if node.position.distance_to(pt) <= ARRIVE + 6.0:
			if node.has_method("apply_stop"):
				node.apply_stop()
			return
		await get_tree().process_frame


func wait_cam() -> void:
	if world == null or world._cam == null:
		await wait(0.05)
		return
	await world._cam.settled


class KitsuApi:
	var api

	func _init(p_api) -> void:
		api = p_api

	var position: Vector2:
		get:
			return api.actor_pos("c1")

	func fireball(size, dir_or_point: Vector2) -> void:
		await api.cast_kitsu("fireball", str(size), dir_or_point)

	func flame_dash(dir: Vector2) -> void:
		await api.cast_kitsu("flame_dash", "mid", dir)

	func magma_fall(point: Vector2) -> void:
		await api.cast_kitsu("magma_fall", "mid", point)

	func fire_line(dir: Vector2) -> void:
		await api.cast_kitsu("fire_line", "mid", dir)

	func flame_bite() -> void:
		await api.cast_kitsu("flame_bite", "mid", Vector2.RIGHT)

	func heat_ward() -> void:
		await api.cast_kitsu("heat_ward", "mid", Vector2.RIGHT)

	func move_to(point: Vector2) -> void:
		await api.move_actor("c1", point)

	func stop() -> void:
		if api.world and api.world.creatures.has("c1"):
			api.world.creatures["c1"].apply_stop()

	func down() -> void:
		if api.world and api.world.creatures.has("c1"):
			var c = api.world.creatures["c1"]
			if c.has_method("apply_down"):
				c.apply_down(1.35)
			else:
				c.apply_stun(1.2)
		await api.wait(1.45)
		if api.world and api.world.creatures.has("c1"):
			var c2 = api.world.creatures["c1"]
			if c2.has_method("clear_down"):
				c2.clear_down()
			c2.hp = maxf(c2.hp, c2.hp_max * 0.55)
			c2.mp = c2.mp_max

	func bite(fname: String) -> void:
		if api.world == null:
			return
		api.world.apply_action({
			"verb": "interact",
			"epoch": api._next_epoch(),
			"actor": "c1",
			"target": fname,
			"intent": "bite",
		}, "c1")
		await api.wait(0.7)


class TurtleApi:
	var api
	var peeking: Callable:
		get:
			return func() -> bool:
				return api.world != null and str(api.world._boss_phase) == "peek"

	func _init(p_api) -> void:
		api = p_api

	var position: Vector2:
		get:
			return api.actor_pos("e1")

	var feet: Vector2:
		get:
			return api.actor_pos("e1") + Vector2(0, 22)

	func sleep() -> void:
		if api.world and api.world.has_method("tutorial_sleep_turtle"):
			api.world.tutorial_sleep_turtle()

	func enclose() -> void:
		if api.world and api.world.has_method("tutorial_enclose"):
			api.world.tutorial_enclose()

	func swamp(point: Vector2) -> void:
		if api.world and api.world.has_method("tutorial_swamp"):
			api.world.tutorial_swamp(point)

	func charge(dir: Vector2) -> void:
		if api.world and api.world.has_method("tutorial_charge"):
			api.world.tutorial_charge(dir)
		await api.wait_until(func() -> bool:
			if api.world == null:
				return true
			return str(api.world._boss_phase) != "charge"
		, 4.2)

	func boulder(point: Vector2) -> void:
		if api.world and api.world.has_method("tutorial_boulder"):
			api.world.tutorial_boulder(point)

	func shell() -> void:
		if api.world == null:
			return
		if str(api.world._boss_phase) == "charge":
			await api.wait_until(func() -> bool:
				return str(api.world._boss_phase) != "charge"
			, 4.2)
		if str(api.world._boss_phase) == "stunned":
			await api.wait(0.7)
		if api.world.has_method("tutorial_shell"):
			api.world.tutorial_shell()

	func peek() -> void:
		if api.world and api.world.has_method("tutorial_peek"):
			api.world.tutorial_peek()

	func fall() -> void:
		if api.world and api.world.has_method("_drop_turtle"):
			api.world._drop_turtle()
		await api.wait(1.15)


class TrainerApi:
	var api

	func _init(p_api) -> void:
		api = p_api

	func stand_outside() -> void:
		if api.world and api.world.has_method("tutorial_trainer_outside"):
			api.world.tutorial_trainer_outside()

	func walk_in() -> void:
		if api.world == null:
			return
		var dest: Vector2 = YARD
		if api.world.has_method("tutorial_trainer_walk"):
			api.world.tutorial_trainer_walk(dest)
		await api.wait_node(api.world._trainer, dest, 4.0)

	func follow() -> void:
		if api.world == null or api.world._trainer == null:
			return
		var k: Vector2 = api.actor_pos("c1")
		var dest := k + Vector2(40, 8)
		if api.world.has_method("tutorial_trainer_walk"):
			api.world.tutorial_trainer_walk(dest)

	func back_to_pocket() -> void:
		if api.world == null:
			return
		var dest := Vector2(348, 400)
		if api.world.has_method("tutorial_trainer_walk"):
			api.world.tutorial_trainer_walk(dest)
		await api.wait_node(api.world._trainer, dest, 4.0)


class CamApi:
	var api

	func _init(p_api) -> void:
		api = p_api

	func pocket() -> void:
		if api.world:
			api.world.play_cam("pocket_tight")

	func pull_out() -> void:
		if api.world:
			api.world.play_cam("pull_out")
		await api.wait_cam()

	func push_in() -> void:
		if api.world:
			if api.world.has_method("_clear_combat_walls"):
				api.world._clear_combat_walls()
			api.world.play_cam("push_in")
		await api.wait_cam()

	func arena() -> void:
		if api.world:
			api.world.play_cam("full_arena")


class WallApi:
	var api

	func _init(p_api) -> void:
		api = p_api

	func melt(side: String) -> void:
		if api.world and api.world.has_method("tutorial_melt_side"):
			api.world.tutorial_melt_side(side)
		await api.wait(0.55)

	func rise_pocket() -> void:
		if api.world and api.world.has_method("tutorial_rise_pocket"):
			api.world.tutorial_rise_pocket()
		await api.wait(0.7)

	func nearest() -> Vector2:
		if api.world and api.world.has_method("tutorial_nearest_wall"):
			return api.world.tutorial_nearest_wall(api.actor_pos("c1"))
		return api.actor_pos("c1") + Vector2.RIGHT * 72.0


class SceneApi:
	var api

	func _init(p_api) -> void:
		api = p_api

	func desktop() -> void:
		if api.world and api.world.has_method("tutorial_go_desktop"):
			api.world.tutorial_go_desktop()
		await api.wait(0.6)
