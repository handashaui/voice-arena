class_name ValleyTrainer
extends Creature

## On-screen tutorial puppet. Walks beats. Not e1. Not a va-bus verb.

const SPEED := 160.0
const OUTSIDE := Vector2(360, 400)
const NEAR_POCKET := Vector2(348, 400)
const PARK := Vector2(1240, 680)

const COL_OUT := Color(0.07, 0.05, 0.06, 1)
const COL_HAIR := Color(0.16, 0.10, 0.12, 1)
const COL_SKIN := Color(0.91, 0.74, 0.58, 1)
const COL_CLOAK := Color(0.20, 0.42, 0.50, 1)
const COL_DARK := Color(0.12, 0.28, 0.34, 1)
const COL_LIGHT := Color(0.34, 0.56, 0.60, 1)
const COL_GOLD := Color(0.82, 0.62, 0.28, 1)
const COL_STAFF := Color(0.42, 0.28, 0.16, 1)
const COL_GEM := Color(0.42, 0.82, 0.88, 1)
const COL_BOOT := Color(0.22, 0.15, 0.12, 1)


func make_textures() -> Dictionary:
	return {
		"idle": [_paint("idle", 0), _paint("idle", 1)],
		"walk": [_paint("walk", 0), _paint("walk", 1), _paint("walk", 2), _paint("walk", 3)],
		"charging": [_paint("idle", 0)],
		"casting": [_paint("idle", 0)],
		"dead": [_paint("idle", 0)],
	}


func become_puppet() -> void:
	eid = "trainer"
	team = -1
	native_speed = SPEED
	move_speed = SPEED
	can_jump = false
	can_fly = false
	ignore_hits = true
	persona = ""
	learned = []
	collision_layer = 0
	collision_mask = LAYER_WALL
	if is_in_group("creature"):
		remove_from_group("creature")
	set_display_name("")
	set_bars_visible(false)
	if _name_label:
		_name_label.visible = false
		_name_label.text = ""
	if _bars:
		_bars.visible = false


static func _paint(kind: String, frame: int) -> Texture2D:
	var img := Image.create(24, 32, false, Image.FORMAT_RGBA8)
	var bob := 0
	var leg := 0
	var sway := 0
	if kind == "idle":
		bob = frame % 2
	else:
		match frame % 4:
			0:
				leg = -1
				sway = 1
			1:
				leg = 0
				sway = 0
			2:
				leg = 1
				sway = -1
			_:
				leg = 0
				sway = 0
	var hy := 1 + bob
	var cx := 11 + sway
	# Staff behind the body (native-right, gem at the top)
	var sx := cx + 8
	_fill(img, sx, hy + 1, 2, 24, COL_STAFF)
	_fill(img, sx - 1, hy, 4, 4, COL_GEM)
	_dot(img, sx, hy + 1, COL_LIGHT)
	_dot(img, sx + 1, hy + 1, COL_LIGHT)
	# Head
	_fill(img, cx - 3, hy + 1, 8, 8, COL_OUT)
	_fill(img, cx - 2, hy, 6, 1, COL_HAIR)
	_fill(img, cx - 2, hy + 2, 6, 6, COL_SKIN)
	_fill(img, cx - 3, hy + 1, 8, 3, COL_HAIR)
	_dot(img, cx - 1, hy + 4, COL_OUT)
	_dot(img, cx + 2, hy + 4, COL_OUT)
	_fill(img, cx, hy + 6, 2, 1, COL_OUT)
	# Cloak
	var cy := hy + 9
	_fill(img, cx - 5, cy, 12, 2, COL_OUT)
	_fill(img, cx - 4, cy + 1, 10, 12, COL_CLOAK)
	_fill(img, cx - 5, cy + 4, 12, 9, COL_CLOAK)
	_fill(img, cx - 3, cy + 2, 7, 4, COL_LIGHT)
	_fill(img, cx - 5, cy + 8, 12, 2, COL_GOLD)
	_fill(img, cx - 2, cy + 10, 3, 3, COL_DARK)
	# 1px cloak hem outline
	_fill(img, cx - 5, cy + 13, 12, 1, COL_OUT)
	# Legs
	var fy := cy + 14
	_fill(img, cx - 3 + leg, fy, 3, 5, COL_BOOT)
	_fill(img, cx + 1 - leg, fy, 3, 5, COL_BOOT)
	_fill(img, cx - 3 + leg, fy + 4, 3, 2, COL_OUT)
	_fill(img, cx + 1 - leg, fy + 4, 3, 2, COL_OUT)
	var tex := ImageTexture.create_from_image(img)
	return tex


static func _fill(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	var iw := img.get_width()
	var ih := img.get_height()
	for yy in range(y, y + h):
		if yy < 0 or yy >= ih:
			continue
		for xx in range(x, x + w):
			if xx < 0 or xx >= iw:
				continue
			img.set_pixel(xx, yy, c)


static func _dot(img: Image, x: int, y: int, c: Color) -> void:
	_fill(img, x, y, 1, 1, c)
