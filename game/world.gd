extends Node2D

const ARENA_W := 1280.0
const ARENA_H := 720.0
const ARENA := {"w": 1280, "h": 720, "origin": "top_left", "y_down": true, "unit": "px"}
const ORIGIN_OFFSET := 32.0
const VERBS := ["move", "stop", "charge", "rest", "cast", "interact", "scene"]
const DEFAULT_PERSONA := "fox"
const SCENE_CAVE := "cave"
const SCENE_DESKTOP := "desktop"
const DESK_PERCH := Vector2(1040.0, 500.0)
const DESK_NOTES_POS := Vector2(620.0, 500.0)
const DESK_LETTER_POS := Vector2(540.0, 530.0)
const DESK_OUTBOX_POS := Vector2(800.0, 430.0)
const BOSS_ID := "e1"
const BOSS_HP := 400.0
const BOSS_RADIUS := 36.0
const BOSS_CHARGE_SPEED := 260.0
const BOSS_CHARGE_SECS := 3.2
const BOSS_CHARGE_DAMAGE := 18.0
const BOSS_WINDUP_S := 0.45
const BOSS_STUN_S := 2.2
const BOSS_SHELL_S := 2.4
const BOSS_PEEK_S := 2.0
const BOSS_SHELL_FIRE_SCALE := 0.05
const BOSS_SHELL_MAGMA_DPS := 8.0
const BOSS_BOULDER_DAMAGE := 22.0
const BOSS_BOULDER_RADIUS := 72.0
const BOSS_CMD_HOLD_S := 60.0
const NEST_ROCK_RADIUS := 48.0
const SWAMP_RADIUS := 56.0
const SWAMP_SLOW := 0.45
const SWAMP_DASH_SCALE := 0.4
const BOSS_PHASES := ["idle", "windup", "charge", "shell", "peek", "stunned"]
const _CreatureGD := preload("res://creature.gd")
const _ProjectileGD := preload("res://projectile.gd")
const _BootFlowGD := preload("res://boot_flow.gd")
const _ValleyMapGD := preload("res://valley_map.gd")
const _VfxGD := preload("res://vfx.gd")
const _CamGD := preload("res://camera_director.gd")
const _TrainerGD := preload("res://trainer.gd")
const _TutorialMainGD := preload("res://tutorial_main.gd")
const BEATS := ["meet", "try", "exit1", "fight1", "fail", "teach", "exit2", "fight2", "pact", "home"]
const TUTORIAL_KIT := ["fireball", "flame_dash", "magma_fall", "fire_line", "flame_bite", "heat_ward"]
const TRAINER_OUTSIDE := Vector2(360, 400)
const TRAINER_NEAR_POCKET := Vector2(348, 400)
const TRAINER_PARK := Vector2(1240, 680)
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
var objects := {}
var _object_order: Array = []
var _world_events: Array = []
var _tex_boss := {}
var _any_bound := false
var _growled := false
var _match_over := false
var _boss_ai := true
var _boss_phase := "idle"
var _boss_phase_left := 0.0
var _boss_hold := 0.0
var _boss_next := ""
var _boss_enclosed := false
var _magma_pools: Array = []
var scene_id := SCENE_CAVE
var _arena_map: Node
var _desktop_map: Node
var _desk_files_root: Node2D
var _desk_files := {}
var _tex_file: Texture2D
var _cave_pos := Vector2(220.0, 400.0)
var _have_cave_pos := false
var _kit_clip := ""
var _heat_ward_left := {}
var _cam: Node = null
var _cam_test := false
var _cam_test_pushed := false
var _trainer = null
var _beat := ""
var _cli_beat := ""
var _trainer_parked := false
var _tutorial := false
var _map_watch := false
var _subtitle: Label = null
var _tutorial_node: Node = null


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	_windups = []
	_lock_arena_viewport()
	_build_arena()
	_load_skills()
	_load_personas()
	_load_art()
	_build_desktop()
	_parse_boss_ai()
	_parse_loco_demo()
	_parse_kit_clip()
	_parse_cam_test()
	_parse_beat()
	_parse_tutorial()
	_parse_map_watch()
	_spawn_creatures()
	_spawn_trainer()
	_spawn_valley_objects()
	bus = $Bus
	bus.start(self)
	_build_hud()
	_build_subtitle()
	_maybe_boot()
	if _loco_demo:
		_park_trainer()
		_start_loco_demo()
	elif _kit_clip != "":
		_start_kit_clip()
	elif _tutorial:
		_start_tutorial()
	elif _map_watch:
		_start_map_watch()
	else:
		play_beat(_cli_beat if _cli_beat != "" else "meet")


func _physics_process(delta: float) -> void:
	_last_dt = delta
	Engine.time_scale = 1.0
	if get_tree().paused:
		get_tree().paused = false
	if bus:
		bus.service_physics()
	_tick_windups(delta)
	_tick_clashes()
	_tick_boss(delta)
	_tick_object_visuals()
	_tick_heat_ward(delta)


func _lock_arena_viewport() -> void:
	var win := get_window()
	if win == null:
		return
	win.content_scale_size = Vector2i(int(ARENA_W), int(ARENA_H))
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP


func _build_arena() -> void:
	var map = _ValleyMapGD.new()
	map.name = "ValleyMap"
	map.z_index = -1
	map.z_as_relative = false
	add_child(map)
	_arena_map = map
	printerr("va-bus: valley map 1280x720 stamped parts")
	var cam := Camera2D.new()
	cam.name = "ArenaCam"
	cam.enabled = true
	cam.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	cam.position = Vector2.ZERO
	cam.zoom = Vector2.ONE
	cam.ignore_rotation = true
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = int(ARENA_W)
	cam.limit_bottom = int(ARENA_H)
	add_child(cam)
	cam.make_current()
	_cam = _CamGD.new()
	_cam.name = "PlayCam"
	add_child(_cam)
	_cam.bind(cam)
	_cam.settled.connect(_on_cam_settled)
	play_cam("pocket_tight")
	walls = [
		{"id": "wall-n", "pos": Vector2(640, 8), "size": Vector2(1280, 16), "facing": Vector2(0, 1)},
		{"id": "wall-s", "pos": Vector2(640, 712), "size": Vector2(1280, 16), "facing": Vector2(0, -1)},
		{"id": "wall-w", "pos": Vector2(8, 360), "size": Vector2(16, 720), "facing": Vector2(1, 0)},
		{"id": "wall-e", "pos": Vector2(1272, 360), "size": Vector2(16, 720), "facing": Vector2(-1, 0)},
	]
	for w in walls:
		_make_wall(w, false)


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
				"min_charge": 0.0,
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


func _want_boot() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if _kit_clip != "":
		return false
	if str(OS.get_environment("VA_SKIP_BOOT")) in ["1", "true", "yes"]:
		return false
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s == "--skip-boot" or s == "--loco-demo" or s == "--cam-test" or s == "--tutorial" or s == "--map-watch" or s.begins_with("--kit-clip") or s.begins_with("--beat"):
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
	_match_over = false
	if _boot:
		_boot.visible = false
		_boot.layer = -1
		_boot.queue_free()
		_boot = null
	if _hud:
		_hud.text = "va-bus v1  persona=%s" % pid
	printerr("va-bus: match start persona=%s" % pid)
	_try_open_match_cues()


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
		"grab": _load_clip(d, "pixel-fox-grab", hero_idle),
		"dead": [_load_tex(d.path_join("pixel-down.png"), Color(0.5, 0.35, 0.25))],
	}
	_tex_file = _load_tex(d.path_join("pixel-file.png"), Color(0.93, 0.88, 0.72))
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
	var shell := _boulder_tex()
	_tex_boss = {
		"idle": [shell],
		"walk": [shell],
		"charging": [shell],
		"casting": [shell],
		"dead": [shell],
	}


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


func _parse_kit_clip() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := str(args[i])
		if a.begins_with("--kit-clip="):
			_kit_clip = a.substr(11).strip_edges()
		elif a == "--kit-clip" and i + 1 < args.size():
			i += 1
			_kit_clip = str(args[i]).strip_edges()
		i += 1


func _parse_cam_test() -> void:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--cam-test":
			_cam_test = true


func _parse_beat() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := str(args[i])
		if a.begins_with("--beat="):
			_cli_beat = a.substr(7).strip_edges()
		elif a == "--beat" and i + 1 < args.size():
			i += 1
			_cli_beat = str(args[i]).strip_edges()
		i += 1
	if _cli_beat != "" and not BEATS.has(_cli_beat):
		_cli_beat = "meet"


func _parse_tutorial() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s == "--tutorial" or s.begins_with("--tutorial="):
			_tutorial = true
	if str(OS.get_environment("VA_TUTORIAL")).to_lower() in ["1", "true", "yes", "on"]:
		_tutorial = true


func _parse_map_watch() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s == "--map-watch" or s.begins_with("--map-watch="):
			_map_watch = true
	if str(OS.get_environment("VA_MAP_WATCH")).to_lower() in ["1", "true", "yes", "on"]:
		_map_watch = true


func _start_map_watch() -> void:
	_map_watch = true
	_boss_ai = false
	match_live = true
	_park_trainer()
	play_cam("full_arena")
	tutorial_sleep_turtle()
	for eid in ["c1", BOSS_ID]:
		var c = creatures.get(eid)
		if c and c.has_method("set_bars_visible"):
			c.set_bars_visible(false)
	if _hud:
		_hud.visible = false
	if _subtitle:
		_subtitle.visible = false
	printerr("va-bus: map-watch idle full valley")
	call_deferred("_map_watch_dump")


func _map_watch_dump() -> void:
	var path := str(OS.get_environment("VA_MAP_DUMP")).strip_edges()
	if path == "":
		return
	await get_tree().create_timer(0.85).timeout
	var vp := get_viewport()
	if vp == null:
		return
	var tex := vp.get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img == null:
		return
	var err := img.save_png(path)
	if err != OK:
		printerr("va-bus: map dump failed %s err=%s" % [path, err])
	else:
		printerr("va-bus: map dump %s" % path)


func _start_tutorial() -> void:
	_tutorial = true
	_boss_ai = false
	match_live = true
	_any_bound = true
	_growled = true
	_player_persona = DEFAULT_PERSONA
	bind_persona("c1", DEFAULT_PERSONA)
	var c1 = creatures.get("c1")
	if c1:
		c1.learned = TUTORIAL_KIT.duplicate()
		c1.hp = c1.hp_max
		c1.mp = c1.mp_max
		c1.facing = Vector2.RIGHT
		c1.apply_stop()
		if c1.has_method("set_display_name"):
			c1.set_display_name("Kitsu")
	tutorial_sleep_turtle()
	_park_trainer()
	play_cam("full_arena")
	if _hud:
		_hud.visible = false
	_tutorial_node = _TutorialMainGD.new()
	_tutorial_node.name = "TutorialMain"
	add_child(_tutorial_node)
	if _tutorial_node.has_method("boot"):
		_tutorial_node.boot(self)
	printerr("va-bus: tutorial_main start")
	call_deferred("_kick_tutorial")


func _kick_tutorial() -> void:
	if _tutorial_node == null or not _tutorial_node.has_method("tutorial_main"):
		return
	var until: int = Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	await _tutorial_node.tutorial_main()
	printerr("va-bus: tutorial_main done")
	if DisplayServer.get_name() == "headless":
		get_tree().quit(0)


func play_beat(name: String) -> void:
	var n := name.strip_edges()
	if not BEATS.has(n):
		n = "meet"
	var prev := _beat
	_beat = n
	if prev != n:
		emit_world_event("beat", n, {})
	if scene_id != SCENE_CAVE:
		_apply_scene(SCENE_CAVE)
	_apply_beat_world(n)
	_steer_trainer(n)


func _apply_beat_world(n: String) -> void:
	match n:
		"meet", "try":
			play_cam("pocket_tight")
		"exit1", "exit2":
			if objects.has("pocket-wall-e"):
				var st := str(objects["pocket-wall-e"].get("state", "intact"))
				if st == "intact":
					_set_earth_wall_state(objects["pocket-wall-e"], "melted")
		"fight1":
			play_cam("full_arena")
			_boss_ai = true
			if _boss_phase == "idle":
				_boss_arm()
		"fight2":
			play_cam("full_arena")
			_boss_ai = false
			_drop_turtle()
		"pact":
			play_cam("full_arena")
		"fail":
			_boss_ai = false
			_idle_boss()
			_clear_combat_walls()
			_place_c1_pocket()
			_restore_earth_walls()
		"teach":
			play_cam("pocket_tight")
		"home":
			_boss_ai = false
			_idle_boss()
			play_cam("full_arena")
		_:
			pass


func _steer_trainer(n: String) -> void:
	if _trainer == null or _trainer_parked:
		return
	if scene_id == SCENE_DESKTOP:
		_trainer.visible = false
		_trainer.apply_stop()
		return
	_trainer.visible = true
	if _trainer.has_method("set_bars_visible"):
		_trainer.set_bars_visible(false)
	var pocket: Vector2 = _ValleyMapGD.MARKERS["pocket"]
	var yard: Vector2 = _ValleyMapGD.MARKERS["yard"]
	var nest: Vector2 = _ValleyMapGD.MARKERS["nest"]
	match n:
		"meet", "try":
			_place_trainer(TRAINER_OUTSIDE, Vector2.LEFT, false)
		"exit1", "exit2":
			_place_trainer(yard, Vector2.RIGHT, true)
		"fight1":
			_place_trainer(yard, Vector2.LEFT, true)
		"fail":
			if _trainer.position.distance_to(TRAINER_NEAR_POCKET) < 24.0:
				_trainer.position = yard
			_place_trainer(TRAINER_NEAR_POCKET, Vector2.LEFT, true)
		"teach":
			if _east_wall_open():
				_place_trainer(pocket, Vector2.LEFT, true)
			else:
				_place_trainer(pocket, Vector2.LEFT, false)
		"fight2":
			_place_trainer(yard, Vector2.RIGHT, true)
		"pact":
			_place_trainer(Vector2(nest.x - 80.0, yard.y), Vector2.RIGHT, true)
		"home":
			_place_trainer(yard, Vector2.LEFT, true)
		_:
			_place_trainer(TRAINER_OUTSIDE, Vector2.LEFT, false)


func _place_trainer(pos: Vector2, face: Vector2, walk: bool) -> void:
	if _trainer == null:
		return
	_trainer.facing = face if face.length() > 0.0001 else Vector2.LEFT
	if walk and _trainer.position.distance_to(pos) > 14.0:
		_trainer.apply_move_point(pos, float(_trainer.native_speed))
	else:
		_trainer.position = pos
		_trainer.apply_stop()


func _park_trainer() -> void:
	_trainer_parked = true
	if _trainer == null:
		return
	_trainer.visible = false
	_trainer.apply_stop()
	_trainer.position = TRAINER_PARK


func _spawn_trainer() -> void:
	var t = _TrainerGD.new()
	var tex: Dictionary = t.make_textures() if t.has_method("make_textures") else {}
	t.setup("trainer", -1, TRAINER_OUTSIDE, Vector2.LEFT, tex, true, Vector2(ARENA_W, ARENA_H), _chroma)
	add_child(t)
	if t.has_method("become_puppet"):
		t.become_puppet()
	_trainer = t


func play_cam(name: String) -> void:
	if _cam and _cam.has_method("play"):
		_cam.play(name)


func _on_cam_settled(name: String) -> void:
	if not _cam_test or _cam_test_pushed:
		return
	if name != "full_arena":
		return
	_cam_test_pushed = true
	get_tree().create_timer(0.4).timeout.connect(_restore_earth_walls)


func _start_kit_clip() -> void:
	_boss_ai = false
	match_live = true
	_any_bound = true
	if _hud:
		_hud.visible = false
	var turtle := _kit_clip in ["turtle_wall", "turtle_charge"]
	var trainer_clip := _kit_clip == "trainer_enter"
	if trainer_clip:
		_beat = "meet"
		_trainer_parked = false
		if _trainer:
			_trainer.visible = true
			_trainer.position = TRAINER_OUTSIDE
			_trainer.facing = Vector2.LEFT
			_trainer.apply_stop()
			if _trainer.has_method("set_bars_visible"):
				_trainer.set_bars_visible(false)
	else:
		_park_trainer()
	var e1 = creatures.get(BOSS_ID)
	if e1:
		if turtle:
			e1.visible = true
			e1.apply_stop()
			if e1.has_method("set_bars_visible"):
				e1.set_bars_visible(false)
		else:
			e1.visible = false
			e1.apply_stop()
	var c1 = creatures.get("c1")
	if c1:
		for sid in skills.keys():
			if not c1.knows(str(sid)):
				c1.learned.append(str(sid))
		c1.mp = c1.mp_max
		c1.hp = c1.hp_max
		c1.facing = Vector2.RIGHT
		if c1.has_method("set_bars_visible"):
			c1.set_bars_visible(false)
	_rise_earth_walls()
	if turtle:
		play_cam("full_arena")
	else:
		play_cam("pocket_tight")
	var hold := 3.6
	var skill := _kit_clip
	var delay := 0.65
	match skill:
		"walls", "earth_cage", "earth_wall", "土墙围困":
			delay = 0.05
			hold = 3.4
			skill = ""
		"trainer_enter":
			delay = 0.55
			hold = 4.2
			skill = ""
			get_tree().create_timer(delay).timeout.connect(_clip_trainer_enter)
		"turtle_wall":
			delay = 0.35
			hold = 3.4
			skill = ""
			get_tree().create_timer(delay).timeout.connect(_clip_turtle_wall)
		"turtle_charge":
			delay = 0.35
			hold = 3.2
			skill = ""
			get_tree().create_timer(delay).timeout.connect(_clip_turtle_charge)
		"pull_out":
			delay = 0.55
			hold = 3.4
			skill = ""
			get_tree().create_timer(delay).timeout.connect(_clip_pull_out)
		"push_in":
			delay = 0.55
			hold = 3.4
			skill = ""
			play_cam("full_arena")
			if objects.has("pocket-wall-e"):
				_set_earth_wall_state(objects["pocket-wall-e"], "melted")
			get_tree().create_timer(delay).timeout.connect(_clip_push_in)
		"fireball":
			hold = 3.8
		"flame_dash":
			hold = 3.2
		"magma_fall":
			hold = 4.2
		"fire_line":
			hold = 3.6
		"flame_bite":
			hold = 2.8
		"heat_ward":
			hold = 3.6
		"earth_dash", "土冲锋":
			hold = 2.6
		_:
			if skill == "":
				hold = 2.4
			else:
				hold = 3.2
	if skill == "earth_dash" or skill == "土冲锋":
		get_tree().create_timer(delay).timeout.connect(func() -> void:
			var c = creatures.get("c1")
			if c:
				c.start_dash(Vector2.RIGHT, 360.0, 0.32, {
					"skill": "earth_dash",
					"damage": 12.0,
					"up_speed": 0.0,
					"radius": 24.0,
					"knockback": 30.0,
					"range": 80.0,
					"desc": {},
				})
				if c.has_method("puff_dust"):
					c.puff_dust()
		)
	elif skill != "":
		var sid := skill
		get_tree().create_timer(delay).timeout.connect(func() -> void:
			_clip_cast(sid)
		)
	get_tree().create_timer(delay + hold).timeout.connect(func() -> void:
		get_tree().quit(0)
	)


func _clip_trainer_enter() -> void:
	if objects.has("pocket-wall-e"):
		_set_earth_wall_state(objects["pocket-wall-e"], "melted")
	if _trainer:
		_trainer.visible = true
		if _trainer.has_method("set_bars_visible"):
			_trainer.set_bars_visible(false)
		_trainer.apply_move_point(_ValleyMapGD.MARKERS["pocket"], float(_trainer.native_speed))


func _clip_pull_out() -> void:
	_clip_cast("magma_fall")
	var c = creatures.get("c1")
	if c:
		c.apply_move_point(Vector2(520.0, 400.0), float(c.native_speed))


func _clip_push_in() -> void:
	var c = creatures.get("c1")
	if c:
		c.position = _ValleyMapGD.MARKERS["pocket"]
		c.apply_stop()
	_restore_earth_walls()


func _clip_turtle_wall() -> void:
	play_cam("full_arena")
	_boss_enclose()


func _clip_turtle_charge() -> void:
	play_cam("full_arena")
	var nest: Vector2 = _ValleyMapGD.MARKERS["nest"]
	var rock: Vector2 = _ValleyMapGD.MARKERS["nest_rock"]
	var e1 = creatures.get(BOSS_ID)
	if e1:
		e1.position = nest
		e1.visible = true
	_boss_start_charge(rock - nest)


func _clip_cast(skill: String) -> void:
	if not creatures.has("c1"):
		return
	var aim := {"dx": 1.0, "dy": 0.0}
	if skill == "magma_fall":
		aim = {"x": 299.0, "y": 400.0}
	apply_action({
		"verb": "cast",
		"epoch": 1,
		"actor": "c1",
		"skill": skill,
		"aim": aim,
	}, "c1")


func _start_loco_demo() -> void:
	play_cam("full_arena")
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
	var pocket: Vector2 = _ValleyMapGD.MARKERS["pocket"]
	var nest: Vector2 = _ValleyMapGD.MARKERS["nest"]
	_cave_pos = pocket
	var c1 := _CreatureGD.new()
	c1.setup("c1", 0, pocket, Vector2.RIGHT, _tex_hero, true, Vector2(ARENA_W, ARENA_H), _chroma)
	add_child(c1)
	creatures["c1"] = c1
	if personas.has(DEFAULT_PERSONA):
		c1.apply_persona(personas[DEFAULT_PERSONA], true)
	var e1 := _CreatureGD.new()
	e1.setup(BOSS_ID, 1, nest, Vector2.LEFT, _tex_boss, false, Vector2(ARENA_W, ARENA_H), _chroma, BOSS_RADIUS)
	add_child(e1)
	creatures[BOSS_ID] = e1
	_setup_boulder(e1)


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


func _build_subtitle() -> void:
	var layer := CanvasLayer.new()
	layer.name = "SubtitleLayer"
	layer.layer = 28
	add_child(layer)
	_subtitle = Label.new()
	_subtitle.name = "Subtitle"
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle.position = Vector2(120, 608)
	_subtitle.size = Vector2(1040, 88)
	_subtitle.add_theme_font_size_override("font_size", 26)
	_subtitle.add_theme_color_override("font_color", Color(0.96, 0.90, 0.78))
	_subtitle.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.06))
	_subtitle.add_theme_constant_override("outline_size", 8)
	_subtitle.visible = false
	layer.add_child(_subtitle)


func show_subtitle(text: String) -> void:
	if _subtitle == null:
		return
	var t := text.strip_edges()
	_subtitle.text = t
	_subtitle.visible = t != ""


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
		return _ack(false, verb, epoch, actor_id, "unknown_verb", "verb not in the catalog")
	if not creatures.has(actor_id):
		return _ack(false, verb, epoch, actor_id, "unknown_entity", "actor not in world")
	var c = creatures[actor_id]
	if verb == "scene":
		return _verb_scene(c, payload, epoch)
	if c.cstate == "dead" and verb != "":
		return _ack(false, verb, epoch, actor_id, "dead", "actor is dead")
	if c.cstate == "stunned":
		return _ack(false, verb, epoch, actor_id, "busy", "actor is stunned")
	if actor_id == BOSS_ID:
		_boss_hold = BOSS_CMD_HOLD_S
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
		"interact":
			return _verb_interact(c, payload, epoch)
	return _ack(false, verb, epoch, actor_id, "unknown_verb", "verb not in the catalog")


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
	_normalize_cast_aim(p)
	var proj_over := _cast_override(p)
	if _beat == "try":
		var gate := _try_cast_gate(skill, {"proj": proj_over})
		if not bool(gate.get("ok", true)):
			return _ack(false, "cast", epoch, c.eid, str(gate.get("code", "busy")), str(gate.get("msg", "try beat")))
	var desc := _merge_proj(skills[skill], proj_over)
	if _beat == "try" and (skill == "fireball" or skill == "flame_dash"):
		_clamp_try_min(skills[skill], desc)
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
		"target": aim_res.get("point", origin),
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
	var target: Vector2 = job.get("target", c.position)
	match kind:
		"melee":
			_spawn_melee(skill, c, origin, dir, desc)
			if skill == "flame_bite":
				on_hit_burst(c.position + dir.normalized() * minf(float(desc.get("range", 48)), ORIGIN_OFFSET + 16.0), true)
		"dash":
			_start_dash(c, dir, skill, desc)
		"ground_aoe":
			_spawn_magma(c, target, dir, desc)
		"ground_line":
			_spawn_fire_line(c, dir, desc)
		"ward":
			_apply_heat_ward(c, desc)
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
	var duration := float(desc.get("duration", desc.get("lifetime", 0.2)))
	var speed := float(desc.get("speed", c.native_speed * 1.5))
	if skill == "flame_dash" and _in_swamp(c):
		duration *= SWAMP_DASH_SCALE
	c.start_dash(dir, speed, duration, {
		"skill": skill,
		"damage": float(desc.get("damage", 20)),
		"up_speed": float(desc.get("up_speed", 0)),
		"radius": float(desc.get("radius", 28)),
		"knockback": float(desc.get("knockback", 0)),
		"range": float(desc.get("range", 60)),
		"desc": desc,
	})
	if skill == "flame_dash" and c.has_method("set_fire_trail"):
		c.set_fire_trail(true)
	elif c.has_method("puff_dust"):
		c.puff_dust()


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
	if not c.is_dashing():
		return
	if str(c.dash_skill()) == "boss_charge":
		if _boss_charge_crash(c):
			return
	_dash_touch_walls(c)
	if c.dash_already_hit():
		return
	var other = _first_enemy_near(c, c.dash_radius())
	if other == null:
		return
	_resolve_dash_hit(c, other)


func on_dash_ended(c) -> void:
	if not c.is_dashing():
		return
	var skill: String = str(c.dash_skill())
	if c.has_method("set_fire_trail"):
		c.set_fire_trail(false)
	if skill == "eagle_strike":
		c.finish_dash(true)
	elif skill == "dash_cut":
		_melee_from_dash(c)
		c.finish_dash(false)
	elif skill == "boss_charge":
		c.finish_dash(false)
		if _boss_phase == "charge":
			_boss_enter_shell()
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
	elif skill == "boss_charge":
		other.take_hit(c.dash_damage(), kb)
		c.finish_dash(false)
		if _boss_phase == "charge":
			_boss_enter_shell()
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


func _normalize_cast_aim(p: Dictionary) -> void:
	if p.has("aim") and typeof(p["aim"]) == TYPE_DICTIONARY:
		return
	if p.has("tx") and p.has("ty") and _is_num(p["tx"]) and _is_num(p["ty"]):
		p["aim"] = {"x": p["tx"], "y": p["ty"]}
		return
	if p.has("dx") and p.has("dy") and _is_num(p["dx"]) and _is_num(p["dy"]):
		p["aim"] = {"dx": p["dx"], "dy": p["dy"]}


func _cast_override(p: Dictionary) -> Dictionary:
	var proj := {}
	if p.has("proj") and typeof(p["proj"]) == TYPE_DICTIONARY:
		proj = (p["proj"] as Dictionary).duplicate()
	for k in ["speed", "damage", "lifetime", "radius", "windup", "duration"]:
		if p.has(k) and _is_num(p[k]) and not proj.has(k):
			proj[k] = p[k]
	return proj


func _try_cast_gate(skill: String, p: Dictionary) -> Dictionary:
	if skill == "magma_fall" or skill == "fire_line":
		return {"ok": false, "code": "busy", "msg": "try beat rejects magma/line"}
	if skill == "fireball" or skill == "flame_dash":
		if _cast_oversize(skills[skill], p.get("proj", {})):
			return {"ok": false, "code": "bad_args", "msg": "try beat rejects full-power override"}
	return {"ok": true}


func _cast_oversize(catalog, override) -> bool:
	if typeof(override) != TYPE_DICTIONARY or typeof(catalog) != TYPE_DICTIONARY:
		return false
	for k in ["damage", "radius", "speed", "lifetime", "windup"]:
		if not override.has(k) or not _is_num(override[k]):
			continue
		var cap := float(catalog.get(k, PROJ_DEFAULTS.get(k, 0.0)))
		if float(override[k]) > cap + 0.001:
			return true
	return false


func _clamp_try_min(catalog, desc: Dictionary) -> void:
	if typeof(catalog) != TYPE_DICTIONARY:
		return
	for k in ["damage", "radius", "speed", "lifetime"]:
		if catalog.has(k):
			desc[k] = minf(float(desc.get(k, catalog[k])), float(catalog[k]))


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
		return {"ok": true, "dir": d.normalized(), "entity": eid, "point": pos as Vector2}
	if has_dir:
		if not aim.has("dx") or not aim.has("dy") or not _is_num(aim["dx"]) or not _is_num(aim["dy"]):
			return {"ok": false, "code": "bad_args", "msg": "aim dx,dy required"}
		if not is_finite(float(aim["dx"])) or not is_finite(float(aim["dy"])):
			return {"ok": false, "code": "bad_args", "msg": "non-finite number"}
		var d2 := Vector2(float(aim["dx"]), float(aim["dy"]))
		if d2.length() <= 0.0001:
			return {"ok": false, "code": "bad_args", "msg": "direction (0,0) is invalid"}
		var n2 := d2.normalized()
		return {"ok": true, "dir": n2, "entity": "", "point": origin + n2 * 48.0}
	if not aim.has("x") or not aim.has("y") or not _is_num(aim["x"]) or not _is_num(aim["y"]):
		return {"ok": false, "code": "bad_args", "msg": "aim x,y required"}
	if not is_finite(float(aim["x"])) or not is_finite(float(aim["y"])):
		return {"ok": false, "code": "bad_args", "msg": "non-finite number"}
	var pt := Vector2(float(aim["x"]), float(aim["y"]))
	var d3 := pt - origin
	if d3.length() <= 0.0001:
		d3 = c.facing if c.facing.length() > 0.001 else Vector2.RIGHT
	return {"ok": true, "dir": d3.normalized(), "entity": "", "point": pt}


func export_state() -> Dictionary:
	var entities: Array = []
	var c1_row := {}
	var e1_row := {}
	for id in ["c1", "e1"]:
		if creatures.has(id):
			var row: Dictionary = _actor_payload(id)
			entities.append(row)
			if id == "c1":
				c1_row = row
			else:
				e1_row = row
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
	var payload := {
		"dt": _last_dt,
		"arena": ARENA.duplicate(),
		"scene": scene_id,
		"entities": entities,
		"objects": _export_objects(),
	}
	payload["beat"] = _beat if BEATS.has(_beat) else "meet"
	if not c1_row.is_empty():
		payload["c1"] = c1_row
	if not e1_row.is_empty():
		payload["e1"] = e1_row
	if _trainer:
		var trow: Dictionary = _trainer.export_entity()
		trow["visible"] = _trainer.visible
		payload["trainer"] = trow
		entities.append(trow)
	if _arena_map and _arena_map.has_method("export_markers"):
		payload["markers"] = _arena_map.export_markers()
	if _cam:
		payload["cam"] = str(_cam.get("recipe"))
		if _cam.has_method("export_pos"):
			payload["cam_pos"] = _cam.export_pos()
		if _cam.has_method("export_zoom"):
			payload["cam_zoom"] = _cam.export_zoom()
	else:
		payload["cam"] = "full_arena"
	return payload


func _actor_payload(id: String) -> Dictionary:
	if not creatures.has(id):
		return {}
	var row: Dictionary = creatures[id].export_entity()
	if id == BOSS_ID:
		row["phase"] = _boss_phase
	return row


func _verb_interact(c, p: Dictionary, epoch: int) -> Dictionary:
	if c.cstate == "resting":
		return _ack(false, "interact", epoch, c.eid, "busy", "actor is resting")
	if not p.has("target") or str(p.get("target", "")).strip_edges() == "":
		return _ack(false, "interact", epoch, c.eid, "bad_args", "target required")
	var target := str(p["target"])
	if not objects.has(target):
		return _ack(false, "interact", epoch, c.eid, "unknown_entity", "interact.target not in world")
	var intent := str(p.get("intent", "")).strip_edges().to_lower()
	_apply_interact(c, objects[target], intent)
	return _ack(true, "interact", epoch, c.eid, "", "")


func _verb_scene(c, p: Dictionary, epoch: int) -> Dictionary:
	var dest := str(p.get("scene", "")).strip_edges().to_lower()
	var pose := str(p.get("pose", "")).strip_edges().to_lower()
	if dest == "":
		dest = scene_id
	if dest != SCENE_CAVE and dest != SCENE_DESKTOP:
		return _ack(false, "scene", epoch, c.eid, "bad_args", "scene must be cave or desktop")
	if dest == SCENE_DESKTOP and _beat != "home":
		return _ack(false, "scene", epoch, c.eid, "busy", "desktop only on home beat")
	if dest != scene_id:
		_apply_scene(dest)
	if dest == SCENE_DESKTOP:
		play_cam("full_arena")
	elif dest == SCENE_CAVE:
		if _east_wall_open():
			play_cam("full_arena")
		else:
			play_cam("pocket_tight")
	if pose == "grab":
		if c.has_method("play_grab"):
			c.play_grab()
		_nudge_desk_file(str(p.get("src", "")), str(p.get("dest", "")))
	return _ack(true, "scene", epoch, c.eid, "", "")


func _apply_scene(dest: String) -> void:
	scene_id = dest
	var desk := dest == SCENE_DESKTOP
	if _arena_map:
		_arena_map.visible = not desk
	if _desktop_map:
		_desktop_map.visible = desk
	if _desk_files_root:
		_desk_files_root.visible = desk
	var c1 = creatures.get("c1")
	var e1 = creatures.get(BOSS_ID)
	if desk:
		if c1:
			if not _have_cave_pos:
				_cave_pos = c1.position
				_have_cave_pos = true
			c1.apply_stop()
			c1.position = DESK_PERCH
			if c1.has_method("set_bars_visible"):
				c1.set_bars_visible(false)
			if c1.can_jump:
				c1.apply_hop(0.0)
		if e1:
			e1.visible = false
			e1.apply_stop()
		if _trainer:
			_trainer.visible = false
			_trainer.apply_stop()
		if _hud:
			_hud.text = "va-bus v1  desk pet"
	else:
		if c1:
			c1.apply_stop()
			c1.position = _cave_pos
			if c1.has_method("set_bars_visible"):
				c1.set_bars_visible(true)
			if c1.can_jump:
				c1.apply_hop(0.0)
		if e1:
			e1.visible = true
		if _trainer and not _trainer_parked:
			_trainer.visible = true
			if _trainer.has_method("set_bars_visible"):
				_trainer.set_bars_visible(false)
		if _hud:
			_hud.text = "va-bus v1  persona=%s" % _player_persona
	_tick_object_visuals()


func _bite_file(actor, obj: Dictionary, intent: String) -> void:
	if actor != null and actor.has_method("play_grab"):
		actor.play_grab()
	obj["state"] = "held"
	var src := str(obj.get("id", "notes.txt"))
	var dest := "outbox/" + src.get_file()
	if intent == "move" or intent == "grab" or intent == "bite":
		_nudge_desk_file(src, dest)
	var pos: Vector2 = obj.get("pos", DESK_NOTES_POS)
	emit_world_event("object_changed", "held", {"object": src, "pos": [pos.x, pos.y]})


func _nudge_desk_file(src: String, dest: String) -> void:
	if _desk_files_root == null or not _desk_files_root.visible:
		return
	var key := src.get_file() if src != "" else "notes.txt"
	if key == "":
		key = "notes.txt"
	if not _desk_files.has(key):
		for k in _desk_files.keys():
			if str(k) == key or src.ends_with(str(k)):
				key = str(k)
				break
	if not _desk_files.has(key):
		return
	var n: Node2D = _desk_files[key]
	var target := DESK_OUTBOX_POS
	if dest != "" and dest.find("outbox") < 0 and dest.find("inbox") >= 0:
		target = DESK_LETTER_POS
	n.position = target
	n.z_index = int(target.y)
	if objects.has(key):
		objects[key]["pos"] = target
		objects[key]["state"] = "held"
	for child in n.get_children():
		if child is Label and dest != "":
			(child as Label).text = dest.get_file()


func _load_desktop_map() -> Texture2D:
	var path := _design_dir().path_join("desktop/desk.jpg")
	if not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	if img.load(path) != OK:
		printerr("va-bus: failed to load desktop map %s" % path)
		return null
	printerr("va-bus: desktop map %s %dx%d" % [path, img.get_width(), img.get_height()])
	return ImageTexture.create_from_image(img)


func _build_desktop() -> void:
	var tex := _load_desktop_map()
	if tex != null:
		var spr := Sprite2D.new()
		spr.name = "DesktopMap"
		spr.texture = tex
		spr.centered = false
		spr.position = Vector2.ZERO
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var sz := tex.get_size()
		if sz.x > 0.0 and sz.y > 0.0:
			if abs(sz.x - ARENA_W) < 2.0 and abs(sz.y - ARENA_H) < 2.0:
				spr.scale = Vector2.ONE
			else:
				spr.scale = Vector2(ARENA_W / sz.x, ARENA_H / sz.y)
		spr.z_index = -9
		spr.visible = false
		add_child(spr)
		_desktop_map = spr
	else:
		var bg := ColorRect.new()
		bg.name = "DesktopMap"
		bg.color = Color(0.42, 0.30, 0.18, 1)
		bg.size = Vector2(ARENA_W, ARENA_H)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.z_index = -9
		bg.visible = false
		add_child(bg)
		_desktop_map = bg
	_desk_files_root = Node2D.new()
	_desk_files_root.name = "DeskFiles"
	_desk_files_root.visible = false
	_desk_files_root.z_index = 4
	add_child(_desk_files_root)
	_spawn_desk_file("notes.txt", DESK_NOTES_POS)
	_spawn_desk_file("letter.txt", DESK_LETTER_POS)


func _spawn_desk_file(fname: String, pos: Vector2) -> void:
	var n := Node2D.new()
	n.name = fname
	n.position = pos
	n.z_index = int(pos.y)
	var spr := Sprite2D.new()
	spr.texture = _tex_file
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = true
	if _chroma:
		spr.material = _chroma
	if spr.texture:
		var h := float(spr.texture.get_height())
		if h > 0.0:
			var s := 48.0 / h
			spr.scale = Vector2(s, s)
	n.add_child(spr)
	var lab := Label.new()
	lab.text = fname
	lab.position = Vector2(-36.0, 22.0)
	lab.add_theme_font_size_override("font_size", 12)
	lab.add_theme_color_override("font_color", Color(0.95, 0.93, 0.88))
	lab.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.02))
	lab.add_theme_constant_override("outline_size", 4)
	n.add_child(lab)
	_desk_files_root.add_child(n)
	_desk_files[fname] = n
	_register_object({
		"id": fname,
		"kind": "file",
		"role": "file",
		"pos": pos,
		"radius": 28.0,
		"state": "idle",
		"visible": false,
		"node": n,
	})


func _apply_interact(actor, obj: Dictionary, intent: String) -> void:
	var kind := str(obj.get("kind", ""))
	var oid := str(obj.get("id", ""))
	if kind == "file" or (intent in ["bite", "grab"] and kind == "file"):
		_bite_file(actor, obj, intent)
		return
	if kind == "earth_wall":
		if intent == "melt":
			_set_earth_wall_state(obj, "melted")
		elif intent in ["smash", "gap", ""]:
			_set_earth_wall_state(obj, "gap")
		else:
			var wpos: Vector2 = obj["pos"]
			emit_world_event("object_changed", "look", {"object": oid, "pos": [wpos.x, wpos.y]})
		return
	if kind == "nest_rock":
		var rpos: Vector2 = obj["pos"]
		obj["state"] = "triggered" if intent in ["smash", "hit"] else "look"
		if intent in ["smash", "hit"] and _arena_map and _arena_map.has_method("smash_rock"):
			_arena_map.smash_rock()
		emit_world_event("object_changed", str(obj["state"]), {"object": oid, "pos": [rpos.x, rpos.y]})
		on_hit_burst(rpos, false)
		return
	if kind == "nest":
		var npos: Vector2 = obj["pos"]
		obj["state"] = "look"
		emit_world_event("object_changed", "look", {"object": oid, "pos": [npos.x, npos.y]})
		return
	if kind == "lowland":
		if intent in ["drink", "wet"]:
			_wet_object(obj)
			if _arena_map:
				_ValleyMapGD.apply_stamp_tex(obj.get("node"), "lowland-swamp-wet")
		else:
			var lpos: Vector2 = obj["pos"]
			emit_world_event("object_changed", "look", {"object": oid, "pos": [lpos.x, lpos.y]})
		return
	if kind == "rim":
		var rim_pos: Vector2 = obj["pos"]
		if intent in ["smash", "hit"]:
			obj["state"] = "smashed"
			_ValleyMapGD.apply_stamp_tex(obj.get("node"), "rim-charge-cracked")
			emit_world_event("object_changed", "smashed", {"object": oid, "pos": [rim_pos.x, rim_pos.y]})
		else:
			emit_world_event("object_changed", "look", {"object": oid, "pos": [rim_pos.x, rim_pos.y]})
		return
	if kind == "boulder":
		var bpos: Vector2 = obj["pos"]
		if intent in ["smash", "hit", ""]:
			obj["state"] = "smashed"
			if _arena_map and _arena_map.has_method("smash_pad"):
				_arena_map.smash_pad()
			emit_world_event("object_changed", "smashed", {"object": oid, "pos": [bpos.x, bpos.y]})
			on_hit_burst(bpos, false)
		else:
			emit_world_event("object_changed", "look", {"object": oid, "pos": [bpos.x, bpos.y]})
		return
	if kind == "swamp":
		if intent in ["drink", "wet"]:
			_wet_object(obj)
			if _arena_map and _arena_map.has_method("soften_basin"):
				_arena_map.soften_basin()
		else:
			var spos: Vector2 = obj["pos"]
			emit_world_event("object_changed", "look", {"object": oid, "pos": [spos.x, spos.y]})
		return
	if kind == "hidden" or intent == "look":
		if oid == "hidden-1" or kind == "hidden":
			_reveal_object(obj)
			return
	if kind == "water" or intent in ["drink", "wet"]:
		if kind == "water":
			_wet_object(obj)
			return
	if oid.begins_with("cover-") or intent == "smash":
		if str(obj.get("role", "")) == "cover" or oid.begins_with("cover-"):
			_smash_cover(obj, true)
			return
	if kind == "trigger":
		if str(obj.get("role", "")) == "cover":
			_smash_cover(obj, true)


func _export_objects() -> Array:
	var out: Array = []
	for oid in _object_order:
		if not objects.has(oid):
			continue
		var o: Dictionary = objects[oid]
		var pos: Vector2 = o["pos"]
		var row := {
			"id": oid,
			"kind": str(o.get("kind", "trigger")),
			"pos": [pos.x, pos.y],
			"radius": float(o.get("radius", 16.0)),
			"state": str(o.get("state", "idle")),
			"visible": bool(o.get("visible", true)),
		}
		if o.has("size"):
			var sz: Vector2 = o["size"]
			row["size"] = [sz.x, sz.y]
		out.append(row)
	return out


func pop_world_events() -> Array:
	var out: Array = _world_events.duplicate()
	_world_events.clear()
	return out


func emit_world_event(kind: String, event: String, extra: Dictionary = {}) -> void:
	var payload := extra.duplicate()
	payload["kind"] = kind
	payload["event"] = event
	_world_events.append(payload)


func on_creature_down(c) -> void:
	if _match_over or c == null:
		return
	var eid := str(c.eid)
	if eid != "c1" and eid != BOSS_ID:
		return
	_match_over = true
	var winner := BOSS_ID if eid == "c1" else "c1"
	emit_world_event("creature_sense", "match_over", {"actor": eid, "source": winner})
	var row: Dictionary = personas.get(_player_persona, {})
	var nm := str(row.get("display_name", row.get("name", "Kitsu")))
	if nm == "":
		nm = "Kitsu"
	set_hud("%s remembers · 羁绊 +1" % nm)
	printerr("va-bus: match_over actor=%s winner=%s" % [eid, winner])


func on_controller_bound(_actor: String) -> void:
	_any_bound = true
	if _tutorial:
		var c1 = creatures.get("c1")
		if c1:
			c1.learned = TUTORIAL_KIT.duplicate()
		return
	if _map_watch:
		return
	_try_open_match_cues()


func _try_open_match_cues() -> void:
	if _tutorial or _map_watch:
		return
	if _growled or not match_live or not _any_bound:
		return
	_growled = true
	emit_world_event("creature_sense", "growl", {"actor": "c1", "source": BOSS_ID})
	if _boss_ai:
		_boss_arm()


func _parse_boss_ai() -> void:
	var env := str(OS.get_environment("VA_BOSS_AI")).to_lower()
	var forced := ""
	if env in ["1", "true", "yes", "on"]:
		forced = "on"
	elif env in ["0", "false", "no", "off"]:
		forced = "off"
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s == "--boss-ai":
			forced = "on"
		elif s == "--no-boss-ai":
			forced = "off"
	if forced == "on":
		_boss_ai = true
	elif forced == "off":
		_boss_ai = false
	elif DisplayServer.get_name() == "headless":
		_boss_ai = false
	else:
		_boss_ai = true


func _setup_boulder(c) -> void:
	c.hp_max = BOSS_HP
	c.hp = BOSS_HP
	c.mp_max = 50.0
	c.mp = 50.0
	c.native_speed = 160.0
	c.move_speed = 160.0
	c.can_fly = false
	c.can_jump = false
	c.learned = ["fireball", "spark", "iron_claw"]
	c.persona = ""
	c.set_display_name("岩龟")


func _boulder_tex() -> Texture2D:
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size * 0.5, size * 0.52)
	for y in size:
		for x in size:
			var p := Vector2(x + 0.5, y + 0.5)
			var shell := Vector2((p.x - c.x) / 22.0, (p.y - c.y) / 16.0)
			var col := Color(0, 0, 0, 0)
			if shell.length() <= 1.0:
				var t := clampf(1.0 - shell.length(), 0.0, 1.0)
				col = Color(0.42 + t * 0.12, 0.30 + t * 0.06, 0.22, 1.0)
				if abs(p.x - c.x) < 1.5 or abs(p.y - c.y) < 1.5:
					col = Color(0.32, 0.24, 0.18, 1.0)
			var head := Vector2((p.x - (c.x - 18.0)) / 7.0, (p.y - (c.y - 2.0)) / 6.0)
			if head.length() <= 1.0:
				col = Color(0.55, 0.40, 0.28, 1.0)
			var leg1 := Vector2((p.x - (c.x - 10.0)) / 5.0, (p.y - (c.y + 14.0)) / 4.0)
			var leg2 := Vector2((p.x - (c.x + 10.0)) / 5.0, (p.y - (c.y + 14.0)) / 4.0)
			if leg1.length() <= 1.0 or leg2.length() <= 1.0:
				col = Color(0.36, 0.26, 0.18, 1.0)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _spawn_valley_objects() -> void:
	var specs: Array = []
	if _arena_map and _arena_map.has_method("object_specs"):
		specs = _arena_map.object_specs()
	if specs.is_empty():
		for spec in _ValleyMapGD.POCKET_WALLS:
			_register_earth_wall(spec)
		_register_object({
			"id": "nest_rock",
			"kind": "nest_rock",
			"role": "nest_rock",
			"pos": _ValleyMapGD.MARKERS["nest_rock"],
			"radius": NEST_ROCK_RADIUS,
			"state": "idle",
			"visible": true,
		})
		_register_object({
			"id": "boulder_zone",
			"kind": "boulder",
			"role": "boulder",
			"pos": _ValleyMapGD.MARKERS["boulder_zone"],
			"radius": BOSS_BOULDER_RADIUS,
			"state": "idle",
			"visible": true,
		})
	else:
		for spec in specs:
			_register_stamp_object(spec)
	_rise_earth_walls()


func _register_stamp_object(spec: Dictionary) -> Dictionary:
	var oid := str(spec.get("id", ""))
	if oid == "":
		return {}
	var node: Node2D = null
	if _arena_map and _arena_map.has_method("stamp_node"):
		node = _arena_map.stamp_node(oid)
	var o := {
		"id": oid,
		"kind": str(spec.get("kind", "trigger")),
		"role": str(spec.get("role", spec.get("kind", "trigger"))),
		"pos": spec["pos"],
		"radius": float(spec.get("radius", 16.0)),
		"state": str(spec.get("state", "idle")),
		"visible": true,
		"blocking": bool(spec.get("blocking", false)),
	}
	if spec.has("size"):
		o["size"] = spec["size"]
	if node:
		o["node"] = node
		_add_stamp_collision(node, o)
	_register_object(o)
	return objects[oid]


func _add_stamp_collision(n: Node2D, o: Dictionary) -> void:
	if n == null or n.get_node_or_null("Body") != null:
		return
	var blocking := bool(o.get("blocking", false)) or str(o.get("kind", "")) == "earth_wall"
	var sz: Vector2 = o.get("size", Vector2(float(o.get("radius", 16.0)) * 2.0, float(o.get("radius", 16.0)) * 2.0))
	if blocking:
		var body := StaticBody2D.new()
		body.name = "Body"
		body.collision_layer = 4
		body.collision_mask = 0
		body.add_to_group("wall")
		body.set_meta("oid", str(o["id"]))
		body.set_meta("eid", str(o["id"]))
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = sz
		cs.shape = rect
		body.add_child(cs)
		n.add_child(body)
		return
	var area := Area2D.new()
	area.name = "Body"
	area.collision_layer = 8
	area.collision_mask = 0
	area.monitorable = true
	area.monitoring = false
	area.set_meta("oid", str(o["id"]))
	var cs2 := CollisionShape2D.new()
	var rect2 := RectangleShape2D.new()
	rect2.size = sz
	cs2.shape = rect2
	area.add_child(cs2)
	n.add_child(area)


func _register_earth_wall(spec: Dictionary) -> Dictionary:
	var sz: Vector2 = spec["size"]
	var o := {
		"id": spec["id"],
		"kind": "earth_wall",
		"role": "earth_wall",
		"pos": spec["pos"],
		"size": sz,
		"radius": maxf(sz.x, sz.y) * 0.5,
		"state": "intact",
		"visible": true,
	}
	_register_object(o)
	return objects[str(spec["id"])]


func _register_object(o: Dictionary) -> void:
	var oid := str(o.get("id", ""))
	if oid == "":
		return
	if objects.has(oid):
		return
	if not o.has("node") or o["node"] == null:
		o["node"] = _make_object_node(o)
	objects[oid] = o
	_object_order.append(oid)


func _make_object_node(o: Dictionary) -> Node2D:
	var n := Node2D.new()
	n.name = str(o["id"])
	n.position = o["pos"]
	n.z_index = int(o["pos"].y)
	var kind := str(o.get("kind", ""))
	var role := str(o.get("role", ""))
	var r: float = float(o.get("radius", 16.0))
	if kind == "earth_wall":
		var sz: Vector2 = o.get("size", Vector2(r * 2.0, 18.0))
		_build_earth_wall_visual(n, sz, _wall_side(str(o["id"])))
		var body := StaticBody2D.new()
		body.name = "Body"
		body.collision_layer = 4
		body.collision_mask = 0
		body.add_to_group("wall")
		body.set_meta("oid", str(o["id"]))
		body.set_meta("eid", str(o["id"]))
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = sz
		cs.shape = rect
		body.add_child(cs)
		n.add_child(body)
	elif kind == "swamp":
		# Wet lowland stamps live on ValleyMap. Object node is the interact handle.
		pass
	elif kind == "boulder":
		# Smash-mark stamp lives on ValleyMap.
		pass
	elif kind == "nest_rock" or kind == "nest" or kind == "lowland" or kind == "rim":
		# Lookbook stamps live on ValleyMap.
		pass
	elif kind == "water":
		n.add_child(_oval_sprite(r * 2.2, r * 1.25, Color(0.22, 0.45, 0.72, 0.72)))
	elif role == "cover":
		n.add_child(_oval_sprite(r * 2.0, r * 1.55, Color(0.45, 0.40, 0.36, 0.95)))
	elif kind == "hidden":
		n.add_child(_oval_sprite(r * 2.0, r * 2.0, Color(0.90, 0.35, 0.22, 0.95)))
	add_child(n)
	n.visible = bool(o.get("visible", true))
	return n


func _oval_sprite(w: float, h: float, color: Color) -> Sprite2D:
	var tw := maxi(8, int(ceil(w)))
	var th := maxi(8, int(ceil(h)))
	var img := Image.create(tw, th, false, Image.FORMAT_RGBA8)
	var c := Vector2(tw * 0.5, th * 0.5)
	for y in th:
		for x in tw:
			var p := Vector2((x + 0.5 - c.x) / (tw * 0.5), (y + 0.5 - c.y) / (th * 0.5))
			if p.length() <= 1.0:
				img.set_pixel(x, y, color)
	var spr := Sprite2D.new()
	spr.texture = ImageTexture.create_from_image(img)
	spr.centered = true
	return spr


func _tick_object_visuals() -> void:
	var desk := scene_id == SCENE_DESKTOP
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		var node: Node2D = o.get("node")
		if node == null:
			continue
		var kind := str(o.get("kind", ""))
		if kind == "file":
			o["visible"] = desk
			node.visible = desk
			continue
		if desk:
			node.visible = false
			continue
		node.visible = bool(o.get("visible", true))
		if str(o.get("kind", "")) == "earth_wall":
			# Stamp / rise tween owns melted and gap looks. Do not paint an orange slab.
			continue
		if str(o.get("state", "")) == "smashed":
			node.modulate = Color(0.55, 0.55, 0.55, 0.7)
		elif str(o.get("state", "")) == "triggered":
			node.modulate = Color(0.7, 0.7, 0.7, 0.35)


func _smash_cover(obj: Dictionary, _from_interact: bool) -> void:
	if str(obj.get("state", "")) == "smashed":
		return
	obj["state"] = "smashed"
	var pos: Vector2 = obj["pos"]
	emit_world_event("object_changed", "smashed", {"object": str(obj["id"]), "pos": [pos.x, pos.y]})


func _wet_object(obj: Dictionary) -> void:
	obj["state"] = "wet"
	var pos: Vector2 = obj["pos"]
	emit_world_event("object_changed", "wet", {"object": str(obj["id"]), "pos": [pos.x, pos.y]})


func _reveal_object(obj: Dictionary) -> void:
	if bool(obj.get("visible", true)) and str(obj.get("state", "")) == "revealed":
		return
	obj["visible"] = true
	obj["state"] = "revealed"
	var pos: Vector2 = obj["pos"]
	emit_world_event("object_changed", "revealed", {"object": str(obj["id"]), "pos": [pos.x, pos.y]})


func _stun_boss(_why: String) -> void:
	var boss = creatures.get(BOSS_ID)
	if boss == null or boss.cstate == "dead":
		return
	if boss.is_dashing():
		boss.finish_dash(false)
	boss.apply_stun(BOSS_STUN_S)
	_boss_phase = "stunned"
	_boss_phase_left = BOSS_STUN_S
	_boss_next = "shell"
	emit_world_event("creature_sense", "boss_stunned", {"actor": BOSS_ID})


func _overlaps_object(c, obj: Dictionary) -> bool:
	var pos: Vector2 = obj["pos"]
	var reach: float = float(obj.get("radius", 16.0)) + float(c.body_radius())
	return c.position.distance_to(pos) <= reach


func _in_swamp(c) -> bool:
	if c == null:
		return false
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) != "swamp":
			continue
		if str(o.get("state", "idle")) in ["dry", "melted"]:
			continue
		if _overlaps_object(c, o):
			return true
	return false


func _idle_boss() -> void:
	_boss_phase = "idle"
	_boss_phase_left = 0.0
	_boss_next = ""
	var boss = creatures.get(BOSS_ID)
	if boss == null or boss.cstate == "dead":
		return
	if boss.is_dashing():
		boss.finish_dash(false)
	boss.apply_stop()
	boss.hit_scale = 1.0
	boss.in_shell = false
	boss.ignore_hits = false
	boss.visible = scene_id != SCENE_DESKTOP


func _drop_turtle() -> void:
	var boss = creatures.get(BOSS_ID)
	if boss == null or boss.cstate == "dead":
		return
	_idle_boss()
	boss.hit_scale = 1.0
	boss.in_shell = false
	boss.ignore_hits = false
	boss.apply_damage(float(boss.hp_max) + 1.0)


func _place_c1_pocket() -> void:
	var c1 = creatures.get("c1")
	if c1 == null or c1.cstate == "dead":
		return
	c1.apply_stop()
	c1.position = _ValleyMapGD.MARKERS["pocket"]
	_cave_pos = c1.position
	_have_cave_pos = true


func _clear_combat_walls() -> void:
	var drop: Array = []
	for oid in objects.keys():
		if str(oid).begins_with("combat-wall-"):
			drop.append(oid)
	for oid in drop:
		var o: Dictionary = objects[oid]
		var node: Node = o.get("node")
		if node:
			node.queue_free()
		objects.erase(oid)
		_object_order.erase(oid)
	_boss_enclosed = false


func _boss_arm() -> void:
	_boss_phase = "windup"
	_boss_phase_left = BOSS_WINDUP_S
	_boss_next = "enclose"


func _tick_boss(delta: float) -> void:
	if scene_id == SCENE_DESKTOP:
		return
	var boss = creatures.get(BOSS_ID)
	if boss == null:
		return
	_sync_boss_resist(boss)
	_tick_swamp_slow()
	_tick_magma_pools(delta)
	if _boss_hold > 0.0:
		_boss_hold -= delta
		return
	if not _boss_ai or not match_live:
		_tick_boss_scripted(delta, boss)
		return
	if not _any_bound:
		return
	if boss.cstate == "dead":
		return
	if _boss_phase == "stunned":
		_boss_phase_left -= delta
		if boss.cstate != "stunned" or _boss_phase_left <= 0.0:
			_boss_enter_shell()
		return
	if _boss_phase == "charge":
		if not boss.is_dashing():
			_boss_enter_shell()
		return
	_boss_phase_left -= delta
	if _boss_phase_left > 0.0:
		return
	if _boss_phase == "windup":
		_boss_fire_next()
	elif _boss_phase == "shell":
		_boss_enter_peek()
	elif _boss_phase == "peek":
		_boss_phase = "windup"
		_boss_phase_left = BOSS_WINDUP_S
		_boss_next = "boulder"


func _sync_boss_resist(boss) -> void:
	var shell := _boss_phase == "shell"
	boss.ignore_hits = false
	boss.show_shield = false
	boss.in_shell = shell
	boss.hit_scale = BOSS_SHELL_FIRE_SCALE if shell else 1.0


func _tick_swamp_slow() -> void:
	var c1 = creatures.get("c1")
	if c1 == null:
		return
	c1.speed_scale = SWAMP_SLOW if _in_swamp(c1) else 1.0


func _boss_fire_next() -> void:
	var move := _boss_next
	if move == "enclose":
		_boss_enclose()
		_boss_next = "swamp"
		_boss_phase = "windup"
		_boss_phase_left = 0.25
	elif move == "swamp":
		_boss_swamp()
		_boss_next = "charge"
		_boss_phase = "windup"
		_boss_phase_left = 0.35
	elif move == "charge":
		_boss_start_charge()
	elif move == "boulder":
		_boss_falling_stone()
		_boss_next = "charge"
		_boss_phase = "windup"
		_boss_phase_left = 0.40
	else:
		_boss_start_charge()


func _tick_boss_scripted(delta: float, boss) -> void:
	if boss == null or boss.cstate == "dead":
		return
	if _boss_phase == "stunned":
		_boss_phase_left -= delta
		if boss.cstate != "stunned" or _boss_phase_left <= 0.0:
			_boss_enter_shell()
		return
	if _boss_phase == "charge":
		if not boss.is_dashing():
			_boss_enter_shell()
		return
	_boss_phase_left -= delta
	if _boss_phase_left > 0.0:
		return
	if _boss_phase == "shell":
		_boss_enter_peek()
	elif _boss_phase == "peek":
		_idle_boss()


func _boss_enclose() -> void:
	if _boss_enclosed:
		for oid in objects.keys():
			if str(oid).begins_with("combat-wall-"):
				_rise_earth_wall_node(objects[oid].get("node"))
		return
	var prey = creatures.get("c1")
	var center: Vector2 = prey.position if prey else _ValleyMapGD.MARKERS["yard"]
	for spec in _ValleyMapGD.combat_wall_specs(center):
		var o: Dictionary = _register_earth_wall(spec)
		_rise_earth_wall_node(o.get("node"))
	_boss_enclosed = true
	emit_world_event("creature_sense", "boss_walled", {"actor": BOSS_ID})


func _boss_swamp() -> void:
	if objects.has("swamp-1"):
		return
	var prey = creatures.get("c1")
	var at: Vector2 = _ValleyMapGD.MARKERS["lowland"]
	if prey:
		at = prey.position
	_register_object({
		"id": "swamp-1",
		"kind": "swamp",
		"role": "swamp",
		"pos": at,
		"radius": SWAMP_RADIUS,
		"state": "idle",
		"visible": true,
	})
	if _arena_map and _arena_map.has_method("soften_basin"):
		_arena_map.soften_basin()
	emit_world_event("object_changed", "wet", {"object": "swamp-1", "pos": [at.x, at.y]})


func _boss_start_charge(dir: Vector2 = Vector2(0, 0)) -> void:
	var boss = creatures.get(BOSS_ID)
	var prey = creatures.get("c1")
	if boss == null or boss.cstate == "dead":
		return
	var aim := dir
	if aim.length() <= 0.0001:
		if prey:
			aim = prey.position - boss.position
		else:
			aim = Vector2.LEFT
	if aim.length() <= 0.0001:
		aim = Vector2.LEFT
	aim = aim.normalized()
	_boss_phase = "charge"
	_boss_phase_left = BOSS_CHARGE_SECS
	boss.start_dash(aim, BOSS_CHARGE_SPEED, BOSS_CHARGE_SECS, {
		"skill": "boss_charge",
		"damage": BOSS_CHARGE_DAMAGE,
		"up_speed": 0.0,
		"radius": boss.body_radius(),
		"knockback": 90.0,
		"range": boss.body_radius(),
		"desc": {},
	})
	if boss.has_method("puff_dust"):
		boss.puff_dust()
	emit_world_event("creature_sense", "boss_charges", {"actor": BOSS_ID})


func _boss_charge_crash(c) -> bool:
	if c == null or str(c.dash_skill()) != "boss_charge":
		return false
	if objects.has("nest_rock") and _overlaps_object(c, objects["nest_rock"]):
		_stun_boss("nest_rock")
		return true
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) != "earth_wall":
			continue
		if str(o.get("state", "intact")) in ["melted", "gap", "smashed"]:
			continue
		if _overlaps_wall_box(c, o):
			_stun_boss("wall")
			return true
	if c.is_on_wall():
		for i in c.get_slide_collision_count():
			var col = c.get_slide_collision(i)
			if col == null:
				continue
			var collider = col.get_collider()
			if collider == null:
				continue
			var oid := ""
			if collider.has_meta("oid"):
				oid = str(collider.get_meta("oid"))
			elif collider.get_parent() and objects.has(str(collider.get_parent().name)):
				oid = str(collider.get_parent().name)
			if oid != "" and objects.has(oid) and str(objects[oid].get("kind", "")) == "earth_wall":
				if str(objects[oid].get("state", "intact")) in ["melted", "gap", "smashed"]:
					continue
				_stun_boss("wall")
				return true
	return false


func _boss_enter_shell() -> void:
	var boss = creatures.get(BOSS_ID)
	if boss and boss.cstate != "dead" and boss.cstate != "stunned":
		boss.apply_stop()
	_boss_phase = "shell"
	_boss_phase_left = BOSS_SHELL_S
	_boss_next = "peek"


func _boss_enter_peek() -> void:
	var boss = creatures.get(BOSS_ID)
	if boss and boss.cstate != "dead" and boss.cstate != "stunned":
		boss.apply_stop()
	_boss_phase = "peek"
	_boss_phase_left = BOSS_PEEK_S
	_boss_next = "boulder"
	emit_world_event("creature_sense", "boss_peek", {"actor": BOSS_ID})


func _boss_falling_stone() -> void:
	var prey = creatures.get("c1")
	var at: Vector2 = _ValleyMapGD.MARKERS["boulder_zone"]
	if objects.has("boulder_zone"):
		var obj: Dictionary = objects["boulder_zone"]
		at = obj["pos"]
		obj["state"] = "smashed"
	on_hit_burst(at, false)
	if _arena_map and _arena_map.has_method("smash_pad"):
		_arena_map.smash_pad()
	if prey and prey.position.distance_to(at) <= BOSS_BOULDER_RADIUS + float(prey.body_radius()):
		prey.take_hit(BOSS_BOULDER_DAMAGE, Vector2.ZERO)
	emit_world_event("creature_sense", "boss_boulder", {
		"actor": BOSS_ID,
		"pos": [at.x, at.y],
		"object": "boulder_zone",
	})


func _vfx_parent() -> Node:
	if has_node("Vfx"):
		return $Vfx
	return self


func on_hit_burst(pos: Vector2, fire: bool = true) -> void:
	PixelVfx.burst(_vfx_parent(), pos, fire)


func on_creature_hit(c, _dmg: float, chip: bool) -> void:
	if c == null:
		return
	on_hit_burst(c.position, not chip)


func on_proj_wall(p, body: Node) -> void:
	var pos: Vector2 = p.position if p else Vector2.ZERO
	on_hit_burst(pos, true)
	var oid := ""
	if body and body.has_meta("oid"):
		oid = str(body.get_meta("oid"))
	elif body and body.get_parent():
		oid = str(body.get_parent().name)
	if oid != "" and objects.has(oid):
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) == "earth_wall" and str(o.get("state", "intact")) == "intact":
			# Fireball dies on intact dirt. Dash is what opens a gap.
			pass


func _spawn_magma(c, target: Vector2, dir: Vector2, desc: Dictionary) -> void:
	var rad := float(desc.get("radius", 72.0))
	var life := float(desc.get("lifetime", 0.9))
	var dmg := float(desc.get("damage", 20.0))
	var at: Vector2 = target
	if at.length() <= 0.0001:
		at = c.position + dir * 24.0
	PixelVfx.magma_pool(_vfx_parent(), at, rad, life)
	_melt_near_walls(at, dir, rad)
	_dry_swamp_at(at, rad)
	_magma_pools.append({"pos": at, "radius": rad, "left": life, "damage": dmg})
	_magma_hit_boss(at, rad, dmg)


func _dry_swamp_at(at: Vector2, radius: float) -> void:
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) != "swamp":
			continue
		if str(o.get("state", "idle")) == "dry":
			continue
		var pos: Vector2 = o["pos"]
		if pos.distance_to(at) <= radius + float(o.get("radius", SWAMP_RADIUS)):
			o["state"] = "dry"
			if _arena_map and _arena_map.has_method("dry_basin"):
				_arena_map.dry_basin()
			emit_world_event("object_changed", "melted", {"object": oid, "pos": [pos.x, pos.y]})


func _magma_hit_boss(at: Vector2, radius: float, dmg: float) -> void:
	var boss = creatures.get(BOSS_ID)
	if boss == null or boss.cstate == "dead":
		return
	if boss.position.distance_to(at) > radius + float(boss.body_radius()):
		return
	if _boss_phase == "shell":
		if boss.has_method("apply_damage"):
			boss.apply_damage(maxf(1.0, dmg * 0.15))
	else:
		boss.take_hit(dmg, Vector2.ZERO)


func _tick_magma_pools(delta: float) -> void:
	if _magma_pools.is_empty():
		return
	var keep: Array = []
	var boss = creatures.get(BOSS_ID)
	for pool in _magma_pools:
		pool["left"] = float(pool.get("left", 0.0)) - delta
		if float(pool["left"]) <= 0.0:
			continue
		keep.append(pool)
		if boss == null or boss.cstate == "dead" or _boss_phase != "shell":
			continue
		var at: Vector2 = pool["pos"]
		if boss.position.distance_to(at) <= float(pool.get("radius", 72.0)) + float(boss.body_radius()):
			if boss.has_method("apply_damage"):
				boss.apply_damage(BOSS_SHELL_MAGMA_DPS * delta)
	_magma_pools = keep


func _spawn_fire_line(c, dir: Vector2, desc: Dictionary) -> void:
	var reach := float(desc.get("range", 160.0))
	var life := float(desc.get("lifetime", 1.6))
	var width := clampf(float(desc.get("radius", 8.0)), 4.0, 20.0)
	var a: Vector2 = c.position + dir.normalized() * 12.0
	var b: Vector2 = a + dir.normalized() * reach
	PixelVfx.fire_line(_vfx_parent(), a, b, width, life)
	if _arena_map and _arena_map.has_method("scorch_line"):
		_arena_map.scorch_line(a, b, width * 1.4)


func _apply_heat_ward(c, desc: Dictionary) -> void:
	var life := clampf(float(desc.get("lifetime", 1.5)), 1.2, 1.8)
	PixelVfx.heat_ward(c, life)
	_heat_ward_left[c.eid] = life


func _tick_heat_ward(delta: float) -> void:
	if _heat_ward_left.is_empty():
		return
	var drop: Array = []
	for eid in _heat_ward_left.keys():
		_heat_ward_left[eid] = float(_heat_ward_left[eid]) - delta
		if float(_heat_ward_left[eid]) <= 0.0:
			drop.append(eid)
	for eid in drop:
		_heat_ward_left.erase(eid)


func _melt_near_walls(origin: Vector2, dir: Vector2, radius: float) -> void:
	var best = null
	var best_score := 1e9
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) != "earth_wall":
			continue
		if str(o.get("state", "intact")) != "intact":
			continue
		var d := _dist_to_aabb(origin, o["pos"], o.get("size", Vector2(18, 18)))
		if d > radius + 12.0:
			continue
		var along := (o["pos"] as Vector2 - origin).dot(dir.normalized() if dir.length() > 0.0001 else Vector2.RIGHT)
		var score := d - along * 0.35
		if score < best_score:
			best_score = score
			best = o
	if best != null:
		_set_earth_wall_state(best, "melted")


func _dash_touch_walls(c) -> void:
	var skill := str(c.dash_skill())
	if skill != "flame_dash":
		return
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) != "earth_wall":
			continue
		if str(o.get("state", "intact")) != "intact":
			continue
		if _overlaps_wall_box(c, o):
			_set_earth_wall_state(o, "gap")
			on_hit_burst(c.position, true)
			return


func _overlaps_wall_box(c, obj: Dictionary) -> bool:
	var extra := 2.0
	if c.has_method("is_dashing") and c.is_dashing() and c.has_method("dash_radius"):
		extra = maxf(extra, float(c.dash_radius()))
	var d := _dist_to_aabb(c.position, obj["pos"], obj.get("size", Vector2(18, 18)))
	return d <= float(c.body_radius()) + extra


func _dist_to_aabb(p: Vector2, center: Vector2, size: Vector2) -> float:
	var half := size * 0.5
	var dx := maxf(0.0, absf(p.x - center.x) - half.x)
	var dy := maxf(0.0, absf(p.y - center.y) - half.y)
	return sqrt(dx * dx + dy * dy)


func _set_earth_wall_state(obj: Dictionary, state: String) -> void:
	if str(obj.get("state", "")) == state:
		return
	obj["state"] = state
	var node: Node2D = obj.get("node")
	var open := state in ["melted", "gap", "smashed"]
	if node:
		var body := node.get_node_or_null("Body")
		if body:
			body.collision_layer = 0 if open else 4
			body.set_deferred("collision_layer", 0 if open else 4)
		_ValleyMapGD.apply_stamp_tex(node, _ValleyMapGD.wall_tex_stem(state))
		if state == "melted":
			PixelVfx.melt_bricks(self, node)
		elif state == "gap":
			PixelVfx.gap_bricks(self, node)
		elif state == "smashed":
			PixelVfx.smash_bricks(self, node)
	var pos: Vector2 = obj["pos"]
	emit_world_event("object_changed", state, {"object": str(obj["id"]), "pos": [pos.x, pos.y]})
	if str(obj.get("id", "")) == "pocket-wall-e" and state in ["melted", "gap"]:
		if not _tutorial and _cam and str(_cam.get("recipe")) == "pocket_tight":
			play_cam("pull_out")


func _wall_side(oid: String) -> String:
	if oid.ends_with("-n"):
		return "n"
	if oid.ends_with("-s"):
		return "s"
	if oid.ends_with("-e"):
		return "e"
	if oid.ends_with("-w"):
		return "w"
	return "s"


func _build_earth_wall_visual(n: Node2D, sz: Vector2, side: String) -> void:
	if n.get_node_or_null("Stamp") != null:
		return
	_ValleyMapGD.attach_wall_stamp(n, side)
	# Keep a south-face height so kit-clip / VFX checks still see a 3/4 box.
	n.set_meta("wall_size", sz)
	n.set_meta("wall_side", side)


func _east_wall_open() -> bool:
	if not objects.has("pocket-wall-e"):
		return false
	return str(objects["pocket-wall-e"].get("state", "intact")) in ["melted", "gap", "smashed"]


func _reset_earth_wall_visual(n: Node2D) -> void:
	if n == null:
		return
	_ValleyMapGD.apply_stamp_tex(n, "wall")
	var spr := n.get_node_or_null("Stamp") as Sprite2D
	if spr:
		spr.modulate = Color.WHITE
		if spr.has_meta("rest_scale"):
			spr.scale = spr.get_meta("rest_scale")
		else:
			spr.scale = Vector2.ONE
	for child_name in ["Cap", "Face", "Side"]:
		var s = n.get_node_or_null(child_name)
		if s:
			s.modulate = Color.WHITE
			s.scale = Vector2.ONE


func _restore_earth_walls() -> void:
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) != "earth_wall":
			continue
		o["state"] = "intact"
		var node: Node2D = o.get("node")
		if node:
			var body := node.get_node_or_null("Body")
			if body:
				body.collision_layer = 4
				body.set_deferred("collision_layer", 4)
			_reset_earth_wall_visual(node)
		var pos: Vector2 = o["pos"]
		emit_world_event("object_changed", "intact", {"object": str(o["id"]), "pos": [pos.x, pos.y]})
	_rise_earth_walls()
	play_cam("push_in")


func _rise_earth_walls() -> void:
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) != "earth_wall":
			continue
		if str(o.get("state", "intact")) != "intact":
			continue
		_rise_earth_wall_node(o.get("node"))


func _rise_earth_wall_node(node: Node) -> void:
	if node == null:
		return
	var stamp := node.get_node_or_null("Stamp") as Sprite2D
	var cap := node.get_node_or_null("Cap")
	var face := node.get_node_or_null("Face")
	var side_n := node.get_node_or_null("Side")
	var tw := create_tween()
	tw.set_parallel(true)
	if stamp:
		var rest: Vector2 = stamp.get_meta("rest_scale") if stamp.has_meta("rest_scale") else stamp.scale
		stamp.scale = Vector2(rest.x, rest.y * 0.06)
		stamp.modulate.a = 0.55
		tw.tween_property(stamp, "scale", rest, 0.62).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(stamp, "modulate:a", 1.0, 0.22)
	if cap:
		cap.scale = Vector2(1.0, 0.35)
		cap.modulate.a = 0.55
		tw.tween_property(cap, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(cap, "modulate:a", 1.0, 0.22)
	if face:
		# Grow face height down from the cap. Do not squash a flat stamp.
		face.scale = Vector2(1.0, 0.04)
		tw.tween_property(face, "scale:y", 1.0, 0.62).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if side_n:
		side_n.scale = Vector2(1.0, 0.06)
		tw.tween_property(side_n, "scale:y", 1.0, 0.58).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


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


func tutorial_sleep_turtle() -> void:
	_boss_ai = false
	_idle_boss()
	_clear_combat_walls()
	var e1 = creatures.get(BOSS_ID)
	if e1 == null or e1.cstate == "dead":
		return
	e1.position = _ValleyMapGD.MARKERS["nest"]
	e1.facing = Vector2.LEFT
	e1.apply_stop()
	e1.visible = scene_id != SCENE_DESKTOP
	e1.hp = e1.hp_max
	e1.hit_scale = 1.0
	e1.in_shell = false
	e1.ignore_hits = false
	if e1.has_method("clear_down"):
		e1.clear_down()


func tutorial_enclose() -> void:
	_boss_ai = false
	_boss_enclose()


func tutorial_swamp(point: Vector2) -> void:
	_boss_ai = false
	var at: Vector2 = point
	if at.length() <= 0.0001:
		at = _ValleyMapGD.MARKERS["lowland"]
	if objects.has("swamp-1"):
		objects["swamp-1"]["pos"] = at
		objects["swamp-1"]["state"] = "idle"
		var node: Node2D = objects["swamp-1"].get("node")
		if node:
			node.position = at
			node.visible = true
		if _arena_map and _arena_map.has_method("soften_basin"):
			_arena_map.soften_basin()
		return
	_register_object({
		"id": "swamp-1",
		"kind": "swamp",
		"role": "swamp",
		"pos": at,
		"radius": SWAMP_RADIUS,
		"state": "idle",
		"visible": true,
	})
	if _arena_map and _arena_map.has_method("soften_basin"):
		_arena_map.soften_basin()
	emit_world_event("object_changed", "wet", {"object": "swamp-1", "pos": [at.x, at.y]})


func tutorial_charge(dir_or_point: Vector2) -> void:
	_boss_ai = false
	var boss = creatures.get(BOSS_ID)
	var prey = creatures.get("c1")
	if boss == null or boss.cstate == "dead":
		return
	var target := dir_or_point
	if target.length() <= 2.0:
		if prey:
			target = prey.position
		else:
			target = boss.position + Vector2.LEFT * 80.0
	if _boss_enclosed and prey:
		var center: Vector2 = prey.position
		var half := _ValleyMapGD.COMBAT_SPAN * 0.5 - Vector2(40, 40)
		var inner := Rect2(center - half, half * 2.0)
		if not inner.has_point(boss.position):
			var n: Vector2 = target - boss.position
			if n.length() <= 0.0001:
				n = Vector2.LEFT
			n = n.normalized()
			var stand: Vector2 = prey.position - n * 72.0
			stand.x = clampf(stand.x, inner.position.x, inner.position.x + inner.size.x)
			stand.y = clampf(stand.y, inner.position.y, inner.position.y + inner.size.y)
			boss.position = stand
			boss.apply_stop()
	var aim: Vector2 = target - boss.position
	if aim.length() <= 0.0001:
		aim = Vector2.LEFT
	_boss_start_charge(aim)


func tutorial_boulder(point: Vector2) -> void:
	_boss_ai = false
	var at: Vector2 = point
	if at.length() <= 0.0001:
		at = _ValleyMapGD.MARKERS["boulder_zone"]
	if objects.has("boulder_zone"):
		objects["boulder_zone"]["pos"] = at
	_boss_falling_stone()


func tutorial_shell() -> void:
	_boss_ai = false
	_boss_enter_shell()


func tutorial_peek() -> void:
	_boss_ai = false
	_boss_enter_peek()


func tutorial_melt_side(side: String) -> void:
	var key := side.strip_edges().to_lower()
	var oid := "pocket-wall-e"
	match key:
		"east", "e":
			oid = "pocket-wall-e"
		"west", "w":
			oid = "pocket-wall-w"
		"north", "n":
			oid = "pocket-wall-n"
		"south", "s":
			oid = "pocket-wall-s"
	if objects.has(oid):
		_set_earth_wall_state(objects[oid], "melted")


func tutorial_rise_pocket() -> void:
	_clear_combat_walls()
	for oid in ["pocket-wall-n", "pocket-wall-s", "pocket-wall-e", "pocket-wall-w"]:
		if not objects.has(oid):
			continue
		var o: Dictionary = objects[oid]
		o["state"] = "intact"
		var node: Node2D = o.get("node")
		if node:
			var body := node.get_node_or_null("Body")
			if body:
				body.collision_layer = 4
				body.set_deferred("collision_layer", 4)
			_reset_earth_wall_visual(node)
		var pos: Vector2 = o["pos"]
		emit_world_event("object_changed", "intact", {"object": oid, "pos": [pos.x, pos.y]})
	_rise_earth_walls()


func tutorial_nearest_wall(from: Vector2) -> Vector2:
	var best: Vector2 = from + Vector2.RIGHT * 72.0
	var best_d := 1e9
	for oid in objects.keys():
		var o: Dictionary = objects[oid]
		if str(o.get("kind", "")) != "earth_wall":
			continue
		if str(o.get("state", "intact")) in ["melted", "smashed"]:
			continue
		var pos: Vector2 = o["pos"]
		var d := _dist_to_aabb(from, pos, o.get("size", Vector2(18, 18)))
		if d < best_d:
			best_d = d
			best = pos
	return best


func tutorial_trainer_outside() -> void:
	_place_trainer(TRAINER_OUTSIDE, Vector2.LEFT, false)


func tutorial_trainer_walk(dest: Vector2) -> void:
	_place_trainer(dest, Vector2.RIGHT if dest.x >= TRAINER_OUTSIDE.x else Vector2.LEFT, true)


func tutorial_go_desktop() -> void:
	_beat = "home"
	_boss_ai = false
	show_subtitle("")
	_apply_scene(SCENE_DESKTOP)
	play_cam("full_arena")
