class_name ValleyMap
extends Node2D

## Pixel 1280x720 dry-dirt valley. Hard nearest tiles, no JPEG floor.
## Nest / rock / swamp basin / boulder pad use the same 3/4 brick language as pocket walls.
const ARENA := Vector2(1280, 720)
const MARKERS := {
	"pocket": Vector2(220, 400),
	"yard": Vector2(520, 400),
	"nest": Vector2(980, 360),
	"nest_rock": Vector2(1060, 430),
	"lowland": Vector2(480, 600),
	"boulder_zone": Vector2(760, 220),
	"rim": Vector2(640, 48),
}
# Four pocket walls. N/S span the full outer width, W/E the full outer height,
# so every corner is an 18x18 overlap. No walk-out gap.
# Collision stays the 18 px cap; visuals are a 3/4 box (cap + south face).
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
# Combat enclose: same 3/4 box as the pocket, a yard around the prey.
const COMBAT_SPAN := Vector2(220, 200)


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
		{"id": "combat-wall-w", "pos": c + Vector2(-span_x * 0.5, 0.0), "size": Vector2(cap, span_y)},
		{"id": "combat-wall-e", "pos": c + Vector2(span_x * 0.5, 0.0), "size": Vector2(cap, span_y)},
	]

const DIRT := Color(0.62, 0.48, 0.32, 1)
const RIM := Color(0.33, 0.23, 0.15, 1)
const POCKET := Color(0.44, 0.32, 0.21, 1)
const YARD := Color(0.58, 0.44, 0.29, 1)
const LOW := Color(0.38, 0.29, 0.20, 1)
const ZONE := Color(0.70, 0.56, 0.38, 1)
const CRACK := Color(0.28, 0.18, 0.12, 1)

var _nest: Node2D
var _nest_rock: Node2D
var _swamp_basin: Node2D
var _boulder_pad: Node2D
var _scorch_root: Node2D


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
	return get_node_or_null(id) as Node2D


func soften_basin() -> void:
	if _swamp_basin:
		PixelVfx.soften_bricks(_swamp_basin)


func dry_basin() -> void:
	if _swamp_basin:
		PixelVfx.dry_bricks(_swamp_basin)


func smash_pad() -> void:
	if _boulder_pad:
		PixelVfx.smash_bricks(self, _boulder_pad)


func smash_rock() -> void:
	if _nest_rock:
		PixelVfx.smash_bricks(self, _nest_rock)


func scorch_line(a: Vector2, b: Vector2, width: float = 12.0) -> void:
	if _scorch_root == null:
		return
	PixelVfx.scorch_ground(_scorch_root, a, b, width)


func _build() -> void:
	var floor := Sprite2D.new()
	floor.name = "Floor"
	floor.centered = false
	floor.position = Vector2.ZERO
	floor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	floor.texture = ImageTexture.create_from_image(_paint_floor())
	floor.z_index = -8
	add_child(floor)
	_scorch_root = Node2D.new()
	_scorch_root.name = "Scorch"
	_scorch_root.z_as_relative = false
	_scorch_root.z_index = -6
	add_child(_scorch_root)
	_nest = _brick_piece("Nest", MARKERS["nest"], Vector2(132, 86), 20.0, 0.06)
	_nest_rock = _brick_piece("NestRock", MARKERS["nest_rock"], Vector2(78, 52), 36.0, 0.10)
	_swamp_basin = _brick_piece("SwampBasin", MARKERS["lowland"], Vector2(176, 108), 22.0, 0.18)
	_add_well(_swamp_basin, Vector2(120, 64), Color(0.30, 0.24, 0.16, 1))
	_boulder_pad = _brick_piece("BoulderPad", MARKERS["boulder_zone"], Vector2(118, 78), 22.0, 0.04)
	for id in MARKERS:
		var n := Node2D.new()
		n.name = str(id)
		n.position = MARKERS[id]
		add_child(n)


func _brick_piece(id: String, pos: Vector2, cap: Vector2, face_h: float, shade: float) -> Node2D:
	var n := Node2D.new()
	n.name = id
	n.position = PixelVfx.snap(pos)
	n.z_as_relative = false
	n.z_index = int(pos.y)
	n.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	PixelVfx.attach_brick_box(n, cap, "s", face_h, shade, WALL_SIDE_PX)
	add_child(n)
	return n


func _add_well(host: Node2D, size: Vector2, color: Color) -> void:
	if host == null:
		return
	var well := Sprite2D.new()
	well.name = "Well"
	well.texture = PixelVfx.wall_tex(size, 0.42, false)
	well.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	well.centered = true
	well.position = Vector2(0, 4)
	well.z_index = 1
	well.modulate = color
	host.add_child(well)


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
	var low_r := Rect2(MARKERS["lowland"] - Vector2(110, 70), Vector2(220, 140))
	var zone_r := Rect2(MARKERS["boulder_zone"] - Vector2(80, 55), Vector2(160, 110))
	for ty in 45:
		for tx in 80:
			var p := Vector2(tx * 16 + 8, ty * 16 + 8)
			var kind := 0
			if ty <= 5 or ty >= 40 or tx <= 4 or tx >= 75:
				kind = 1
			elif pocket_r.has_point(p):
				kind = 2
			elif low_r.has_point(p):
				kind = 4
			elif zone_r.has_point(p):
				kind = 5
			elif yard_r.has_point(p):
				kind = 3
			var tile: Image = pal[kind]
			var variant := PixelVfx.dirt_tile(16, tx * 13 + ty * 7 + kind * 3, _base_for(kind)) if (tx + ty) % 5 == 0 else tile
			img.blit_rect(variant, Rect2i(0, 0, 16, 16), Vector2i(tx * 16, ty * 16))
	_stamp_crack(img, [Vector2(310, 278), Vector2(430, 308), Vector2(570, 298), Vector2(710, 338)])
	_stamp_crack(img, [Vector2(360, 468), Vector2(510, 492), Vector2(650, 472)])
	_stamp_crack(img, [Vector2(820, 238), Vector2(910, 278), Vector2(1000, 268)])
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


func _stamp_crack(img: Image, pts: Array) -> void:
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var steps := maxi(1, int(a.distance_to(b)))
		for s in range(steps + 1):
			var p: Vector2 = a.lerp(b, float(s) / float(steps))
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var x := int(round(p.x)) + ox
					var y := int(round(p.y)) + oy
					if x < 0 or y < 0 or x >= int(ARENA.x) or y >= int(ARENA.y):
						continue
					if ox == 0 and oy == 0:
						img.set_pixel(x, y, CRACK)
						continue
					var c := img.get_pixel(x, y)
					img.set_pixel(x, y, Color(
						clampf(c.r * 0.84, 0.0, 1.0),
						clampf(c.g * 0.84, 0.0, 1.0),
						clampf(c.b * 0.84, 0.0, 1.0),
						1.0
					))
