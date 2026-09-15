class_name ValleyMap
extends Node2D

## 1280x720 dry-dirt valley. Floor is tiled dirt. Props are lookbook parts
## stamped as named nodes (chroma-keyed PNG, no full-map illustration).
const ARENA := Vector2(1280, 720)
const PART_DIR := "res://assets/map"
const MARKERS := {
	"pocket": Vector2(220, 400),
	"yard": Vector2(520, 400),
	"nest": Vector2(980, 360),
	"nest_rock": Vector2(1060, 430),
	"lowland": Vector2(480, 600),
	"boulder_zone": Vector2(1120, 500),
	"rim": Vector2(640, 48),
}
# Four pocket walls. N/S span the full outer width, W/E the full outer height,
# so every corner is an 18x18 overlap. No walk-out gap.
# Collision stays the 18 px cap; visuals are the lookbook wall part.
const WALL_CAP_PX := 18.0
const WALL_FACE_S := 48.0
const WALL_FACE_N := 10.0
const WALL_FACE_END := 48.0
const WALL_SIDE_PX := 12.0
const POCKET_WALLS := [
	{"id": "pocket-wall-n", "pos": Vector2(220, 326), "size": Vector2(176, 18)},
	{"id": "pocket-wall-s", "pos": Vector2(220, 474), "size": Vector2(176, 18)},
	{"id": "pocket-wall-w", "pos": Vector2(141, 400), "size": Vector2(18, 166)},
	{"id": "pocket-wall-e", "pos": Vector2(299, 400), "size": Vector2(18, 166)},
]
const COMBAT_SPAN := Vector2(220, 200)

const DIRT := Color(0.62, 0.48, 0.32, 1)
const RIM := Color(0.33, 0.23, 0.15, 1)
const POCKET := Color(0.44, 0.32, 0.21, 1)
const YARD := Color(0.58, 0.44, 0.29, 1)
const LOW := Color(0.38, 0.29, 0.20, 1)
const ZONE := Color(0.70, 0.56, 0.38, 1)

static var _tex_cache := {}

var _nest: Node2D
var _nest_rock: Node2D
var _swamp_basin: Node2D
var _boulder_pad: Node2D
var _scorch_root: Node2D
var _lowlands: Array = []
var _stamps: Dictionary = {}


static func combat_wall_specs(center: Vector2) -> Array:
	var cap := WALL_CAP_PX
	var span_x := COMBAT_SPAN.x
	var span_y := COMBAT_SPAN.y
	var cx := clampf(center.x, span_x * 0.5 + 16.0, ARENA.x - span_x * 0.5 - 16.0)
	var cy := clampf(center.y, span_y * 0.5 + 16.0, ARENA.y - span_y * 0.5 - 16.0)
	var c := Vector2(cx, cy)
	return [
		{"id": "combat-wall-n", "pos": c + Vector2(0.0, -span_y * 0.5), "size": Vector2(span_x, cap)},
		{"id": "combat-wall-s", "pos": c + Vector2(0.0, span_y * 0.5), "size": Vector2(span_x, cap)},
		{"id": "combat-wall-e", "pos": c + Vector2(span_x * 0.5, 0.0), "size": Vector2(cap, span_y)},
		{"id": "combat-wall-w", "pos": c + Vector2(-span_x * 0.5, 0.0), "size": Vector2(cap, span_y)},
	]


static func part_tex(stem: String) -> Texture2D:
	var key := stem.strip_edges()
	if key == "":
		return null
	if _tex_cache.has(key):
		return _tex_cache[key]
	var res_path := "%s/%s.png" % [PART_DIR, key]
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D
	if tex == null:
		var img := Image.new()
		var abs_path := ProjectSettings.globalize_path(res_path)
		if img.load(abs_path) == OK:
			tex = ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


static func wall_tex_stem(state: String) -> String:
	match str(state):
		"melted":
			return "wall-fire-melted"
		"gap":
			return "wall-dash-gap"
		"smashed":
			return "wall-turtle-smashed"
		_:
			return "wall"


static func attach_stamp(n: Node2D, spec: Dictionary) -> Sprite2D:
	if n == null:
		return null
	var spr := n.get_node_or_null("Stamp") as Sprite2D
	if spr == null:
		spr = Sprite2D.new()
		spr.name = "Stamp"
		n.add_child(spr)
	spr.centered = true
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var stem := str(spec.get("tex", "wall"))
	var tex := part_tex(stem)
	spr.texture = tex
	var display: Vector2 = spec.get("display", Vector2(128, 80))
	if tex:
		var sz := tex.get_size()
		if sz.x > 1.0 and sz.y > 1.0:
			spr.scale = Vector2(display.x / sz.x, display.y / sz.y)
		else:
			spr.scale = Vector2.ONE
	else:
		spr.scale = Vector2.ONE
	spr.rotation_degrees = float(spec.get("rot", 0.0))
	spr.flip_h = bool(spec.get("flip_h", false))
	spr.position = spec.get("offset", Vector2.ZERO)
	spr.z_index = 0
	spr.set_meta("rest_scale", spr.scale)
	spr.set_meta("tex_stem", stem)
	return spr


static func attach_wall_stamp(n: Node2D, side: String) -> Sprite2D:
	var spec := _wall_stamp_spec(side)
	return attach_stamp(n, spec)


static func _wall_stamp_spec(side: String) -> Dictionary:
	match side:
		"n":
			return {
				"tex": "wall",
				"display": Vector2(200, 78),
				"rot": 0.0,
				"flip_h": false,
				"offset": Vector2(0, -8),
			}
		"e":
			return {
				"tex": "wall",
				"display": Vector2(200, 86),
				"rot": 90.0,
				"flip_h": false,
				"offset": Vector2(10, 10),
			}
		"w":
			return {
				"tex": "wall",
				"display": Vector2(200, 86),
				"rot": -90.0,
				"flip_h": true,
				"offset": Vector2(-10, 10),
			}
		_:
			return {
				"tex": "wall",
				"display": Vector2(214, 96),
				"rot": 0.0,
				"flip_h": false,
				"offset": Vector2(0, 20),
			}


static func apply_stamp_tex(n: Node2D, stem: String) -> void:
	if n == null:
		return
	var spr := n.get_node_or_null("Stamp") as Sprite2D
	if spr == null:
		return
	var tex := part_tex(stem)
	if tex:
		spr.texture = tex
		spr.set_meta("tex_stem", stem)


func _ready() -> void:
	_build()


func export_markers() -> Dictionary:
	var out := {}
	for id in MARKERS:
		var p: Vector2 = MARKERS[id]
		out[id] = [p.x, p.y]
	return out


func piece(id: String) -> Node2D:
	match id:
		"nest":
			return _nest
		"nest_rock":
			return _nest_rock
		"swamp", "swamp_basin", "lowland":
			return _swamp_basin
		"boulder", "boulder_zone", "boulder_pad":
			return _boulder_pad
	if _stamps.has(id):
		return _stamps[id]
	return get_node_or_null(id) as Node2D


func stamp_node(id: String) -> Node2D:
	if _stamps.has(id):
		return _stamps[id]
	return get_node_or_null(id) as Node2D


func object_specs() -> Array:
	var out: Array = []
	for spec in POCKET_WALLS:
		var side := "s"
		var oid := str(spec["id"])
		if oid.ends_with("-n"):
			side = "n"
		elif oid.ends_with("-e"):
			side = "e"
		elif oid.ends_with("-w"):
			side = "w"
		out.append({
			"id": oid,
			"kind": "earth_wall",
			"role": "earth_wall",
			"pos": spec["pos"],
			"size": spec["size"],
			"radius": maxf(float(spec["size"].x), float(spec["size"].y)) * 0.5,
			"state": "intact",
			"blocking": true,
			"tex": "wall",
			"side": side,
		})
	out.append_array(_prop_specs())
	return out


func soften_basin() -> void:
	for n in _lowlands:
		apply_stamp_tex(n, "lowland-swamp-wet")
	if _swamp_basin:
		apply_stamp_tex(_swamp_basin, "lowland-swamp-wet")


func dry_basin() -> void:
	for n in _lowlands:
		apply_stamp_tex(n, "lowland")
	if _swamp_basin:
		apply_stamp_tex(_swamp_basin, "lowland")


func smash_pad() -> void:
	if _boulder_pad:
		apply_stamp_tex(_boulder_pad, "boulder-pad-impact")
		PixelVfx.smash_bricks(self, _boulder_pad)


func smash_rock() -> void:
	if _nest_rock:
		apply_stamp_tex(_nest_rock, "nest-rock-turtle-smashed")
		PixelVfx.smash_bricks(self, _nest_rock)


func scorch_line(a: Vector2, b: Vector2, width: float = 12.0) -> void:
	if _scorch_root == null:
		return
	PixelVfx.scorch_ground(_scorch_root, a, b, width)


func _prop_specs() -> Array:
	var specs: Array = [
		{
			"id": "nest",
			"kind": "nest",
			"role": "nest",
			"pos": MARKERS["nest"],
			"radius": 56.0,
			"size": Vector2(168, 72),
			"state": "idle",
			"blocking": false,
			"tex": "nest",
			"display": Vector2(188, 96),
			"rot": 0.0,
			"z_bias": -24,
		},
		{
			"id": "nest_rock",
			"kind": "nest_rock",
			"role": "nest_rock",
			"pos": MARKERS["nest_rock"],
			"radius": 48.0,
			"size": Vector2(140, 52),
			"state": "idle",
			"blocking": false,
			"tex": "nest-rock",
			"display": Vector2(152, 58),
			"rot": -18.0,
			"z_bias": 4,
		},
		{
			"id": "boulder_zone",
			"kind": "boulder",
			"role": "boulder",
			"pos": MARKERS["boulder_zone"],
			"radius": 72.0,
			"size": Vector2(140, 64),
			"state": "idle",
			"blocking": false,
			"tex": "boulder-pad",
			"display": Vector2(148, 64),
			"rot": 8.0,
			"z_bias": -18,
		},
	]
	var li := 1
	for row in _lowland_rows():
		specs.append({
			"id": "lowland-%d" % li,
			"kind": "lowland",
			"role": "lowland",
			"pos": row["pos"],
			"radius": 40.0,
			"size": Vector2(120, 56),
			"state": "idle",
			"blocking": false,
			"tex": "lowland",
			"display": row.get("display", Vector2(128, 68)),
			"rot": float(row.get("rot", 0.0)),
			"flip_h": bool(row.get("flip_h", false)),
			"z_bias": -28,
		})
		li += 1
	var ri := 1
	for row in _rim_rows():
		specs.append({
			"id": "rim-%d" % ri,
			"kind": "rim",
			"role": "rim",
			"pos": row["pos"],
			"radius": 48.0,
			"size": Vector2(110, 70),
			"state": "idle",
			"blocking": false,
			"tex": "rim",
			"display": row.get("display", Vector2(150, 110)),
			"rot": float(row.get("rot", 0.0)),
			"flip_h": bool(row.get("flip_h", false)),
			"z_bias": 2,
		})
		ri += 1
	return specs


func _lowland_rows() -> Array:
	# Many walkable cracked patches across the lower and mid valley. Not one pit.
	# Keep the yard center (520, 400) and the pocket cell empty of extra walls.
	return [
		{"pos": Vector2(170, 620), "display": Vector2(150, 78), "rot": -8.0},
		{"pos": Vector2(320, 655), "display": Vector2(136, 70), "rot": 12.0, "flip_h": true},
		{"pos": Vector2(480, 600), "display": Vector2(154, 80), "rot": 4.0},
		{"pos": Vector2(640, 638), "display": Vector2(142, 72), "rot": -14.0},
		{"pos": Vector2(800, 612), "display": Vector2(130, 66), "rot": 10.0, "flip_h": true},
		{"pos": Vector2(220, 555), "display": Vector2(120, 62), "rot": 16.0},
		{"pos": Vector2(400, 575), "display": Vector2(128, 64), "rot": -6.0},
		{"pos": Vector2(560, 548), "display": Vector2(118, 60), "rot": 8.0},
		{"pos": Vector2(720, 568), "display": Vector2(134, 68), "rot": -11.0, "flip_h": true},
		{"pos": Vector2(900, 586), "display": Vector2(122, 64), "rot": 5.0},
		{"pos": Vector2(500, 250), "display": Vector2(140, 72), "rot": -10.0},
		{"pos": Vector2(660, 268), "display": Vector2(128, 66), "rot": 14.0, "flip_h": true},
		{"pos": Vector2(780, 238), "display": Vector2(116, 60), "rot": -4.0},
		{"pos": Vector2(360, 280), "display": Vector2(110, 56), "rot": 9.0},
	]


func _rim_rows() -> Array:
	return [
		{"pos": Vector2(160, 46), "display": Vector2(170, 118), "rot": -6.0},
		{"pos": Vector2(430, 34), "display": Vector2(180, 124), "rot": 4.0, "flip_h": true},
		{"pos": Vector2(740, 40), "display": Vector2(168, 116), "rot": -8.0},
		{"pos": Vector2(1040, 50), "display": Vector2(176, 122), "rot": 6.0},
		{"pos": Vector2(1224, 170), "display": Vector2(150, 120), "rot": 18.0},
		{"pos": Vector2(1234, 390), "display": Vector2(148, 124), "rot": 8.0, "flip_h": true},
		{"pos": Vector2(1216, 610), "display": Vector2(154, 118), "rot": -12.0},
		{"pos": Vector2(54, 160), "display": Vector2(150, 118), "rot": -16.0, "flip_h": true},
		{"pos": Vector2(44, 390), "display": Vector2(146, 122), "rot": 10.0},
		{"pos": Vector2(62, 630), "display": Vector2(152, 116), "rot": -8.0, "flip_h": true},
		{"pos": Vector2(200, 692), "display": Vector2(160, 100), "rot": 14.0},
		{"pos": Vector2(640, 702), "display": Vector2(170, 96), "rot": -4.0, "flip_h": true},
		{"pos": Vector2(1080, 688), "display": Vector2(164, 102), "rot": 8.0},
	]


func _build() -> void:
	var floor := Sprite2D.new()
	floor.name = "Floor"
	floor.centered = false
	floor.position = Vector2.ZERO
	floor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	floor.texture = ImageTexture.create_from_image(_paint_floor())
	floor.z_as_relative = false
	floor.z_index = -8
	add_child(floor)
	_scorch_root = Node2D.new()
	_scorch_root.name = "Scorch"
	_scorch_root.z_as_relative = false
	_scorch_root.z_index = -6
	add_child(_scorch_root)
	_lowlands.clear()
	_stamps.clear()
	for spec in object_specs():
		var n := _make_stamp_node(spec)
		_stamps[str(spec["id"])] = n
		match str(spec.get("kind", "")):
			"nest":
				_nest = n
			"nest_rock":
				_nest_rock = n
			"boulder":
				_boulder_pad = n
			"lowland":
				_lowlands.append(n)
				if _swamp_basin == null:
					_swamp_basin = n
				if str(spec["id"]) == "lowland-3":
					_swamp_basin = n
	for id in MARKERS:
		if _stamps.has(id):
			continue
		var marker := Node2D.new()
		marker.name = str(id)
		marker.position = MARKERS[id]
		add_child(marker)


func _make_stamp_node(spec: Dictionary) -> Node2D:
	var n := Node2D.new()
	n.name = str(spec["id"])
	n.position = PixelVfx.snap(spec["pos"])
	n.z_as_relative = false
	n.z_index = int(spec["pos"].y) + int(spec.get("z_bias", 0))
	n.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if str(spec.get("kind", "")) == "earth_wall":
		attach_wall_stamp(n, str(spec.get("side", "s")))
	else:
		attach_stamp(n, spec)
	add_child(n)
	return n


func _paint_floor() -> Image:
	var img := Image.create(int(ARENA.x), int(ARENA.y), false, Image.FORMAT_RGBA8)
	var pal := {
		0: PixelVfx.dirt_tile(16, 0, DIRT),
		1: PixelVfx.dirt_tile(16, 1, RIM),
		2: PixelVfx.dirt_tile(16, 2, POCKET),
		3: PixelVfx.dirt_tile(16, 3, YARD),
		4: PixelVfx.dirt_tile(16, 4, LOW),
		5: PixelVfx.dirt_tile(16, 5, ZONE),
	}
	var pocket_r := Rect2(MARKERS["pocket"] - Vector2(90, 80), Vector2(180, 160))
	var yard_r := Rect2(MARKERS["yard"] - Vector2(140, 100), Vector2(280, 200))
	var nest_r := Rect2(MARKERS["nest"] - Vector2(90, 60), Vector2(180, 120))
	for ty in 45:
		for tx in 80:
			var p := Vector2(tx * 16 + 8, ty * 16 + 8)
			var kind := 0
			if ty <= 5 or ty >= 40 or tx <= 4 or tx >= 75:
				kind = 1
			elif pocket_r.has_point(p):
				kind = 2
			elif nest_r.has_point(p):
				kind = 5
			elif p.y >= 520.0:
				kind = 4
			elif yard_r.has_point(p):
				kind = 3
			var tile: Image = pal[kind]
			var variant := PixelVfx.dirt_tile(16, tx * 13 + ty * 7 + kind * 3, _base_for(kind)) if (tx + ty) % 5 == 0 else tile
			img.blit_rect(variant, Rect2i(0, 0, 16, 16), Vector2i(tx * 16, ty * 16))
	return img


func _base_for(kind: int) -> Color:
	match kind:
		1:
			return RIM
		2:
			return POCKET
		3:
			return YARD
		4:
			return LOW
		5:
			return ZONE
		_:
			return DIRT
