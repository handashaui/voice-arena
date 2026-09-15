extends Node

## Thin engine API over existing VFX, camera, earth walls, and turtle FSM.
## Combat lab drives the same tools an agent will call via apply_action.
## plan_when is not a wire verb: it feeds tools/if_charge_dodge.py.
## combine is a tool queue, not skill fusion.

const YARD := Vector2(520, 400)
const POCKET := Vector2(220, 400)
const NEST := Vector2(980, 360)
const NEST_ROCK := Vector2(1060, 430)
const LOWLAND := Vector2(480, 600)
const BOULDER_ZONE := Vector2(1120, 500)
const ARRIVE := 16.0
const KIT := ["flame_dash", "fireball", "magma_fall", "fire_line", "flame_bite", "heat_ward"]
const PLAN_SCRIPT := "tools/if_charge_dodge.py"

var world: Node
var kitsu: KitsuApi
var turtle: TurtleApi
var trainer: TrainerApi
var cam: CamApi
var wall: WallApi
var scene: SceneApi
var _epoch := 2000
var _plan: Dictionary = {}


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


func send_tool(name: String, args: Dictionary = {}) -> Dictionary:
	if world == null:
		return {}
	var payload := {"verb": name, "epoch": _next_epoch(), "actor": "c1"}
	for k in args.keys():
		payload[k] = args[k]
	return world.apply_action(payload, "c1")


func _size_proj(skill: String, size: String) -> Dictionary:
	var s := str(size)
	if skill == "fireball":
		match s:
			"min":
				return {"damage": 6.0, "radius": 8.0, "speed": 280.0, "lifetime": 0.9, "windup": 0.28}
			"full":
				return {"damage": 32.0, "radius": 18.0, "speed": 420.0, "lifetime": 2.8, "windup": 0.7}
			_:
				return {}
	if skill == "flame_dash" and s == "min":
		return {"speed": 300.0, "lifetime": 0.12, "duration": 0.12, "damage": 8.0}
	return {}


func cast_kitsu(skill: String, dir_or_point: Vector2, overrides: Dictionary = {}) -> void:
	_prep_kitsu()
	var payload := _aim(dir_or_point)
	payload["skill"] = skill
	if not overrides.is_empty():
		payload["proj"] = overrides.duplicate()
		for k in overrides.keys():
			payload[k] = overrides[k]
	var ack: Dictionary = send_tool("cast", payload)
	if not bool(ack.get("ok", true)):
		printerr("va-bus: tutorial cast %s ack=%s" % [skill, ack])
	var windup := 0.2
	if world and world.skills.has(skill) and typeof(world.skills[skill]) == TYPE_DICTIONARY:
		windup = float(world.skills[skill].get("windup", windup))
	if overrides.has("windup"):
		windup = float(overrides["windup"])
	var extra := 0.35
	match skill:
		"fireball":
			extra = 0.85
			if dir_or_point.length() > 2.0:
				var dist := actor_pos("c1").distance_to(dir_or_point)
				extra = maxf(extra, minf(dist / 360.0, 1.6) + 0.25)
		"flame_dash":
			extra = 0.55
		"magma_fall":
			extra = 0.85
		"fire_line":
			extra = 0.7
		"flame_bite":
			extra = 0.4
		"heat_ward":
			extra = 0.4
	if overrides.has("duration"):
		extra = maxf(extra, float(overrides["duration"]) + 0.18)
	if overrides.has("lifetime") and skill in ["fire_line", "heat_ward", "flame_dash"]:
		extra = maxf(extra, minf(float(overrides["lifetime"]), 1.4))
	await wait(windup + extra)


func move_actor(eid: String, pt: Vector2, timeout: float = 5.0) -> void:
	if eid != "c1":
		if world == null or not world.creatures.has(eid):
			return
		var other = world.creatures[eid]
		if other.has_method("clear_down"):
			other.clear_down()
		other.apply_move_point(pt, float(other.native_speed))
		var until_o: int = Time.get_ticks_msec() + int(timeout * 1000.0)
		while Time.get_ticks_msec() < until_o:
			if other.position.distance_to(pt) <= ARRIVE:
				other.apply_stop()
				return
			await get_tree().process_frame
		other.apply_stop()
		return
	_prep_kitsu()
	send_tool("move", {"x": pt.x, "y": pt.y})
	if world == null or not world.creatures.has("c1"):
		return
	var c = world.creatures["c1"]
	var until: int = Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < until:
		if c.position.distance_to(pt) <= ARRIVE:
			send_tool("stop")
			return
		await get_tree().process_frame
	send_tool("stop")


func move_step(dx: float, dy: float) -> void:
	_prep_kitsu()
	send_tool("move", {"dx": dx, "dy": dy})
	var hop := dy < -0.35 and absf(dy) >= absf(dx) * 0.65
	await wait(0.85 if hop else 0.72)
	send_tool("stop")
	await wait(0.12)


func start_move_to(pt: Vector2) -> void:
	_prep_kitsu()
	send_tool("move", {"x": pt.x, "y": pt.y})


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


func arm_plan(payload) -> void:
	var args: Dictionary = {}
	if payload is Dictionary:
		args = payload
	elif payload is String:
		args = {"event": str(payload)}
	else:
		args = {"event": "boss_charges"}
	if not args.has("event") or str(args.get("event", "")) == "":
		args["event"] = "boss_charges"
	if not args.has("script"):
		args["script"] = PLAN_SCRIPT
	_plan = args.duplicate(true)
	printerr("va-bus: plan_when arm event=%s script=%s" % [args.get("event"), args.get("script")])


func _plan_info(event: String) -> Dictionary:
	var c1: Vector2 = actor_pos("c1")
	var e1: Vector2 = actor_pos("e1")
	var rock: Vector2 = NEST_ROCK
	if world and world.objects.has("nest_rock"):
		rock = world.objects["nest_rock"]["pos"]
	return {
		"event": event,
		"kind": "creature_sense",
		"c1": [c1.x, c1.y],
		"e1": [e1.x, e1.y],
		"nest_rock": [rock.x, rock.y],
	}


func _repo_root() -> String:
	var game_dir := ProjectSettings.globalize_path("res://").rstrip("/")
	return game_dir.get_base_dir()


func _python_bin() -> String:
	var env := OS.get_environment("VA_PYTHON").strip_edges()
	if env != "" and FileAccess.file_exists(env):
		return env
	var venv := _repo_root().path_join(".venv/bin/python")
	if FileAccess.file_exists(venv):
		return venv
	return "python3"


func _write_plan_event(info: Dictionary) -> String:
	var path := OS.get_cache_dir().path_join("va-plan-when.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		path = _repo_root().path_join("data/plan_when_event.json")
		f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify(info))
	f.close()
	return path


func _run_plan_script(info: Dictionary) -> Dictionary:
	var script_rel := str(_plan.get("script", PLAN_SCRIPT))
	var script := _repo_root().path_join(script_rel)
	if not FileAccess.file_exists(script):
		printerr("va-bus: plan_when missing script %s" % script)
		return {}
	var ev_path := _write_plan_event(info)
	var args: PackedStringArray = [script]
	if ev_path != "":
		args.append("--event-file")
		args.append(ev_path)
	else:
		args.append("--event")
		args.append(JSON.stringify(info))
	var output: Array = []
	var rc := OS.execute(_python_bin(), args, output, true, false)
	var blob := ""
	for line in output:
		blob += str(line)
	printerr("va-bus: plan_when python rc=%s out=%s" % [rc, blob.substr(0, 240)])
	var lines := blob.strip_edges().split("\n")
	var last := blob.strip_edges()
	if lines.size() > 0:
		last = str(lines[lines.size() - 1])
	var parsed = JSON.parse_string(last)
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed
	return {}


func _fallback_dodge(info: Dictionary) -> Dictionary:
	var c1: Array = info.get("c1", [520.0, 400.0])
	var e1: Array = info.get("e1", [980.0, 360.0])
	var rock: Array = info.get("nest_rock", [1060.0, 430.0])
	var along := Vector2(float(rock[0]) - float(e1[0]), float(rock[1]) - float(e1[1]))
	if along.length() <= 0.001:
		along = Vector2(float(c1[0]) - float(e1[0]), float(c1[1]) - float(e1[1]))
	if along.length() <= 0.001:
		along = Vector2.RIGHT
	var perp := Vector2(-along.y, along.x)
	var rel := Vector2(float(c1[0]) - float(e1[0]), float(c1[1]) - float(e1[1]))
	if rel.dot(perp) < 0.0:
		perp = -perp
	if perp.length() <= 0.001:
		perp = Vector2.DOWN
	perp = perp.normalized()
	return {"name": "cast", "skill": "flame_dash", "dx": perp.x, "dy": perp.y}


func _apply_tool_dict(raw: Dictionary) -> void:
	var name := str(raw.get("name", raw.get("verb", "")))
	if name == "":
		return
	var args: Dictionary = {}
	if raw.has("arguments") and typeof(raw["arguments"]) == TYPE_DICTIONARY:
		args = (raw["arguments"] as Dictionary).duplicate()
	for k in raw.keys():
		if k in ["name", "verb", "arguments", "event"]:
			continue
		if not args.has(k):
			args[k] = raw[k]
	if name == "plan_when" or name == "combine" or name == "files":
		return
	send_tool(name, args)


func _plan_event_seen(want: String) -> bool:
	if world == null:
		return false
	for ev in world._world_events:
		if str(ev.get("event", "")) == want:
			return true
	return str(world._boss_phase) == "charge" or str(world._boss_phase) == "windup"


func run_armed_plan() -> void:
	if _plan.is_empty():
		return
	var want := str(_plan.get("event", "boss_charges"))
	var until: int = Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < until:
		if _plan_event_seen(want):
			break
		await get_tree().process_frame
	if not _plan_event_seen(want):
		printerr("va-bus: plan_when missed event=%s" % want)
		return
	var info := _plan_info(want)
	var action := _run_plan_script(info)
	if action.is_empty() or str(action.get("name", action.get("verb", ""))) == "":
		action = _fallback_dodge(info)
		printerr("va-bus: plan_when fallback dodge")
	_apply_tool_dict(action)
	printerr("va-bus: plan_when dodge %s" % str(action.get("skill", action.get("name", ""))))
	_plan = {}
	await wait(0.45)


func combine_queue(a: String, b: String, dir_or_point: Vector2 = Vector2.RIGHT) -> void:
	printerr("va-bus: combine queue %s then %s" % [a, b])
	await cast_kitsu(a, dir_or_point, {})
	await wait(0.12)
	await cast_kitsu(b, dir_or_point, {})


class KitsuApi:
	var api

	func _init(p_api) -> void:
		api = p_api

	var position: Vector2:
		get:
			return api.actor_pos("c1")

	func fireball(size, dir_or_point: Vector2) -> void:
		await api.cast_kitsu("fireball", dir_or_point, api._size_proj("fireball", str(size)))

	func flame_dash(dir: Vector2) -> void:
		await api.cast_kitsu("flame_dash", dir, {})

	func magma_fall(point: Vector2) -> void:
		await api.cast_kitsu("magma_fall", point, {})

	func fire_line(dir: Vector2) -> void:
		await api.cast_kitsu("fire_line", dir, {})

	func flame_bite() -> void:
		await api.cast_kitsu("flame_bite", Vector2.RIGHT, {})

	func heat_ward() -> void:
		await api.cast_kitsu("heat_ward", Vector2.RIGHT, {})

	func cast(skill: String, dir_or_point: Vector2 = Vector2.RIGHT, overrides: Dictionary = {}) -> void:
		await api.cast_kitsu(skill, dir_or_point, overrides)

	func move_to(point: Vector2) -> void:
		await api.move_actor("c1", point)

	func move_step(dx: float, dy: float) -> void:
		await api.move_step(dx, dy)

	func start_move_to(point: Vector2) -> void:
		api.start_move_to(point)

	func stop() -> void:
		api.send_tool("stop")

	func charge(on: bool) -> void:
		api.send_tool("charge", {"on": on})
		await api.wait(0.05)

	func rest(on: bool) -> void:
		api.send_tool("rest", {"on": on})
		await api.wait(0.05)

	func interact(target: String, intent: String = "") -> void:
		var args := {"target": target}
		if intent != "":
			args["intent"] = intent
		api.send_tool("interact", args)
		await api.wait(0.75)

	func plan_when(payload) -> void:
		api.arm_plan(payload)

	func run_plan() -> void:
		await api.run_armed_plan()

	func combine(a: String, b: String, dir: Vector2 = Vector2.RIGHT) -> void:
		await api.combine_queue(a, b, dir)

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
		await interact(fname, "bite")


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
			await api.wait(0.45)
		if api.world.has_method("tutorial_shell"):
			api.world.tutorial_shell()

	func peek() -> void:
		if api.world and api.world.has_method("tutorial_peek"):
			api.world.tutorial_peek()

	func fall() -> void:
		if api.world and api.world.has_method("_drop_turtle"):
			api.world._drop_turtle()
		await api.wait(1.0)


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
