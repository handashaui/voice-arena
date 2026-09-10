class_name ValleyMap
extends Node2D

## Code-drawn 1280x720 dry-dirt valley. No JPEG floor.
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
# Four pocket walls, same kind later combat walls reuse. Thickness 18 px.
const POCKET_WALLS := [
	{"id": "pocket-wall-n", "pos": Vector2(220, 326), "size": Vector2(156, 18)},
	{"id": "pocket-wall-s", "pos": Vector2(220, 474), "size": Vector2(156, 18)},
	{"id": "pocket-wall-w", "pos": Vector2(141, 400), "size": Vector2(18, 148)},
	{"id": "pocket-wall-e", "pos": Vector2(299, 400), "size": Vector2(18, 148)},
]

const DIRT := Color(0.62, 0.48, 0.32, 1)
const RIM := Color(0.33, 0.23, 0.15, 1)
const CRACK := Color(0.28, 0.18, 0.12, 0.9)
const POCKET := Color(0.44, 0.32, 0.21, 1)
const YARD := Color(0.58, 0.44, 0.29, 1)
const LOW := Color(0.38, 0.29, 0.20, 1)
const ZONE := Color(0.70, 0.56, 0.38, 0.5)
const ROCK := Color(0.50, 0.42, 0.34, 1)


func _ready() -> void:
	_build()


func export_markers() -> Dictionary:
	var out := {}
	for id in MARKERS:
		var p: Vector2 = MARKERS[id]
		out[id] = [p.x, p.y]
	return out


func _build() -> void:
	_rect("Floor", Vector2.ZERO, ARENA, DIRT, -8)
	_poly("RimNorth", [Vector2(0, 0), Vector2(1280, 0), Vector2(1190, 92), Vector2(86, 108)], RIM, -6)
	_poly("RimWest", [Vector2(0, 0), Vector2(108, 86), Vector2(64, 628), Vector2(0, 720)], RIM, -6)
	_poly("RimEast", [Vector2(1280, 0), Vector2(1280, 720), Vector2(1216, 624), Vector2(1174, 78)], RIM, -6)
	_poly("RimSouth", [Vector2(0, 720), Vector2(1280, 720), Vector2(1184, 652), Vector2(92, 662)], RIM, -6)
	_stroke("Crack1", [Vector2(310, 278), Vector2(430, 308), Vector2(570, 298), Vector2(710, 338)], 3.0)
	_stroke("Crack2", [Vector2(360, 468), Vector2(510, 492), Vector2(650, 472)], 2.0)
	_stroke("Crack3", [Vector2(820, 238), Vector2(910, 278), Vector2(1000, 268)], 2.0)
	_rect_c("Pocket", MARKERS["pocket"], Vector2(180, 160), POCKET, -5)
	_rect_c("Yard", MARKERS["yard"], Vector2(280, 200), YARD, -5)
	_rect_c("Lowland", MARKERS["lowland"], Vector2(220, 140), LOW, -5)
	_rect_c("BoulderZone", MARKERS["boulder_zone"], Vector2(160, 110), ZONE, -5)
	var c: Vector2 = MARKERS["nest_rock"]
	_poly("NestRock", [
		c + Vector2(-48, 10), c + Vector2(-20, -36), c + Vector2(28, -44),
		c + Vector2(56, -8), c + Vector2(36, 32), c + Vector2(-30, 38),
	], ROCK, -4)
	for id in MARKERS:
		var n := Node2D.new()
		n.name = str(id)
		n.position = MARKERS[id]
		add_child(n)


func _rect(id: String, pos: Vector2, size: Vector2, color: Color, z: int) -> void:
	var r := ColorRect.new()
	r.name = id
	r.position = pos
	r.size = size
	r.color = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.z_index = z
	add_child(r)


func _rect_c(id: String, center: Vector2, size: Vector2, color: Color, z: int) -> void:
	_rect(id, center - size * 0.5, size, color, z)


func _poly(id: String, pts: Array, color: Color, z: int) -> void:
	var p := Polygon2D.new()
	p.name = id
	p.polygon = PackedVector2Array(pts)
	p.color = color
	p.z_index = z
	add_child(p)


func _stroke(id: String, pts: Array, width: float) -> void:
	var l := Line2D.new()
	l.name = id
	l.points = PackedVector2Array(pts)
	l.width = width
	l.default_color = CRACK
	l.z_index = -5
	add_child(l)
