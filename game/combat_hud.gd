class_name CombatHud
extends CanvasLayer

## Bottom-left Kitsu HP / 蓝 overlay for the 3D valley.
## Pixel SNES ochre plate. Not ProgressBar chrome. No skill hotkeys.
## Local vitals until the bus is in this scene; setters take a later engine push.
const FOX_HP_MAX := 100.0
const FOX_MP_MAX := 50.0
const PANEL_POS := Vector2(16, 568)
const PANEL_SIZE := Vector2(368, 136)

const INK := Color(0.10, 0.07, 0.05, 1)
const PLATE := Color(0.20, 0.13, 0.08, 0.94)
const BORDER := Color(0.86, 0.70, 0.42, 1)
const BORDER_IN := Color(0.38, 0.24, 0.14, 1)
const TEXT := Color(0.96, 0.90, 0.78, 1)
const HP_FILL := Color(0.78, 0.30, 0.18, 1)
const HP_HI := Color(0.92, 0.52, 0.32, 1)
const MP_FILL := Color(0.28, 0.50, 0.74, 1)
const MP_HI := Color(0.52, 0.72, 0.88, 1)
const WELL := Color(0.08, 0.05, 0.04, 1)
const CHIP := Color(0.95, 0.55, 0.22, 1)
const CHIP_IN := Color(0.96, 0.90, 0.77, 1)

var hp := FOX_HP_MAX
var hp_max := FOX_HP_MAX
var mp := FOX_MP_MAX
var mp_max := FOX_MP_MAX
var actor_name := "Kitsu"

var _plate: Control
var _name_lbl: Label
var _hp_tag: Label
var _mp_tag: Label
var _hp_num: Label
var _mp_num: Label


func _ready() -> void:
	name = "CombatHud"
	layer = 20
	_load_fox_vitals()
	var plate := _Plate.new()
	plate.name = "Plate"
	plate.position = PANEL_POS
	plate.size = PANEL_SIZE
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	plate.host = self
	_plate = plate
	add_child(_plate)
	_build_labels()
	_refresh()


func panel_rect() -> Rect2:
	return Rect2(PANEL_POS, PANEL_SIZE)


func has_skill_hotkeys() -> bool:
	return false


func hp_text() -> String:
	return "HP %d/%d" % [int(round(hp)), int(round(hp_max))]


func mp_text() -> String:
	return "蓝 %d/%d" % [int(round(mp)), int(round(mp_max))]


func set_hp(value: float) -> void:
	hp = clampf(value, 0.0, hp_max)
	_refresh()


func set_mp(value: float) -> void:
	mp = clampf(value, 0.0, mp_max)
	_refresh()


func set_hp_max(value: float) -> void:
	hp_max = maxf(1.0, value)
	hp = clampf(hp, 0.0, hp_max)
	_refresh()


func set_mp_max(value: float) -> void:
	mp_max = maxf(0.0, value)
	mp = clampf(mp, 0.0, mp_max)
	_refresh()


func apply_vitals(p_hp: float, p_hp_max: float, p_mp: float, p_mp_max: float) -> void:
	hp_max = maxf(1.0, p_hp_max)
	mp_max = maxf(0.0, p_mp_max)
	hp = clampf(p_hp, 0.0, hp_max)
	mp = clampf(p_mp, 0.0, mp_max)
	_refresh()


func _load_fox_vitals() -> void:
	hp_max = FOX_HP_MAX
	mp_max = FOX_MP_MAX
	var game_dir := ProjectSettings.globalize_path("res://").rstrip("/")
	var path := game_dir.get_base_dir().path_join("contracts").path_join("personas.json")
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt) if not txt.is_empty() else null
	if typeof(parsed) != TYPE_DICTIONARY:
		hp = hp_max
		mp = mp_max
		return
	var fox = parsed.get("fox", {})
	if typeof(fox) != TYPE_DICTIONARY:
		hp = hp_max
		mp = mp_max
		return
	var nm := str(fox.get("display_name", "Kitsu")).strip_edges()
	if nm != "":
		actor_name = nm
	var stats = fox.get("stats", {})
	if typeof(stats) == TYPE_DICTIONARY:
		hp_max = float(stats.get("hp_max", FOX_HP_MAX))
		mp_max = float(stats.get("mp_max", FOX_MP_MAX))
	hp = hp_max
	mp = mp_max


func _build_labels() -> void:
	_name_lbl = _ink_label("Name", Vector2(56, 10), Vector2(280, 28), 20)
	_hp_tag = _ink_label("HpTag", Vector2(12, 56), Vector2(40, 24), 16)
	_mp_tag = _ink_label("MpTag", Vector2(12, 90), Vector2(40, 24), 16)
	_hp_num = _ink_label("HpNum", Vector2(292, 56), Vector2(68, 24), 16)
	_mp_num = _ink_label("MpNum", Vector2(292, 90), Vector2(68, 24), 16)
	_hp_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mp_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_plate.add_child(_name_lbl)
	_plate.add_child(_hp_tag)
	_plate.add_child(_mp_tag)
	_plate.add_child(_hp_num)
	_plate.add_child(_mp_num)


func _ink_label(p_name: String, pos: Vector2, size: Vector2, font_size: int) -> Label:
	var lbl := Label.new()
	lbl.name = p_name
	lbl.position = pos
	lbl.size = size
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", TEXT)
	lbl.add_theme_color_override("font_outline_color", INK)
	lbl.add_theme_constant_override("outline_size", 4)
	return lbl


func _refresh() -> void:
	if _name_lbl:
		_name_lbl.text = actor_name
	if _hp_tag:
		_hp_tag.text = "HP"
	if _mp_tag:
		_mp_tag.text = "蓝"
	if _hp_num:
		_hp_num.text = "%d/%d" % [int(round(hp)), int(round(hp_max))]
	if _mp_num:
		_mp_num.text = "%d/%d" % [int(round(mp)), int(round(mp_max))]
	if _plate:
		_plate.queue_redraw()


func _draw_plate(ci: Control) -> void:
	var s := ci.size
	_px_fill(ci, Rect2(Vector2.ZERO, s), PLATE)
	_px_border(ci, Rect2(Vector2.ZERO, s), BORDER, 3)
	_px_border(ci, Rect2(Vector2(3, 3), s - Vector2(6, 6)), BORDER_IN, 1)
	_px_fill(ci, Rect2(12, 14, 32, 32), CHIP)
	_px_fill(ci, Rect2(20, 26, 16, 10), CHIP_IN)
	_px_border(ci, Rect2(12, 14, 32, 32), INK, 2)
	_draw_meter(ci, Rect2(52, 58, 236, 22), hp / maxf(hp_max, 1.0), HP_FILL, HP_HI)
	_draw_meter(ci, Rect2(52, 94, 236, 16), mp / maxf(mp_max, 1.0) if mp_max > 0.0 else 0.0, MP_FILL, MP_HI)


func _draw_meter(ci: Control, r: Rect2, ratio: float, fill: Color, hi: Color) -> void:
	_px_fill(ci, r, WELL)
	_px_border(ci, r, INK, 2)
	var inner := Rect2(r.position + Vector2(3, 3), r.size - Vector2(6, 6))
	var w := floorf(inner.size.x * clampf(ratio, 0.0, 1.0))
	if w >= 1.0:
		_px_fill(ci, Rect2(inner.position, Vector2(w, inner.size.y)), fill)
		if inner.size.y >= 6.0 and w >= 2.0:
			_px_fill(ci, Rect2(inner.position, Vector2(w, 2.0)), hi)


func _px_fill(ci: Control, r: Rect2, c: Color) -> void:
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 1.0 or h < 1.0:
		return
	ci.draw_rect(Rect2(x, y, w, h), c, true)


func _px_border(ci: Control, r: Rect2, c: Color, t: int) -> void:
	var tt := float(t)
	_px_fill(ci, Rect2(r.position.x, r.position.y, r.size.x, tt), c)
	_px_fill(ci, Rect2(r.position.x, r.position.y + r.size.y - tt, r.size.x, tt), c)
	_px_fill(ci, Rect2(r.position.x, r.position.y, tt, r.size.y), c)
	_px_fill(ci, Rect2(r.position.x + r.size.x - tt, r.position.y, tt, r.size.y), c)


class _Plate extends Control:
	var host

	func _draw() -> void:
		if host != null:
			host._draw_plate(self)
