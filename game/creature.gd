class_name Creature
extends CharacterBody2D

const LAYER_CREATURE := 1
const LAYER_WALL := 4
const BODY_PX := 38.0
const BODY_RADIUS := 18.0
const ARRIVE_PX := 10.0
const CHARGE_PER_SEC := 1.0
const REST_HP_PER_SEC := 15.0
const REST_MP_PER_SEC := 20.0
const CAST_SECS := 0.45
const STUN_SECS := 0.30
const CHARGE_IDLE_DECAY_SECS := 2.0
const SPEED_SLOW := 150.0
const SPEED_MELEE := 180.0
const SPEED_FAST := 200.0
const DEFAULT_SPEED := SPEED_FAST
const MOVE_SPEED_MIN := 0.0
const MOVE_SPEED_MAX := 300.0
const JUMP_HEIGHT_MAX := 120.0
const HOP_GRAVITY := 1600.0
const JUMP_SPEED := 620.0
const MOVE_BURST_PX := 140.0
const FLY_SPEED := SPEED_SLOW
const KNOCKBACK_DECAY := 800.0
const SPEECH_SECS := 2.5
const GRAB_SECS := 0.55
const HP_DEFAULT := 100.0
const MP_DEFAULT := 50.0

var eid := ""
var team := 0
var hp := HP_DEFAULT
var hp_max := HP_DEFAULT
var mp := MP_DEFAULT
var mp_max := MP_DEFAULT
var facing := Vector2.RIGHT
var cstate := "idle"
var charge := 0.0
var cd := {}
var move_speed := DEFAULT_SPEED
var native_speed := DEFAULT_SPEED
var native_faces_right := true
var persona := ""
var can_fly := false
var can_jump := false
var learned: Array = []
var _impulse := Vector2.ZERO
var _dash := {}
var _hopping := false
var _hop_origin_y := 0.0

var _move_point := false
var _move_dir := false
var _target := Vector2.ZERO
var _dir := Vector2.RIGHT
var _stuck_t := 0.0
var _cast_left := 0.0
var _stun_left := 0.0
var _charge_idle := 0.0
var _knockback := Vector2.ZERO
var _speech_left := 0.0
var _grab_left := 0.0
var _bars: Node2D
var _arena := Vector2(1280.0, 720.0)
var _radius := BODY_RADIUS
var _textures := {}

const LocomotionScript := preload("res://locomotion.gd")

var _loco: Node
var _hp_fill: ColorRect
var _mp_fill: ColorRect
var _bubble: Label
var _chroma: ShaderMaterial
var _name_label: Label
var display_name := ""
var ignore_hits := false
var show_shield := false
var hit_scale := 1.0
var in_shell := false
var speed_scale := 1.0
var _script_down := false


func setup(p_id: String, p_team: int, p_pos: Vector2, p_facing: Vector2, p_tex: Dictionary, p_faces_right: bool, p_arena: Vector2, chroma: ShaderMaterial, p_radius: float = BODY_RADIUS) -> void:
	eid = p_id
	team = p_team
	position = p_pos
	facing = p_facing.normalized() if p_facing.length() > 0.0 else Vector2.RIGHT
	_textures = p_tex
	native_faces_right = p_faces_right
	_arena = p_arena
	_chroma = chroma
	_radius = p_radius
	learned = []
	_dash = {}
	_impulse = Vector2.ZERO
	_hopping = false
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	collision_layer = LAYER_CREATURE
	collision_mask = LAYER_WALL
	add_to_group("creature")


func _ready() -> void:
	z_as_relative = false
	_loco = LocomotionScript.new()
	if _loco.has_method("configure"):
		_loco.configure(_chroma, native_faces_right, BODY_PX)
	add_child(_loco)
	if _loco.has_method("set_clips"):
		_loco.set_clips(_textures)

	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = _radius
	cs.shape = circle
	add_child(cs)

	_bars = Node2D.new()
	_bars.position = Vector2(-16.0, -28.0)
	add_child(_bars)
	var hp_bg := ColorRect.new()
	hp_bg.size = Vector2(32.0, 4.0)
	hp_bg.color = Color(0.12, 0.12, 0.12, 0.85)
	_bars.add_child(hp_bg)
	_hp_fill = ColorRect.new()
	_hp_fill.size = Vector2(32.0, 4.0)
	_hp_fill.color = Color(0.85, 0.25, 0.22)
	_bars.add_child(_hp_fill)
	var mp_bg := ColorRect.new()
	mp_bg.position = Vector2(0.0, 5.0)
	mp_bg.size = Vector2(32.0, 3.0)
	mp_bg.color = Color(0.12, 0.12, 0.12, 0.85)
	_bars.add_child(mp_bg)
	_mp_fill = ColorRect.new()
	_mp_fill.position = Vector2(0.0, 5.0)
	_mp_fill.size = Vector2(32.0, 3.0)
	_mp_fill.color = Color(0.25, 0.55, 0.95)
	_bars.add_child(_mp_fill)

	_name_label = Label.new()
	_name_label.text = display_name if display_name != "" else eid
	_name_label.position = Vector2(-16.0, 16.0)
	_name_label.add_theme_font_size_override("font_size", 11)
	_name_label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92))
	_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_name_label.add_theme_constant_override("outline_size", 4)
	add_child(_name_label)

	_bubble = Label.new()
	_bubble.visible = false
	_bubble.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bubble.position = Vector2(-70.0, -48.0)
	_bubble.size = Vector2(140.0, 22.0)
	_bubble.add_theme_font_size_override("font_size", 14)
	_bubble.add_theme_color_override("font_color", Color(1, 1, 1))
	_bubble.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.12))
	_bubble.add_theme_constant_override("outline_size", 6)
	add_child(_bubble)


func apply_persona(row: Dictionary, refill: bool) -> void:
	persona = str(row.get("id", ""))
	var stats = row.get("stats", {})
	if typeof(stats) != TYPE_DICTIONARY:
		stats = {}
	hp_max = float(stats.get("hp_max", hp_max))
	mp_max = float(stats.get("mp_max", mp_max))
	native_speed = float(stats.get("move_speed", native_speed))
	move_speed = native_speed
	if refill:
		hp = hp_max
		mp = mp_max
	else:
		hp = minf(hp, hp_max)
		mp = minf(mp, mp_max)
	var loc = row.get("locomotion", {})
	if typeof(loc) != TYPE_DICTIONARY:
		loc = {}
	can_fly = bool(loc.get("fly", false))
	can_jump = bool(loc.get("jump", false))
	learned = []
	var sk = row.get("skills", [])
	if sk is Array:
		for s in sk:
			learned.append(str(s))


func knows(skill: String) -> bool:
	return skill in learned


func is_dashing() -> bool:
	return not _dash.is_empty() and float(_dash.get("left", 0.0)) > 0.0


func dash_skill() -> String:
	return str(_dash.get("skill", ""))


func dash_radius() -> float:
	return float(_dash.get("radius", _radius))


func dash_damage() -> float:
	return float(_dash.get("damage", 0.0))


func dash_knockback() -> float:
	return float(_dash.get("knockback", 0.0))


func dash_already_hit() -> bool:
	return bool(_dash.get("hit", false))


func dash_desc() -> Dictionary:
	var d = _dash.get("desc", {})
	return d if typeof(d) == TYPE_DICTIONARY else {}


func body_radius() -> float:
	return _radius


func mark_dash_hit() -> void:
	if not _dash.is_empty():
		_dash["hit"] = true


func start_dash(dir: Vector2, speed: float, duration: float, extra: Dictionary) -> void:
	_clear_move()
	_dash = extra.duplicate(true)
	_dash["left"] = duration
	_dash["dir"] = dir.normalized() if dir.length() > 0.0 else facing
	_dash["speed"] = speed
	_dash["hit"] = false
	facing = _dash["dir"]
	cstate = "moving"
	_cast_left = 0.0


func finish_dash(up_kick: bool) -> void:
	if _dash.is_empty():
		return
	var up := float(_dash.get("up_speed", 0.0))
	_dash = {}
	velocity = Vector2.ZERO
	if up_kick and up > 0.0:
		_impulse = Vector2(0.0, -up)
		_hopping = true
		_hop_origin_y = position.y
	if cstate != "dead" and cstate != "stunned":
		cstate = "idle"


func set_fire_trail(on: bool) -> void:
	if is_instance_valid(_loco) and _loco.has_method("set_fire_trail"):
		_loco.set_fire_trail(on)


func puff_dust() -> void:
	if is_instance_valid(_loco) and _loco.has_method("puff"):
		_loco.puff()


func play_grab() -> void:
	_grab_left = GRAB_SECS
	_refresh_visuals()


func is_grabbing() -> bool:
	return _grab_left > 0.0


func set_bars_visible(on: bool) -> void:
	if _bars:
		_bars.visible = on
	if _name_label:
		_name_label.visible = on


func _physics_process(delta: float) -> void:
	_tick_cd(delta)
	_tick_speech(delta)
	if _grab_left > 0.0:
		_grab_left -= delta
		if _grab_left < 0.0:
			_grab_left = 0.0
	if _tick_dash(delta):
		_clamp_arena()
		_refresh_visuals()
		return
	match cstate:
		"dead":
			velocity = Vector2.ZERO
			if _script_down:
				_stun_left -= delta
				if _stun_left <= 0.0:
					clear_down()
		"stunned":
			velocity = _knockback
			move_and_slide()
			_knockback = _knockback.move_toward(Vector2.ZERO, KNOCKBACK_DECAY * delta)
			_stun_left -= delta
			if _stun_left <= 0.0:
				cstate = "idle"
				velocity = Vector2.ZERO
		"charging":
			velocity = Vector2.ZERO
			charge = minf(1.0, charge + CHARGE_PER_SEC * delta)
			_charge_idle = 0.0
		"resting":
			velocity = Vector2.ZERO
			hp = minf(hp_max, hp + REST_HP_PER_SEC * delta)
			mp = minf(mp_max, mp + REST_MP_PER_SEC * delta)
		"casting":
			_do_move()
			_cast_left -= delta
			if _cast_left <= 0.0:
				cstate = "moving" if _has_move() else "idle"
		"moving":
			_do_move()
		_:
			velocity = Vector2.ZERO
			_charge_idle += delta
			if _charge_idle >= CHARGE_IDLE_DECAY_SECS:
				charge = 0.0
	_apply_impulse(delta)
	_clamp_arena()
	z_index = int(position.y)
	_refresh_visuals()


func _do_move() -> void:
	if not _has_move() or cstate == "charging" or cstate == "resting" or cstate == "dead" or cstate == "stunned":
		velocity = Vector2.ZERO
		return
	if _move_point:
		var to_t := _target - position
		if to_t.length() <= ARRIVE_PX:
			velocity = Vector2.ZERO
			_clear_move()
			if cstate == "moving":
				cstate = "idle"
			return
		facing = to_t.normalized()
		velocity = facing * move_speed * speed_scale
	elif _move_dir:
		facing = _dir
		velocity = _dir * move_speed * speed_scale
	var before := position
	move_and_slide()
	var moved := position.distance_to(before)
	if _move_dir and (is_on_wall() or _against_edge()):
		_stop_now()
	elif _move_point and (is_on_wall() or moved < 0.2):
		_stuck_t += get_physics_process_delta_time()
		if _stuck_t >= 0.12:
			_stop_now()
	else:
		_stuck_t = 0.0
	if velocity.length() > 1.0:
		facing = velocity.normalized()


func _against_edge() -> bool:
	var m := _radius + 16.0
	return position.x <= m + 0.5 or position.x >= _arena.x - m - 0.5 or position.y <= m + 0.5 or position.y >= _arena.y - m - 0.5


func _clamp_arena() -> void:
	var m := _radius + 16.0
	position.x = clampf(position.x, m, _arena.x - m)
	position.y = clampf(position.y, m, _arena.y - m)


func _tick_cd(delta: float) -> void:
	var keys := cd.keys()
	for k in keys:
		cd[k] = maxf(0.0, float(cd[k]) - delta)
		if float(cd[k]) <= 0.0:
			cd.erase(k)


func _tick_speech(delta: float) -> void:
	if _speech_left <= 0.0:
		return
	_speech_left -= delta
	if _speech_left <= 0.0:
		_bubble.visible = false


func _has_move() -> bool:
	return _move_point or _move_dir


func _clear_move() -> void:
	_move_point = false
	_move_dir = false
	_stuck_t = 0.0
	velocity = Vector2.ZERO


func _stop_now() -> void:
	_clear_move()
	if cstate == "moving":
		cstate = "idle"


func apply_move_point(pt: Vector2, speed: float) -> void:
	move_speed = speed
	var raw := pt
	var dest := _clamp_point(pt)
	# Point moves go to the point. Hop is dx,dy mostly -y, not "y is smaller".
	# Voice "go left" often arrives as x=0 (the wall). Cap that to a short burst.
	if _is_edge_target(raw) and position.distance_to(dest) > MOVE_BURST_PX * 1.1:
		var dir := dest - position
		if dir.length() > 0.0001:
			dest = _clamp_point(position + dir.normalized() * MOVE_BURST_PX)
	_target = dest
	_move_point = true
	_move_dir = false
	_hopping = false
	_impulse = Vector2.ZERO
	if cstate != "casting" and cstate != "stunned" and cstate != "dead":
		cstate = "moving"
	_refresh_visuals()


func apply_move_dir(d: Vector2, speed: float) -> void:
	move_speed = speed
	if d.length() <= 0.0001:
		return
	var n := d.normalized()
	if can_jump and _looks_like_hop(n):
		apply_hop(n.x)
		return
	# dx,dy is a short burst, not a run until the clamp.
	apply_move_point(position + n * MOVE_BURST_PX, speed)


func apply_hop(along_x: float = 0.0) -> void:
	if not can_jump:
		var dir := Vector2(along_x, -1.0)
		if dir.length() <= 0.0001:
			dir = Vector2(0, -1)
		apply_move_point(position + dir.normalized() * MOVE_BURST_PX, move_speed)
		return
	_clear_move()
	if abs(along_x) > 0.15:
		facing = Vector2(signf(along_x), 0.0)
		_target = _clamp_point(position + Vector2(signf(along_x) * 48.0, 0.0))
		_move_point = true
	_impulse = Vector2(0.0, -JUMP_SPEED)
	_hopping = true
	_hop_origin_y = position.y
	if cstate != "casting" and cstate != "stunned" and cstate != "dead":
		cstate = "moving"
	_refresh_visuals()


func is_hopping() -> bool:
	return _hopping


func _looks_like_hop(delta: Vector2) -> bool:
	if delta.y >= -0.35:
		return false
	return abs(delta.y) >= abs(delta.x) * 0.65


func _is_edge_target(pt: Vector2) -> bool:
	var m := _radius + 16.0
	return pt.x <= m + 1.0 or pt.x >= _arena.x - m - 1.0 or pt.y <= m + 1.0 or pt.y >= _arena.y - m - 1.0


func apply_stop() -> void:
	if is_dashing():
		finish_dash(false)
	_hopping = false
	_impulse = Vector2.ZERO
	_clear_move()
	velocity = Vector2.ZERO
	if cstate != "dead" and cstate != "charging" and cstate != "resting" and cstate != "stunned":
		cstate = "idle"
		_cast_left = 0.0
	if is_instance_valid(_loco) and _loco.has_method("halt"):
		_loco.halt()
	_refresh_visuals()


func apply_charge(on: bool) -> void:
	_clear_move()
	if on:
		cstate = "charging"
		_charge_idle = 0.0
	else:
		cstate = "idle"
		_charge_idle = 0.0
	_refresh_visuals()


func apply_rest(on: bool) -> void:
	_clear_move()
	if on:
		charge = 0.0
		cstate = "resting"
	else:
		cstate = "idle"
	_refresh_visuals()


func begin_cast(secs: float = CAST_SECS) -> void:
	_clear_move()
	velocity = Vector2.ZERO
	_cast_left = maxf(0.0, secs)
	cstate = "casting"
	if _cast_left <= 0.0:
		cstate = "idle"
	_refresh_visuals()


func consume_charge() -> float:
	var c := charge
	charge = 0.0
	_charge_idle = 0.0
	return c


func set_cooldown(skill: String, secs: float) -> void:
	if secs > 0.0:
		cd[skill] = secs


func take_hit(dmg: float, kb: Vector2) -> void:
	if cstate == "dead":
		return
	if ignore_hits:
		return
	var amt := dmg * hit_scale
	hp = maxf(0.0, hp - amt)
	var chip := hit_scale <= 0.1
	var w := get_parent()
	if w and w.has_method("on_creature_hit"):
		w.on_creature_hit(self, amt, chip)
	if hp <= 0.0:
		_die()
		return
	if chip:
		# Shell chip: spark only, almost no damage, no stun.
		return
	_knockback = kb
	_stun_left = STUN_SECS
	_clear_move()
	cstate = "stunned"


func apply_damage(dmg: float) -> void:
	if cstate == "dead":
		return
	hp = maxf(0.0, hp - dmg)
	if hp <= 0.0:
		_die()


func apply_down(secs: float = 1.4) -> void:
	if is_dashing():
		finish_dash(false)
	_clear_move()
	_script_down = true
	_stun_left = maxf(0.2, secs)
	hp = maxf(1.0, hp)
	cstate = "dead"
	velocity = Vector2.ZERO
	_refresh_visuals()


func clear_down() -> void:
	if not _script_down and not (cstate == "dead" and hp > 0.0):
		return
	_script_down = false
	_stun_left = 0.0
	if cstate == "dead" and hp > 0.0:
		cstate = "idle"
	_refresh_visuals()


func force_idle() -> void:
	if cstate == "dead" and hp <= 0.0:
		return
	clear_down()
	if is_dashing():
		finish_dash(false)
	_stun_left = 0.0
	_cast_left = 0.0
	if cstate == "stunned" or cstate == "casting":
		cstate = "idle"
	_refresh_visuals()


func apply_stun(secs: float) -> void:
	if cstate == "dead":
		return
	if is_dashing():
		finish_dash(false)
	_stun_left = maxf(_stun_left, secs)
	_clear_move()
	_impulse = Vector2.ZERO
	velocity = Vector2.ZERO
	cstate = "stunned"


func set_display_name(text: String) -> void:
	display_name = text
	if _name_label:
		_name_label.text = display_name if display_name != "" else eid


func say(text: String) -> void:
	_bubble.text = text
	_bubble.visible = true
	_speech_left = SPEECH_SECS


func wire_state() -> String:
	return cstate


func export_entity() -> Dictionary:
	var cd_out := {}
	for k in cd.keys():
		cd_out[str(k)] = float(cd[k])
	var out := {
		"id": eid,
		"type": "creature",
		"team": team,
		"pos": [position.x, position.y],
		"vel": [velocity.x, velocity.y],
		"facing": [facing.x, facing.y],
		"hp": hp,
		"hp_max": hp_max,
		"mp": mp,
		"mp_max": mp_max,
		"state": cstate,
		"charge": charge,
		"cd": cd_out,
		"persona": persona,
		"fly": can_fly,
		"jump": can_jump,
	}
	if _grab_left > 0.0:
		out["pose"] = "grab"
	return out


func _die() -> void:
	hp = 0.0
	cstate = "dead"
	_clear_move()
	charge = 0.0
	var w := get_parent()
	if w and w.has_method("on_creature_down"):
		w.on_creature_down(self)


func _tick_dash(delta: float) -> bool:
	if _dash.is_empty():
		return false
	_dash["left"] = float(_dash.get("left", 0.0)) - delta
	var dir: Vector2 = _dash.get("dir", facing)
	if dir.length() <= 0.0001:
		dir = facing if facing.length() > 0.0001 else Vector2.RIGHT
	facing = dir.normalized()
	velocity = facing * float(_dash.get("speed", native_speed))
	move_and_slide()
	_apply_impulse(delta)
	if str(_dash.get("skill", "")) != "flame_dash" and Engine.get_physics_frames() % 3 == 0:
		puff_dust()
	var w := get_parent()
	if w and w.has_method("on_dash_moved"):
		w.on_dash_moved(self)
	if _dash.is_empty():
		return true
	if float(_dash.get("left", 0.0)) <= 0.0:
		if w and w.has_method("on_dash_ended"):
			w.on_dash_ended(self)
		elif not _dash.is_empty():
			finish_dash(false)
	return true


func _apply_impulse(delta: float) -> void:
	if cstate == "dead":
		_impulse = Vector2.ZERO
		_hopping = false
		return
	if _hopping:
		velocity.y += _impulse.y
		if cstate != "charging" and cstate != "resting" and not is_dashing():
			move_and_slide()
		_impulse.y += HOP_GRAVITY * delta
		if position.y <= _hop_origin_y - JUMP_HEIGHT_MAX:
			position.y = _hop_origin_y - JUMP_HEIGHT_MAX
			if _impulse.y < 0.0:
				_impulse.y = 0.0
		if _impulse.y > 0.0 and position.y >= _hop_origin_y:
			position.y = _hop_origin_y
			_impulse = Vector2.ZERO
			_hopping = false
		return
	if _impulse.length() <= 0.5:
		_impulse = Vector2.ZERO
		return
	velocity += _impulse
	if cstate != "charging" and cstate != "resting" and not is_dashing():
		move_and_slide()
	_impulse = _impulse.move_toward(Vector2.ZERO, KNOCKBACK_DECAY * delta)


func _clamp_point(pt: Vector2) -> Vector2:
	var m := _radius + 16.0
	return Vector2(clampf(pt.x, m, _arena.x - m), clampf(pt.y, m, _arena.y - m))


func locomotion_clip() -> String:
	if is_instance_valid(_loco) and _loco.has_method("current_clip"):
		return str(_loco.current_clip())
	return ""


func locomotion_has_shadow() -> bool:
	return is_instance_valid(_loco) and _loco.has_method("has_visible_shadow") and bool(_loco.has_visible_shadow())


func locomotion_frame() -> int:
	if is_instance_valid(_loco) and _loco.has_method("current_frame"):
		return int(_loco.current_frame())
	return -1


func tick_locomotion(delta: float, vel: Vector2, state: String, face: Vector2) -> void:
	if is_instance_valid(_loco) and _loco.has_method("tick"):
		_loco.tick(delta, vel, state, face, _hopping)


func _refresh_visuals() -> void:
	var vis := "grabbing" if _grab_left > 0.0 else cstate
	if is_instance_valid(_loco) and _loco.has_method("tick"):
		_loco.tick(get_physics_process_delta_time(), velocity, vis, facing, _hopping)
	if is_instance_valid(_loco):
		# 3/4: south (higher y) is nearer; fly/hop sits off the floor.
		var depth := clampf(position.y / maxf(_arena.y, 1.0), 0.0, 1.0)
		var ds := lerpf(0.90, 1.12, depth)
		_loco.scale = Vector2(ds, ds)
		_loco.position.y = -12.0 if can_fly else 0.0
	var hp_ratio := 0.0 if hp_max <= 0.0 else clampf(hp / hp_max, 0.0, 1.0)
	var mp_ratio := 0.0 if mp_max <= 0.0 else clampf(mp / mp_max, 0.0, 1.0)
	if _hp_fill:
		_hp_fill.size.x = 32.0 * hp_ratio
	if _mp_fill:
		_mp_fill.size.x = 32.0 * mp_ratio
	modulate = Color(1, 1, 1, 1)
	if in_shell:
		modulate = Color(0.52, 0.44, 0.36)
	elif show_shield:
		modulate = Color(1.0, 0.45, 0.18)
	elif cstate == "stunned":
		modulate = Color(1.0, 0.7, 0.7)
	elif cstate == "resting":
		modulate = Color(0.8, 0.9, 1.0)
	elif cstate == "dead":
		modulate = Color(0.6, 0.6, 0.65, 0.9)
