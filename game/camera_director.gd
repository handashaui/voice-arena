class_name CameraDirector
extends Node

## Tutorial camera recipes. Does not follow a creature.
## Anchor is FIXED_TOP_LEFT so zoom 1 / pos (0,0) is the full 1280x720 arena.

const ARENA := Vector2(1280, 720)
const POCKET_ZOOM := 2.1
const PULL_SECS := 1.4
const POCKET_BIAS := Vector2(0, 22)

signal settled(recipe: String)

var cam: Camera2D
var recipe := "full_arena"
var _tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func bind(p_cam: Camera2D) -> void:
	cam = p_cam
	if cam == null:
		return
	cam.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	cam.ignore_rotation = true
	cam.enabled = true


func pocket_pos() -> Vector2:
	var vis := ARENA / POCKET_ZOOM
	var pit: Vector2 = ValleyMap.MARKERS["pocket"] + POCKET_BIAS
	var pos := pit - vis * 0.5
	pos.x = clampf(pos.x, 0.0, ARENA.x - vis.x)
	pos.y = clampf(pos.y, 0.0, ARENA.y - vis.y)
	return Vector2(roundf(pos.x), roundf(pos.y))


func play(name: String) -> void:
	var n := name.strip_edges()
	if n == "desk":
		n = "full_arena"
	if n == "":
		n = "full_arena"
	var target := _target(n)
	recipe = n
	if cam == null:
		_settle()
		return
	if _tween:
		_tween.kill()
		_tween = null
	var dur: float = float(target["dur"])
	var z: float = float(target["zoom"])
	var pos: Vector2 = target["pos"]
	if dur <= 0.001:
		cam.zoom = Vector2(z, z)
		cam.position = pos
		_settle()
		return
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.set_parallel(true)
	_tween.set_trans(Tween.TRANS_QUAD)
	_tween.set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(cam, "zoom", Vector2(z, z), dur)
	_tween.tween_property(cam, "position", pos, dur)
	_tween.chain().tween_callback(_settle)


func view_rect() -> Rect2:
	if cam == null:
		return Rect2(Vector2.ZERO, ARENA)
	var z: float = maxf(cam.zoom.x, 0.001)
	return Rect2(cam.position, ARENA / z)


func sees(p: Vector2, pad: float = 8.0) -> bool:
	return view_rect().grow(pad).has_point(p)


func export_name() -> String:
	return recipe


func export_pos() -> Array:
	if cam == null:
		return [0.0, 0.0]
	return [cam.position.x, cam.position.y]


func export_zoom() -> float:
	if cam == null:
		return 1.0
	return cam.zoom.x


func _target(name: String) -> Dictionary:
	match name:
		"pocket_tight":
			return {"zoom": POCKET_ZOOM, "pos": pocket_pos(), "dur": 0.0}
		"pull_out":
			return {"zoom": 1.0, "pos": Vector2.ZERO, "dur": PULL_SECS}
		"push_in":
			return {"zoom": POCKET_ZOOM, "pos": pocket_pos(), "dur": PULL_SECS}
		_:
			return {"zoom": 1.0, "pos": Vector2.ZERO, "dur": 0.0}


func _settle() -> void:
	_tween = null
	if recipe == "pull_out":
		recipe = "full_arena"
	elif recipe == "push_in":
		recipe = "pocket_tight"
	settled.emit(recipe)
