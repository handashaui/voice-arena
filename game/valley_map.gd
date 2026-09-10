class_name ValleyMap
extends Node2D

## Pixel 1280x720 dry-dirt valley. Hard nearest tiles, no JPEG floor.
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
const ROCK := Color(0.50, 0.42, 0.34, 1)
const CRACK := Color(0.28, 0.18, 0.12, 1)


func _ready() -> void:
	_build()


func export_markers() -> Dictionary:
	var out := {}
	for id in MARKERS:
		var p: Vector2 = MARKERS[id]
		out[id] = [p.x, p.y]
	return out


func _build() -> void:
	var floor := Sprite2D.new()
	floor.name = "Floor"
	floor.centered = false
	floor.position = Vector2.ZERO
	floor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	floor.texture = ImageTexture.create_from_image(_paint_floor())
	floor.z_index = -8
	add_child(floor)
	_pixel_stroke("Crack1", [Vector2(310, 278), Vector2(430, 308), Vector2(570, 298), Vector2(710, 338)], 2.0)
	_pixel_stroke("Crack2", [Vector2(360, 468), Vector2(510, 492), Vector2(650, 472)], 2.0)
	_pixel_stroke("Crack3", [Vector2(820, 238), Vector2(910, 278), Vector2(1000, 268)], 2.0)
	_nest_rock()
	for id in MARKERS:
		var n := Node2D.new()
		n.name = str(id)
		n.position = MARKERS[id]
		add_child(n)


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


func _nest_rock() -> void:
	var c: Vector2 = MARKERS["nest_rock"]
	var p := Polygon2D.new()
	p.name = "NestRock"
	p.polygon = PackedVector2Array([
		PixelVfx.snap(c + Vector2(-48, 10)),
		PixelVfx.snap(c + Vector2(-20, -36)),
		PixelVfx.snap(c + Vector2(28, -44)),
		PixelVfx.snap(c + Vector2(56, -8)),
		PixelVfx.snap(c + Vector2(36, 32)),
		PixelVfx.snap(c + Vector2(-30, 38)),
	])
	p.color = ROCK
	p.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	p.z_index = -4
	add_child(p)


func _pixel_stroke(id: String, pts: Array, width: float) -> void:
	var l := Line2D.new()
	l.name = id
	var snapped: Array = []
	for p in pts:
		snapped.append(PixelVfx.snap(p))
	l.points = PackedVector2Array(snapped)
	l.width = width
	l.default_color = CRACK
	l.antialiased = false
	l.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	l.z_index = -5
	add_child(l)
