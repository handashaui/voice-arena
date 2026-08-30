extends Node2D

const ARENA_W := 1280.0
const ARENA_H := 720.0
const ARENA := {"w": 1280, "h": 720, "origin": "top_left", "y_down": true, "unit": "px"}
const ORIGIN_OFFSET := 32.0
const VERBS := ["move", "stop", "charge", "rest", "cast"]
const DEFAULT_PERSONA := "fox"
const _CreatureGD := preload("res://creature.gd")
const _ProjectileGD := preload("res://projectile.gd")
const _BootFlowGD := preload("res://boot_flow.gd")
const PROJ_DEFAULTS := {
	"speed": 400.0,
	"damage": 16.0,
	"lifetime": 2.8,
	"radius": 14.0,
	"mp_cost": 12.0,
	"hp_cost": 0.0,
	"pierce": 0,
	"homing": false,
	"knockback": 0.0,
	"friendly_fire": false,
	"min_charge": 0.0,
}
const CLASH_RATIO := 1.5

var skills := {}
var personas := {}
var creatures := {}
var walls := []
var bus: Node
var _proj_seq := 0
var _chroma: ShaderMaterial
var _tex_hero := {}
var _tex_enemy := {}
var _tex_fireball: Texture2D
var _tex_tornado: Texture2D
var _tex_melee: Texture2D
var _hud: Label
var _last_dt := 1.0 / 60.0
var _windups: Array = []
var _loco_demo := false
var match_live := true
var _boot: Node
var _player_persona := DEFAULT_PERSONA


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	_windups = []
	_build_arena()
	_load_skills()
	_load_personas()
	_load_art()
	_spawn_creatures()
	_parse_loco_demo()
	bus = $Bus
	bus.start(self)
	_build_hud()
	_maybe_boot()
	if _loco_demo:
		_start_loco_demo()


func _physics_process(delta: float) -> void:
	_last_dt = delta
	Engine.time_scale = 1.0
	if get_tree().paused:
		get_tree().paused = false
	if bus:
		bus.service_physics()
	_tick_windups(delta)
	_tick_clashes()


func _build_arena() -> void:
	var tex := _load_arena_map()
	if tex != null:
		var spr := Sprite2D.new()
		spr.name = "ArenaMap"
		spr.texture = tex
		spr.centered = false
		spr.position = Vector2.ZERO
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var sz := tex.get_size()
		# F bowl is already a 1280x720 3/4 painting. Do not squash a different
		# aspect onto a flat top-down board.
		if sz.x > 0.0 and sz.y > 0.0:
			if abs(sz.x - ARENA_W) < 2.0 and abs(sz.y - ARENA_H) < 2.0:
				spr.scale = Vector2.ONE
			else:
				spr.scale = Vector2(ARENA_W / sz.x, ARENA_H / sz.y)
		spr.z_index = -10
		add_child(spr)
	else:
		printerr("va-bus: no arena map texture, using ColorRect floor")
		var bg := ColorRect.new()
		bg.color = Color(0.07, 0.09, 0.14, 1)
		bg.size = Vector2(ARENA_W, ARENA_H)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.z_index = -10
		add_child(bg)
		var floor := ColorRect.new()
		floor.color = Color(0.11, 0.14, 0.20, 1)
		floor.position = Vector2(16, 16)
		floor.size = Vector2(ARENA_W - 32.0, ARENA_H - 32.0)
		floor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		floor.z_index = -9
		add_child(floor)
	var cam := Camera2D.new()
	cam.name = "ArenaCam"
	cam.enabled = true
	cam.position = Vector2(ARENA_W * 0.5, ARENA_H * 0.5)
	cam.ignore_rotation = true
	add_child(cam)
	cam.make_current()
	walls = [
		{"id": "wall-n", "pos": Vector2(640, 8), "size": Vector2(1280, 16), "facing": Vector2(0, 1)},
		{"id": "wall-s", "pos": Vector2(640, 712), "size": Vector2(1280, 16), "facing": Vector2(0, -1)},
		{"id": "wall-w", "pos": Vector2(8, 360), "size": Vector2(16, 720), "facing": Vector2(1, 0)},
		{"id": "wall-e", "pos": Vector2(1272, 360), "size": Vector2(16, 720), "facing": Vector2(-1, 0)},
	]
	var draw_wall_vis := tex == null
	for w in walls:
		_make_wall(w, draw_wall_vis)


func _make_wall(w: Dictionary, draw_vis: bool = true) -> void:
	var body := StaticBody2D.new()
	body.position = w["pos"]
	body.collision_layer = 4
	body.collision_mask = 0
	body.add_to_group("wall")
	body.set_meta("eid", w["id"])
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = w["size"]
	cs.shape = rect
	body.add_child(cs)
	if draw_vis:
		var vis := ColorRect.new()
		vis.color = Color(0.18, 0.22, 0.30, 1)
		vis.size = w["size"]
		vis.position = -w["size"] * 0.5
		vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(vis)
	add_child(body)


func _contracts_path(name: String) -> String:
	var game_dir := ProjectSettings.globalize_path("res://").rstrip("/")
	return game_dir.get_base_dir().path_join("contracts").path_join(name)


func _load_skills() -> void:
	var path := _contracts_path("skills.json")
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt) if not txt.is_empty() else null
	if typeof(parsed) == TYPE_DICTIONARY:
		skills = parsed
	else:
		printerr("va-bus: could not load skills.json at %s, using fireball fallback" % path)
		skills = {
			"fireball": {
				"kind": "projectile", "speed": 400, "damage": 16, "lifetime": 2.8, "radius": 14,
				"mp_cost": 12, "hp_cost": 0, "pierce": 0, "homing": false,
				"knockback": 120, "friendly_fire": false, "cooldown": 0.8, "windup": 0.45,
				"min_charge": 0.5,
			}
		}


func _load_personas() -> void:
	var path := _contracts_path("personas.json")
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt) if not txt.is_empty() else null
	if typeof(parsed) == TYPE_DICTIONARY:
		personas = parsed
	else:
		printerr("va-bus: could not load personas.json at %s, using fox fallback" % path)
		personas = {
			"fox": {
				"id": "fox",
				"name": "火狐",
				"stats": {"hp_max": 100, "mp_max": 50, "move_speed": 200},
				"locomotion": {"fly": false, "jump": true},
				"skills": ["fireball", "iron_claw", "spark"],
			}
		}


func _repo_root() -> String:
	var game_dir := ProjectSettings.globalize_path("res://").rstrip("/")
	return game_dir.get_base_dir()


func _repo_art_dir() -> String:
	return _repo_root().path_join("docs/design/concept-art/keyed")


func _design_dir() -> String:
	return _repo_root().path_join("docs/design")


func _load_arena_map() -> Texture2D:
	# Locked v1 floor is F 3/4 bowl (water / empty stands / curved south).
	var names := [
		_design_dir().path_join("arena/layout-f-bowl.jpg"),
		_repo_art_dir().path_join("pixel-arena.jpg"),
		_repo_art_dir().path_join("pixel-battlefield.png"),
		_repo_art_dir().path_join("pixel-battlefield.jpg"),
		_repo_art_dir().path_join("pixel-battlefield-small.jpg"),
	]
	for path in names:
		if not FileAccess.file_exists(path):
			continue
		var img := Image.new()
		if img.load(path) != OK:
			printerr("va-bus: failed to load arena map %s" % path)
			continue
		printerr("va-bus: arena map %s %dx%d" % [path, img.get_width(), img.get_height()])
		return ImageTexture.create_from_image(img)
	return null


func _want_boot() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if str(OS.get_environment("VA_SKIP_BOOT")) in ["1", "true", "yes"]:
		return false
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s == "--skip-boot" or s == "--loco-demo":
			return false
	return true


func _maybe_boot() -> void:
	if not _want_boot():
		match_live = true
		return
	match_live = false
	_boot = _BootFlowGD.new()
	if _boot.has_method("configure"):
		_boot.configure(self)
	_boot.match_start.connect(_on_match_start)
	add_child(_boot)
	if _hud:
		_hud.text = "Hey Kitsu!"


func _on_match_start(persona_id: String) -> void:
	var pid: String = persona_id if personas.has(persona_id) else DEFAULT_PERSONA
	_player_persona = pid
	bind_persona("c1", pid)
	match_live = true
	if _hud:
		_hud.text = "va-bus v1  persona=%s" % pid
	printerr("va-bus: match start persona=%s" % pid)


func _load_art() -> void:
	var sh := load("res://chroma_key.gdshader")
	_chroma = ShaderMaterial.new()
	if sh:
		_chroma.shader = sh
	var d := _repo_art_dir()
	var hero_idle := _load_tex(d.path_join("pixel-idle.png"), Color(0.95, 0.55, 0.22))
	var enemy_idle := _load_tex(d.path_join("pixel-enemy.png"), Color(0.45, 0.62, 0.78))
	_tex_hero = {
		"idle": _load_clip(d, "pixel-fox-idle", hero_idle),
		"walk": _load_clip(d, "pixel-fox-walk", hero_idle),
		"charging": [_load_tex(d.path_join("pixel-charge.png"), Color(1.0, 0.45, 0.15))],
		"casting": [_load_tex(d.path_join("pixel-cast.png"), Color(1.0, 0.6, 0.2))],
		"dead": [_load_tex(d.path_join("pixel-down.png"), Color(0.5, 0.35, 0.25))],
	}
	_tex_enemy = {
		"idle": _load_clip(d, "pixel-wolf-idle", enemy_idle),
		"walk": _load_clip(d, "pixel-wolf-walk", enemy_idle),
		"charging": [enemy_idle],
		"casting": [enemy_idle],
		"dead": [enemy_idle],
	}
	_tex_fireball = _load_tex(d.path_join("pixel-fireball.png"), Color(1.0, 0.45, 0.12))
	_tex_tornado = _blob(Color(0.45, 0.78, 0.72), 64)
	_tex_melee = _blob(Color(0.95, 0.75, 0.28), 32)


func _load_clip(d: String, stem: String, fallback: Texture2D) -> Array:
	var frames: Array = []
	for i in 16:
		var path := d.path_join("%s-%02d.png" % [stem, i])
		if not FileAccess.file_exists(path):
			break
		frames.append(_load_tex(path, Color(0.9, 0.4, 0.7)))
	if frames.is_empty() and fallback:
		frames.append(fallback)
	return frames


func _parse_loco_demo() -> void:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--loco-demo":
			_loco_demo = true


func _start_loco_demo() -> void:
	if creatures.has("c1"):
		creatures["c1"].apply_move_point(Vector2(1040.0, 360.0), Creature.DEFAULT_SPEED)
	if creatures.has("e1"):
		creatures["e1"].apply_move_dir(Vector2(-1.0, 0.15), Creature.SPEED_SLOW)
	if _hud:
		_hud.text = "va-bus v1  loco demo"
	get_tree().create_timer(4.0).timeout.connect(_loco_demo_quit)


func _loco_demo_quit() -> void:
	get_tree().quit(0)


func _load_tex(path: String, fallback: Color) -> Texture2D:
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load(path) == OK:
			img = _trim_sprite(img)
			return ImageTexture.create_from_image(img)
	printerr("va-bus: placeholder texture for %s" % path)
	return _blob(fallback, 48)


func _trim_sprite(img: Image) -> Image:
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var minx := w
	var miny := h
	var maxx := -1
	var maxy := -1
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a < 0.08:
				continue
			if c.r < 0.04 and c.g < 0.04 and c.b < 0.04:
				continue
			if c.r > 0.55 and c.b > 0.55 and c.g < 0.42:
				continue
			if x < minx:
				minx = x
			if y < miny:
				miny = y
			if x > maxx:
				maxx = x
			if y > maxy:
				maxy = y
	if maxx < minx:
		return img
	var pad := 2
	minx = maxi(0, minx - pad)
	miny = maxi(0, miny - pad)
	maxx = mini(w - 1, maxx + pad)
	maxy = mini(h - 1, maxy + pad)
	return img.get_region(Rect2i(minx, miny, maxx - minx + 1, maxy - miny + 1))


func _blob(color: Color, size: int) -> Texture2D:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r := size * 0.5
	var c := Vector2(r, r)
	for y in size:
		for x in size:
			if Vector2(x + 0.5, y + 0.5).distance_to(c) <= r - 1.0:
				img.set_pixel(x, y, color)
	return ImageTexture.create_from_image(img)


func _spawn_creatures() -> void:
	var c1 := _CreatureGD.new()
	c1.setup("c1", 0, Vector2(200, 360), Vector2.RIGHT, _tex_hero, true, Vector2(ARENA_W, ARENA_H), _chroma)
	add_child(c1)
	creatures["c1"] = c1
	if personas.has(DEFAULT_PERSONA):
		c1.apply_persona(personas[DEFAULT_PERSONA], true)
	var e1 := _CreatureGD.new()
	e1.setup("e1", 1, Vector2(980, 360), Vector2.LEFT, _tex_enemy, false, Vector2(ARENA_W, ARENA_H), _chroma)
	add_child(e1)
	creatures["e1"] = e1
	if personas.has(DEFAULT_PERSONA):
		e1.apply_persona(personas[DEFAULT_PERSONA], true)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 8)
	_hud.add_theme_font_size_override("font_size", 14)
	_hud.add_theme_color_override("font_color", Color(0.75, 0.82, 0.9))
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(_hud)
	_hud.text = "va-bus v1"


func set_hud(text: String) -> void:
	if _hud:
		_hud.text = text


func arena_info() -> Dictionary:
	return ARENA.duplicate()


func has_creature(id: String) -> bool:
	return creatures.has(id)


func persona_ids() -> Array:
	return personas.keys()


func bind_persona(actor_id: String, persona_id: String) -> Dictionary:
	if not personas.has(persona_id):
		return {"ok": false, "code": "unknown_persona", "msg": "unknown persona %s" % persona_id}
	if not creatures.has(actor_id):
		return {"ok": false, "code": "bind_failed", "msg": "unknown actor"}
	var c = creatures[actor_id]
	var row: Dictionary = personas[persona_id]
	var refill: bool = c.persona != persona_id
	c.apply_persona(row, refill)
	return {"ok": true, "persona": persona_id}


func first_unbound(bound: Array) -> String:
	for id in ["c1", "e1"]:
		if not (id in bound):
			return id
	return ""


func entity_pos(id: String):
	if creatures.has(id):
		return creatures[id].position
	for w in walls:
		if w["id"] == id:
			return w["pos"]
	for p in $Projectiles.get_children():
		if p.is_in_group("projectile") and p.eid == id:
			return p.position
	return null


func apply_speech(payload: Dictionary) -> void:
	if typeof(payload) != TYPE_DICTIONARY:
		return
	var actor := str(payload.get("actor", ""))
	if not creatures.has(actor):
		return
	creatures[actor].say(str(payload.get("text", "")))


func apply_action(payload: Dictionary, bound_actor: String) -> Dictionary:
	if not match_live:
		return _ack(false, str(payload.get("verb", "")), _as_int(payload.get("epoch", 0)), bound_actor, "busy", "boot")
	if bound_actor == "":
		return _ack(false, str(payload.get("verb", "")), _as_int(payload.get("epoch", 0)), bound_actor, "not_bound", "action before hello_ok")
	if typeof(payload) != TYPE_DICTIONARY:
		return _ack(false, "", 0, bound_actor, "bad_args", "payload must be object")
	if not payload.has("verb"):
		return _ack(false, "", _as_int(payload.get("epoch", 0)), bound_actor, "unknown_verb", "verb required")
	if not payload.has("epoch") or not _is_num(payload["epoch"]):
		return _ack(false, str(payload["verb"]), 0, bound_actor, "bad_args", "epoch required")
	var verb := str(payload["verb"])
	var epoch := _as_int(payload["epoch"])
	var actor_id := str(payload["actor"]) if payload.has("actor") else bound_actor
	if actor_id == "":
		actor_id = bound_actor
	if not VERBS.has(verb):
		return _ack(false, verb, epoch, actor_id, "unknown_verb", "verb not in the five")
	if not creatures.has(actor_id):
		return _ack(false, verb, epoch, actor_id, "unknown_entity", "actor not in world")
	var c = creatures[actor_id]
	if c.cstate == "dead" and verb != "":
		return _ack(false, verb, epoch, actor_id, "dead", "actor is dead")
	if c.cstate == "stunned":
		return _ack(false, verb, epoch, actor_id, "busy", "actor is stunned")
	match verb:
		"move":
			return _verb_move(c, payload, epoch)
		"stop":
			c.apply_stop()
			return _ack(true, verb, epoch, c.eid, "", "")
		"charge":
			return _verb_charge(c, payload, epoch)
		"rest":
			return _verb_rest(c, payload, epoch)
		"cast":
			return _verb_cast(c, payload, epoch)
	return _ack(false, verb, epoch, actor_id, "unknown_verb", "verb not in the five")


func _verb_move(c, p: Dictionary, epoch: int) -> Dictionary:
	if c.cstate == "resting":
		return _ack(false, "move", epoch, c.eid, "busy", "actor is resting")
	if c.is_dashing():
		return _ack(false, "move", epoch, c.eid, "busy", "actor is dashing")
	var has_pt := p.has("x") or p.has("y")
	var has_dir := p.has("dx") or p.has("dy")
	if has_pt and has_dir:
		return _ack(false, "move", epoch, c.eid, "bad_args", "point and direction both present")
	if not has_pt and not has_dir:
		return _ack(false, "move", epoch, c.eid, "bad_args", "need x,y or dx,dy")
	var speed: float = float(c.native_speed)
	if p.has("speed"):
		if not _is_num(p["speed"]) or not is_finite(float(p["speed"])):
			return _ack(false, "move", epoch, c.eid, "bad_args", "speed not finite")
		speed = clampf(float(p["speed"]), Creature.MOVE_SPEED_MIN, Creature.MOVE_SPEED_MAX)
	if has_pt:
		if not p.has("x") or not p.has("y") or not _is_num(p["x"]) or not _is_num(p["y"]):
			return _ack(false, "move", epoch, c.eid, "bad_args", "x and y required")
		if not is_finite(float(p["x"])) or not is_finite(float(p["y"])):
			return _ack(false, "move", epoch, c.eid, "bad_args", "non-finite number")
		c.apply_move_point(Vector2(float(p["x"]), float(p["y"])), speed)
		return _ack(true, "move", epoch, c.eid, "", "")
	if not p.has("dx") or not p.has("dy") or not _is_num(p["dx"]) or not _is_num(p["dy"]):
		return _ack(false, "move", epoch, c.eid, "bad_args", "dx and dy required")
	if not is_finite(float(p["dx"])) or not is_finite(float(p["dy"])):
		return _ack(false, "move", epoch, c.eid, "bad_args", "non-finite number")
	var d := Vector2(float(p["dx"]), float(p["dy"]))
	if d.length() <= 0.0001:
		return _ack(false, "move", epoch, c.eid, "bad_args", "direction (0,0) is invalid")
	c.apply_move_dir(d, speed)
	return _ack(true, "move", epoch, c.eid, "", "")


func _verb_charge(c, p: Dictionary, epoch: int) -> Dictionary:
	if c.is_dashing():
		return _ack(false, "charge", epoch, c.eid, "busy", "actor is dashing")
	if not p.has("on") or typeof(p["on"]) != TYPE_BOOL:
		return _ack(false, "charge", epoch, c.eid, "bad_args", "on bool required")
	c.apply_charge(bool(p["on"]))
	return _ack(true, "charge", epoch, c.eid, "", "")


func _verb_rest(c, p: Dictionary, epoch: int) -> Dictionary:
	if c.is_dashing():
		return _ack(false, "rest", epoch, c.eid, "busy", "actor is dashing")
	if not p.has("on") or typeof(p["on"]) != TYPE_BOOL:
		return _ack(false, "rest", epoch, c.eid, "bad_args", "on bool required")
	c.apply_rest(bool(p["on"]))
	return _ack(true, "rest", epoch, c.eid, "", "")


func _verb_cast(c, p: Dictionary, epoch: int) -> Dictionary:
	if c.cstate == "resting":
		return _ack(false, "cast", epoch, c.eid, "busy", "actor is resting")
	if not p.has("skill"):
		return _ack(false, "cast", epoch, c.eid, "bad_args", "skill required")
	var skill := str(p["skill"])
	if not skills.has(skill):
		return _ack(false, "cast", epoch, c.eid, "unknown_skill", "unknown skill %s" % skill)
	if not c.knows(skill):
		return _ack(false, "cast", epoch, c.eid, "not_learned", "persona %s has not learned %s" % [c.persona, skill])
	var desc := _merge_proj(skills[skill], p.get("proj", {}))
	if float(c.cd.get(skill, 0.0)) > 0.0:
		return _ack(false, "cast", epoch, c.eid, "on_cooldown", "cd %s %s" % [skill, c.cd[skill]])
	var mp_cost := float(desc.get("mp_cost", 10))
	var hp_cost := float(desc.get("hp_cost", 0))
	if c.mp < mp_cost:
		return _ack(false, "cast", epoch, c.eid, "insufficient_mp", "mp %s < %s" % [c.mp, mp_cost])
	if c.hp < hp_cost:
		return _ack(false, "cast", epoch, c.eid, "insufficient_hp", "hp %s < %s" % [c.hp, hp_cost])
	var min_charge := 0.0
	if typeof(skills[skill]) == TYPE_DICTIONARY:
		min_charge = float(skills[skill].get("min_charge", 0.0))
	if c.charge + 0.0001 < min_charge:
		return _ack(false, "cast", epoch, c.eid, "insufficient_charge", "charge %s < %s" % [c.charge, min_charge])
	var origin_res := _resolve_origin(c, p)
	if not origin_res["ok"]:
		return _ack(false, "cast", epoch, c.eid, origin_res["code"], origin_res["msg"])
	var origin: Vector2 = origin_res["value"]
	if origin.x < 0.0 or origin.y < 0.0 or origin.x > ARENA_W or origin.y > ARENA_H:
		return _ack(false, "cast", epoch, c.eid, "out_of_bounds", "origin outside arena")
	var aim_res := _resolve_aim(c, p, origin)
	if not aim_res["ok"]:
		return _ack(false, "cast", epoch, c.eid, aim_res["code"], aim_res["msg"])
	var dir: Vector2 = aim_res["dir"]
	var home_id := str(aim_res.get("entity", ""))
	var ch: float = float(c.consume_charge())
	if ch > 0.0:
		desc["damage"] = float(desc["damage"]) * (1.0 + ch)
	c.mp = maxf(0.0, c.mp - mp_cost)
	c.hp = maxf(0.0, c.hp - hp_cost)
	var cd_secs := float(skills[skill].get("cooldown", 0.0)) if typeof(skills[skill]) == TYPE_DICTIONARY else 0.0
	c.set_cooldown(skill, cd_secs)
	c.facing = dir
	if c.is_dashing():
		c.finish_dash(false)
	var windup := float(desc.get("windup", 0.0))
	c.begin_cast(windup)
	var job := {
		"left": windup,
		"eid": c.eid,
		"skill": skill,
		"origin": origin,
		"dir": dir,
		"desc": desc,
		"home_id": home_id,
	}
	if windup <= 0.0001:
		_execute_skill(job)
	else:
		_windups.append(job)
	return _ack(true, "cast", epoch, c.eid, "", "")


func _tick_windups(delta: float) -> void:
	if _windups.is_empty():
		return
	var keep: Array = []
	for job in _windups:
		job["left"] = float(job.get("left", 0.0)) - delta
		var eid := str(job.get("eid", ""))
		if not creatures.has(eid):
			continue
		var c = creatures[eid]
		if c.cstate == "dead":
			continue
		if float(job["left"]) <= 0.0:
			_execute_skill(job)
		else:
			keep.append(job)
	_windups = keep


func _execute_skill(job: Dictionary) -> void:
	var eid := str(job.get("eid", ""))
	if not creatures.has(eid):
		return
	var c = creatures[eid]
	if c.cstate == "dead":
		return
	var skill := str(job.get("skill", ""))
	var dir: Vector2 = job.get("dir", c.facing)
	if dir.length() <= 0.0001:
		dir = c.facing if c.facing.length() > 0.0001 else Vector2.RIGHT
	c.facing = dir
	var origin: Vector2 = c.position + dir * ORIGIN_OFFSET
	var desc: Dictionary = job.get("desc", {})
	var kind := str(desc.get("kind", "projectile"))
	match kind:
		"melee":
			_spawn_melee(skill, c, origin, dir, desc)
		"dash":
			_start_dash(c, dir, skill, desc)
		_:
			_spawn_projectile(skill, c, origin, dir, desc, str(job.get("home_id", "")))


func _skill_tex(skill: String) -> Texture2D:
	match skill:
		"tornado", "gust":
			return _tex_tornado
		"iron_claw", "flurry", "dash_cut", "dart":
			return _tex_melee
		_:
			return _tex_fireball


func _spawn_projectile(skill: String, c, origin: Vector2, dir: Vector2, desc: Dictionary, home_id: String) -> void:
	_proj_seq += 1
	var p := _ProjectileGD.new()
	var tex: Texture2D = _skill_tex(skill)
	p.setup(self, "p-%d" % _proj_seq, skill, c.eid, c.team, origin, dir, desc, tex, _chroma, home_id)
	$Projectiles.add_child(p)


func _spawn_melee(skill: String, c, origin: Vector2, dir: Vector2, desc: Dictionary) -> void:
	var m := desc.duplicate(true)
	m["kind"] = "melee"
	m["speed"] = 0
	var reach := float(m.get("range", m.get("radius", 28)))
	var rad := float(m.get("radius", reach))
	m["radius"] = rad
	if not m.has("lifetime"):
		m["lifetime"] = 0.12
	var pos: Vector2 = c.position + dir.normalized() * minf(reach * 0.5, ORIGIN_OFFSET + rad)
	_spawn_projectile(skill, c, pos, dir, m, "")


func _start_dash(c, dir: Vector2, skill: String, desc: Dictionary) -> void:
	var duration := float(desc.get("duration", 0.2))
	var speed := float(desc.get("speed", c.native_speed * 1.5))
	c.start_dash(dir, speed, duration, {
		"skill": skill,
		"damage": float(desc.get("damage", 20)),
		"up_speed": float(desc.get("up_speed", 0)),
		"radius": float(desc.get("radius", 28)),
		"knockback": float(desc.get("knockback", 0)),
		"range": float(desc.get("range", 60)),
		"desc": desc,
	})


func _first_enemy_near(c, radius: float):
	for id in creatures.keys():
		var other = creatures[id]
		if other == c or other.cstate == "dead":
			continue
		if other.team == c.team:
			continue
		if c.position.distance_to(other.position) <= radius + c.body_radius() + other.body_radius():
			return other
	return null


func on_dash_moved(c) -> void:
	if not c.is_dashing() or c.dash_already_hit():
		return
	var other = _first_enemy_near(c, c.dash_radius())
	if other == null:
		return
	_resolve_dash_hit(c, other)


func on_dash_ended(c) -> void:
	if not c.is_dashing():
		return
	var skill: String = str(c.dash_skill())
	if skill == "eagle_strike":
		c.finish_dash(true)
	elif skill == "dash_cut":
		_melee_from_dash(c)
		c.finish_dash(false)
	else:
		c.finish_dash(false)


func _resolve_dash_hit(c, other) -> void:
	c.mark_dash_hit()
	var skill: String = str(c.dash_skill())
	var kb: Vector2 = c.facing * float(c.dash_knockback())
	if skill == "eagle_strike":
		other.take_hit(c.dash_damage(), kb)
		c.finish_dash(true)
	elif skill == "dash_cut":
		_melee_from_dash(c)
		c.finish_dash(false)
	else:
		other.take_hit(c.dash_damage(), kb)
		c.finish_dash(false)


func _melee_from_dash(c) -> void:
	var desc: Dictionary = c.dash_desc()
	var m := desc.duplicate(true)
	m["kind"] = "melee"
	m["hits"] = 1
	m["lifetime"] = float(m.get("lifetime", 0.12))
	if m.get("lifetime", 0) == 0:
		m["lifetime"] = 0.12
	_spawn_melee(c.dash_skill(), c, c.position + c.facing * ORIGIN_OFFSET, c.facing, m)


func _merge_proj(catalog, override) -> Dictionary:
	var desc := PROJ_DEFAULTS.duplicate(true)
	if typeof(catalog) == TYPE_DICTIONARY:
		for k in catalog.keys():
			if k in ["cooldown", "name"]:
				continue
			desc[k] = catalog[k]
	if typeof(override) == TYPE_DICTIONARY:
		for k in override.keys():
			if k in ["cooldown", "name", "kind", "min_charge"]:
				continue
			desc[k] = override[k]
	return desc


func _tick_clashes() -> void:
	if not has_node("Projectiles"):
		return
	var projs: Array = []
	for node in $Projectiles.get_children():
		if node.is_in_group("projectile") and node.travel and str(node.proj_state) != "dead":
			projs.append(node)
	var n := projs.size()
	for i in n:
		var a = projs[i]
		if str(a.proj_state) == "dead":
			continue
		for j in range(i + 1, n):
			var b = projs[j]
			if str(b.proj_state) == "dead":
				continue
			resolve_projectile_clash(a, b)


func resolve_projectile_clash(a, b) -> void:
	if a == null or b == null:
		return
	if str(a.proj_state) == "dead" or str(b.proj_state) == "dead":
		return
	if not a.travel or not b.travel:
		return
	if int(a.team) == int(b.team):
		return
	var reach: float = float(a.radius) + float(b.radius)
	if a.position.distance_to(b.position) > reach:
		return
	var pa: float = a.clash_power()
	var pb: float = b.clash_power()
	var lo: float = minf(pa, pb)
	var hi: float = maxf(pa, pb)
	if lo <= 0.0001:
		return
	if hi / lo <= CLASH_RATIO:
		a.fizzle()
		b.fizzle()
	elif pa < pb:
		a.fizzle()
	else:
		b.fizzle()


func _resolve_origin(c, p: Dictionary) -> Dictionary:
	if not p.has("origin") or str(p["origin"]) == "self":
		var face: Vector2 = c.facing if c.facing.length() > 0.001 else Vector2.RIGHT
		return {"ok": true, "value": c.position + face.normalized() * ORIGIN_OFFSET}
	var o = p["origin"]
	if o is Array and o.size() >= 2 and _is_num(o[0]) and _is_num(o[1]):
		if not is_finite(float(o[0])) or not is_finite(float(o[1])):
			return {"ok": false, "code": "bad_args", "msg": "origin not finite"}
		return {"ok": true, "value": Vector2(float(o[0]), float(o[1]))}
	return {"ok": false, "code": "bad_args", "msg": "origin must be self or [x,y]"}


func _resolve_aim(c, p: Dictionary, origin: Vector2) -> Dictionary:
	if not p.has("aim") or typeof(p["aim"]) != TYPE_DICTIONARY:
		return {"ok": false, "code": "bad_args", "msg": "aim required"}
	var aim: Dictionary = p["aim"]
	var has_ent := aim.has("entity") and str(aim["entity"]) != ""
	var has_dir := aim.has("dx") or aim.has("dy")
	var has_pt := aim.has("x") or aim.has("y")
	var n := int(has_ent) + int(has_dir) + int(has_pt)
	if n != 1:
		return {"ok": false, "code": "bad_args", "msg": "aim needs exactly one of dx,dy / x,y / entity"}
	if has_ent:
		var eid := str(aim["entity"])
		var pos = entity_pos(eid)
		if pos == null:
			return {"ok": false, "code": "unknown_entity", "msg": "aim.entity not in world"}
		var d: Vector2 = (pos as Vector2) - origin
		if d.length() <= 0.0001:
			d = c.facing if c.facing.length() > 0.001 else Vector2.RIGHT
		return {"ok": true, "dir": d.normalized(), "entity": eid}
	if has_dir:
		if not aim.has("dx") or not aim.has("dy") or not _is_num(aim["dx"]) or not _is_num(aim["dy"]):
			return {"ok": false, "code": "bad_args", "msg": "aim dx,dy required"}
		if not is_finite(float(aim["dx"])) or not is_finite(float(aim["dy"])):
			return {"ok": false, "code": "bad_args", "msg": "non-finite number"}
		var d2 := Vector2(float(aim["dx"]), float(aim["dy"]))
		if d2.length() <= 0.0001:
			return {"ok": false, "code": "bad_args", "msg": "direction (0,0) is invalid"}
		return {"ok": true, "dir": d2.normalized(), "entity": ""}
	if not aim.has("x") or not aim.has("y") or not _is_num(aim["x"]) or not _is_num(aim["y"]):
		return {"ok": false, "code": "bad_args", "msg": "aim x,y required"}
	if not is_finite(float(aim["x"])) or not is_finite(float(aim["y"])):
		return {"ok": false, "code": "bad_args", "msg": "non-finite number"}
	var pt := Vector2(float(aim["x"]), float(aim["y"]))
	var d3 := pt - origin
	if d3.length() <= 0.0001:
		d3 = c.facing if c.facing.length() > 0.001 else Vector2.RIGHT
	return {"ok": true, "dir": d3.normalized(), "entity": ""}


func export_state() -> Dictionary:
	var entities: Array = []
	for id in ["c1", "e1"]:
		if creatures.has(id):
			entities.append(creatures[id].export_entity())
	for node in $Projectiles.get_children():
		if node.is_in_group("projectile"):
			entities.append(node.export_entity())
	for w in walls:
		entities.append({
			"id": w["id"],
			"type": "obstacle",
			"pos": [w["pos"].x, w["pos"].y],
			"vel": [0.0, 0.0],
			"facing": [w["facing"].x, w["facing"].y],
			"hp": 0.0,
			"hp_max": 0.0,
			"mp": 0.0,
			"mp_max": 0.0,
			"state": "idle",
			"size": [w["size"].x, w["size"].y],
		})
	return {"dt": _last_dt, "arena": ARENA.duplicate(), "entities": entities, "objects": []}


func _ack(ok: bool, verb: String, epoch: int, actor: String, code: String, msg: String) -> Dictionary:
	var d := {"ok": ok, "verb": verb, "epoch": epoch, "actor": actor}
	if not ok:
		d["code"] = code
		d["msg"] = msg
	return d


func _is_num(v) -> bool:
	return v is int or v is float


func _as_int(v) -> int:
	if v is int:
		return v
	if v is float:
		return int(v)
	return 0
