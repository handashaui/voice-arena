class_name Locomotion
extends Node2D

## Presentation-only. Does not change collision, facing intent, or va-bus state.

const MOVE_EPS := 18.0
const WALK_HZ_AT_DEFAULT := 2.4
const WALK_REF_SPEED := 200.0
const IDLE_BREATH_HZ := 0.65
const ANTICIPATE_SECS := 0.09
const SETTLE_SECS := 0.12
const BOB_PX := 3.5
const SHADOW_Y := 15.0

var clip := "idle"
var frame_index := 0

var _sprite: Sprite2D
var _shadow: Sprite2D
var _dust: CPUParticles2D
var _clips: Dictionary = {}
var _chroma: ShaderMaterial
var _native_right := true
var _body_px := 38.0
var _gait := 0.0
var _breath := 0.0
var _anticipate := 0.0
var _settle := 0.0
var _was_moving := false
var _base_scale := Vector2.ONE
var _flip := false
var _lift := 0.0
var _ready_ok := false
var _ember: CPUParticles2D


func configure(chroma: ShaderMaterial, native_right: bool, body_px: float) -> void:
	_chroma = chroma
	_native_right = native_right
	_body_px = body_px
	if is_instance_valid(_shadow):
		_shadow.position = Vector2(0.0, _foot_y())


func set_clips(p_tex: Dictionary) -> void:
	_clips.clear()
	for k in p_tex.keys():
		var v = p_tex[k]
		if v is Array:
			var arr: Array = []
			for item in v:
				if item is Texture2D:
					arr.append(item)
			_clips[str(k)] = arr
		elif v is Texture2D:
			_clips[str(k)] = [v]
	if _ready_ok:
		_apply_current_frame()


func has_visible_shadow() -> bool:
	return is_instance_valid(_shadow) and _shadow.visible and _shadow.modulate.a > 0.05


func current_clip() -> String:
	return clip


func current_frame() -> int:
	return frame_index


func halt() -> void:
	clip = "idle"
	_was_moving = false
	_gait = 0.0
	_anticipate = 0.0
	_settle = SETTLE_SECS
	if _ready_ok:
		_apply_current_frame()


func _ready() -> void:
	_shadow = Sprite2D.new()
	_shadow.texture = _make_shadow_tex()
	_shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shadow.centered = true
	_shadow.position = Vector2(0.0, _foot_y())
	_shadow.z_index = -1
	add_child(_shadow)

	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.centered = true
	if _chroma:
		_sprite.material = _chroma
	add_child(_sprite)

	var dust_img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	dust_img.fill(Color(0.78, 0.68, 0.48, 1))
	_dust = CPUParticles2D.new()
	_dust.texture = ImageTexture.create_from_image(dust_img)
	_dust.emitting = false
	_dust.one_shot = true
	_dust.explosiveness = 0.95
	_dust.amount = 6
	_dust.lifetime = 0.28
	_dust.direction = Vector2(0, -1)
	_dust.spread = 80.0
	_dust.initial_velocity_min = 16.0
	_dust.initial_velocity_max = 46.0
	_dust.gravity = Vector2(0, 220)
	_dust.scale_amount_min = 1.0
	_dust.scale_amount_max = 2.0
	_dust.color = Color(0.7, 0.6, 0.45, 0.85)
	_dust.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_dust.position = Vector2(0.0, _foot_y() - 2.0)
	_dust.z_index = 1
	add_child(_dust)
	_ember = PixelVfx.ember_trail(self)
	_ember.emitting = false

	_ready_ok = true
	clip = "idle"
	_apply_current_frame()
	_update_deform(false, "idle", 0.0)


func tick(delta: float, velocity: Vector2, cstate: String, facing: Vector2, hopping: bool = false) -> void:
	if not _ready_ok:
		return
	var spd := velocity.length()
	var airborne := hopping or velocity.y < -40.0
	var walking := (cstate == "moving" or spd > MOVE_EPS) and cstate != "dead" and cstate != "charging" and cstate != "resting" and cstate != "stunned" and not airborne
	var want := _clip_for(cstate, walking)
	if want != clip:
		if want == "walk" and not _was_moving:
			_anticipate = ANTICIPATE_SECS
		if clip == "walk" and want != "walk" and cstate != "dead":
			_settle = SETTLE_SECS
		if want == "grab":
			_gait = 0.0
		clip = want
		frame_index = 0
	_was_moving = walking

	_anticipate = maxf(0.0, _anticipate - delta)
	_settle = maxf(0.0, _settle - delta)

	var prev_gait := _gait
	if walking:
		var ratio := 0.7 if spd < MOVE_EPS else clampf(spd / WALK_REF_SPEED, 0.45, 1.8)
		var hz := WALK_HZ_AT_DEFAULT * ratio
		_gait = fmod(_gait + hz * delta, 1.0)
		if (prev_gait > 0.45 and _gait < 0.15) or (prev_gait < 0.5 and _gait >= 0.5):
			_puff()
		_breath = fmod(_breath + delta * 0.4, 1.0)
	else:
		var bhz := IDLE_BREATH_HZ
		if cstate == "resting":
			bhz = 0.4
		elif cstate == "charging":
			bhz = 1.4
		_breath = fmod(_breath + bhz * delta, 1.0)
		_gait = fmod(_gait + delta * 0.08, 1.0)

	_flip = (facing.x < 0.0) == _native_right
	if is_instance_valid(_sprite):
		_sprite.flip_h = _flip
	_advance_frame(cstate, delta)
	_update_deform(walking, cstate, spd, hopping or velocity.y < -40.0)


func _clip_for(cstate: String, walking: bool) -> String:
	match cstate:
		"dead":
			return _first_existing(["dead", "idle"])
		"charging":
			return _first_existing(["charging", "idle"])
		"casting":
			return _first_existing(["casting", "idle"])
		"grabbing":
			return _first_existing(["grab", "casting", "idle"])
		"stunned":
			return _first_existing(["idle"])
		"resting":
			return _first_existing(["idle"])
		_:
			if walking:
				return _first_existing(["walk", "idle"])
			return _first_existing(["idle"])


func _first_existing(keys: Array) -> String:
	for k in keys:
		var arr = _clips.get(k, [])
		if arr is Array and arr.size() > 0:
			return str(k)
	return "idle"


func _advance_frame(cstate: String, delta: float = 0.016) -> void:
	var frames = _clips.get(clip, [])
	if not (frames is Array) or frames.size() == 0:
		return
	var n: int = frames.size()
	if clip == "walk":
		frame_index = int(floor(_gait * float(n))) % n
	elif clip == "idle":
		frame_index = int(floor(_breath * float(n))) % n
	elif clip == "grab":
		_gait = minf(1.0, _gait + delta / 0.55)
		if n <= 1:
			frame_index = 0
		else:
			frame_index = clampi(int(floor(_gait * float(n) - 0.0001)), 0, n - 1)
	elif cstate == "charging" and n > 1:
		frame_index = int(floor(_breath * float(n))) % n
	else:
		frame_index = 0
	_apply_tex(frames[frame_index])


func _apply_current_frame() -> void:
	var frames = _clips.get(clip, _clips.get("idle", []))
	if frames is Array and frames.size() > 0:
		frame_index = clampi(frame_index, 0, frames.size() - 1)
		_apply_tex(frames[frame_index])


func _apply_tex(tex: Texture2D) -> void:
	if _sprite == null or tex == null:
		return
	_sprite.texture = tex
	var h := float(tex.get_height())
	if h > 0.0:
		var s := _body_px / h
		_base_scale = Vector2(s, s)


func _update_deform(walking: bool, cstate: String, _spd: float, hopping: bool = false) -> void:
	_lift = 0.0
	var squash_x := 1.0
	var squash_y := 1.0
	var bob := 0.0
	var lean := 0.0
	if hopping:
		_lift = 1.0
		bob = -10.0
		squash_y = 1.12
		squash_x = 0.92
	elif cstate == "dead":
		squash_y = 0.88
		squash_x = 1.08
		bob = 3.0
		_lift = 0.0
	elif cstate == "stunned":
		_lift = 0.55
		bob = -4.0
		squash_y = 1.06
		squash_x = 0.94
	elif walking:
		_lift = abs(sin(_gait * TAU))
		bob = -_lift * BOB_PX
		var contact := 1.0 - _lift
		squash_y = 1.0 - 0.09 * contact
		squash_x = 1.0 + 0.06 * contact
		lean = -0.08 if _flip else 0.08
	else:
		var br := sin(_breath * TAU)
		bob = -br * 1.15
		squash_y = 1.0 + br * 0.035
		squash_x = 1.0 - br * 0.025
		_lift = 0.08 + br * 0.04
		if cstate == "charging":
			var p := 0.04 * sin(_breath * TAU * 2.0)
			squash_x += p
			squash_y += p
		elif cstate == "casting":
			squash_x += 0.06
			squash_y += 0.04
			bob -= 1.0
	if _anticipate > 0.0:
		var t := _anticipate / ANTICIPATE_SECS
		squash_y *= 1.0 - 0.18 * t
		squash_x *= 1.0 + 0.14 * t
		bob += 2.0 * t
	if _settle > 0.0:
		var t := _settle / SETTLE_SECS
		squash_y *= 1.0 - 0.12 * t
		squash_x *= 1.0 + 0.08 * t
		bob += 1.6 * t
	if _sprite:
		_sprite.scale = Vector2(_base_scale.x * squash_x, _base_scale.y * squash_y)
		_sprite.position = Vector2(0.0, bob)
		_sprite.rotation = lean
	if _shadow:
		var air := clampf(_lift, 0.0, 1.0)
		var ss := 1.0 - 0.35 * air
		_shadow.scale = Vector2(1.15 * ss, 0.42 * ss)
		_shadow.modulate = Color(0.03, 0.03, 0.05, 0.28 + 0.22 * (1.0 - air))
		_shadow.visible = true
		if cstate == "dead":
			_shadow.modulate.a *= 0.45
			_shadow.scale *= 1.15


func _foot_y() -> float:
	if _body_px <= 0.0:
		return SHADOW_Y
	return _body_px * 0.40


func puff() -> void:
	_puff()


func set_fire_trail(on: bool) -> void:
	if not is_instance_valid(_ember):
		_ember = PixelVfx.ember_trail(self)
	_ember.emitting = on
	if on:
		_ember.restart()


func _puff() -> void:
	if not is_instance_valid(_dust):
		return
	_dust.position = Vector2(6.0 if _flip else -6.0, _foot_y() - 2.0)
	_dust.restart()


func _make_shadow_tex() -> Texture2D:
	var w := 24
	var h := 10
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cx := (w - 1) * 0.5
	var cy := (h - 1) * 0.5
	for y in h:
		for x in w:
			var nx := (x - cx) / (w * 0.48)
			var ny := (y - cy) / (h * 0.48)
			var d := nx * nx + ny * ny
			if d <= 1.0:
				var a := 1.0 if d < 0.72 else 0.55
				img.set_pixel(x, y, Color(0.02, 0.02, 0.04, a))
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)
