extends SceneTree

## Headless proof that locomotion swaps to a move clip when velocity / move intent is set.
const CreatureScript := preload("res://creature.gd")

var _c
var _done := false


func _initialize() -> void:
	var host := Node2D.new()
	root.add_child(host)
	var idle := _blob(Color(0.95, 0.55, 0.22), 48)
	var walk0 := _blob(Color(0.9, 0.4, 0.15), 48)
	var walk1 := _blob(Color(0.85, 0.32, 0.12), 48)
	var charge := _blob(Color(1.0, 0.45, 0.15), 48)
	var cast := _blob(Color(1.0, 0.6, 0.2), 48)
	var dead := _blob(Color(0.5, 0.35, 0.25), 48)
	var grab0 := _blob(Color(0.95, 0.5, 0.18), 48)
	var grab1 := _blob(Color(0.9, 0.42, 0.14), 48)
	var tex := {
		"idle": [idle],
		"walk": [walk0, walk1],
		"charging": [charge],
		"casting": [cast],
		"grab": [grab0, grab1],
		"dead": [dead],
	}
	_c = CreatureScript.new()
	_c.setup("c1", 0, Vector2(200, 360), Vector2.RIGHT, tex, true, Vector2(1280, 720), null)
	host.add_child(_c)


func _process(_dt: float) -> bool:
	if not _done:
		_done = true
		quit(_run())
	return true


func _run() -> int:
	var fails: PackedStringArray = []
	var c = _c
	if str(c.locomotion_clip()) != "idle":
		fails.append("idle clip at rest, got '%s'" % c.locomotion_clip())
	if not c.locomotion_has_shadow():
		fails.append("shadow missing at rest")

	c.apply_move_dir(Vector2.RIGHT, 400.0)
	if str(c.locomotion_clip()) != "walk":
		fails.append("walk clip after move, got '%s'" % c.locomotion_clip())
	if c.is_hopping():
		fails.append("right burst should not hop")

	var seen := {}
	for i in 40:
		c.tick_locomotion(0.016, Vector2(400, 0), "moving", Vector2.RIGHT)
		seen[c.locomotion_frame()] = true
	if seen.size() < 2:
		fails.append("walk frame did not advance, frames=%s" % str(seen.keys()))

	c.apply_stop()
	if str(c.locomotion_clip()) != "idle":
		fails.append("idle clip after stop, got '%s'" % c.locomotion_clip())

	c.apply_charge(true)
	if str(c.locomotion_clip()) != "charging":
		fails.append("charging clip, got '%s'" % c.locomotion_clip())

	c.apply_charge(false)
	c.begin_cast()
	if str(c.locomotion_clip()) != "casting":
		fails.append("casting clip, got '%s'" % c.locomotion_clip())

	c.apply_stop()
	c.play_grab()
	if str(c.locomotion_clip()) != "grab":
		fails.append("grab clip, got '%s'" % c.locomotion_clip())

	c.apply_stop()
	c.can_jump = true
	c.apply_move_dir(Vector2(0, -1), 320.0)
	if not c.is_hopping():
		fails.append("up move on jumper should hop, not run to the ceiling")

	if fails.is_empty():
		print("LOCOMOTION_TEST_OK")
		return 0
	for f in fails:
		print("LOCOMOTION_TEST_FAIL: %s" % f)
	return 1


func _blob(color: Color, size: int) -> Texture2D:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)
