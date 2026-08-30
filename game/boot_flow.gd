class_name BootFlow
extends CanvasLayer

## Poster (Hey Kitsu!) then C 环形 select, then arena.
## 出战 binds hello.persona onto c1.

signal match_start(persona_id)

const POSTER_LOCK := "boot/hey-kitsu.jpg"
const POSTER_SCENE := "boot/scene.jpg"
const ORDER: PackedStringArray = ["fox", "owl", "weasel"]
const DISPLAY := {
	"fox": "Kitsu",
	"owl": "猫头鹰",
	"weasel": "迅貂",
}
const BLURB := {
	"fox": "聪明短句，皮一点，忠实伙伴",
	"owl": "傲娇高冷，话少而酷",
	"weasel": "急性子近战，想立刻单挑",
}
const LOCO := {
	"fox": "地面 · 可跳",
	"owl": "飞行 · 不跳",
	"weasel": "地面 · 可跳",
}

var world: Node
var _index := 0
var _poster: Control
var _select: Control
var _hero: TextureRect
var _left: TextureRect
var _right: TextureRect
var _name: Label
var _blurb: Label
var _loco: Label
var _stats: Label
var _skills: Label
var _portraits := {}
var _combat := {}
var _showing_combat := false


func configure(p_world: Node) -> void:
	world = p_world
	layer = 20
	follow_viewport_enabled = false


func _ready() -> void:
	_load_portraits()
	_build_poster()
	_build_select()
	_poster.visible = true
	_select.visible = false


func _load_portraits() -> void:
	var d := _design_dir().path_join("select")
	_portraits = {
		"fox": _tex(d.path_join("fox-idle.png")),
		"owl": _tex(d.path_join("owl-idle.png")),
		"weasel": _tex(d.path_join("weasel-idle.png")),
	}
	_combat = {
		"fox": _tex(d.path_join("fox-claw.png")),
		"owl": _tex(d.path_join("owl-combat.png")),
		"weasel": _tex(d.path_join("weasel-combat.png")),
	}


func _design_dir() -> String:
	var game_dir := ProjectSettings.globalize_path("res://").rstrip("/")
	return game_dir.get_base_dir().path_join("docs/design")


func _tex(path: String) -> Texture2D:
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load(path) == OK:
			return ImageTexture.create_from_image(img)
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.9, 0.45, 0.2, 1))
	return ImageTexture.create_from_image(img)


func _build_poster() -> void:
	_poster = Control.new()
	_poster.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_poster.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_poster)

	var bg := TextureRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	# hey-kitsu.jpg is the locked freeze (baked type). scene.jpg is the same plate
	# without type so the live 开始游戏 control can sit small/low.
	bg.texture = _tex(_design_dir().path_join(POSTER_SCENE))
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_poster.add_child(bg)

	var title := Label.new()
	title.text = "Hey Kitsu!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = Vector2(0, 14)
	title.size = Vector2(1280, 52)
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(0.93, 0.78, 0.42))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.08))
	title.add_theme_constant_override("outline_size", 8)
	_poster.add_child(title)

	var start := Button.new()
	start.text = "开始游戏"
	start.position = Vector2(568, 508)
	start.size = Vector2(144, 32)
	start.add_theme_font_size_override("font_size", 14)
	_flat_button(start, Color(0.82, 0.42, 0.16), Color(0.96, 0.86, 0.70))
	start.pressed.connect(_on_start)
	_poster.add_child(start)

	var credit := Label.new()
	credit.text = "Voice Arena"
	credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	credit.position = Vector2(0, 688)
	credit.size = Vector2(1280, 22)
	credit.add_theme_font_size_override("font_size", 12)
	credit.add_theme_color_override("font_color", Color(0.72, 0.72, 0.76))
	_poster.add_child(credit)


func _build_select() -> void:
	_select = Control.new()
	_select.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_select.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_select)

	var bg := TextureRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.texture = _tex(_design_dir().path_join("select/bg-turntable.jpg"))
	bg.modulate = Color(0.55, 0.55, 0.6, 1)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select.add_child(bg)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.04, 0.04, 0.07, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select.add_child(dim)

	var title := Label.new()
	title.text = "选择你的精灵"
	title.position = Vector2(36, 22)
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.92, 0.90, 0.84))
	_select.add_child(title)

	_left = _portrait_rect(Vector2(60, 220), Vector2(220, 220))
	_select.add_child(_left)
	_hero = _portrait_rect(Vector2(430, 36), Vector2(420, 320))
	_select.add_child(_hero)
	_right = _portrait_rect(Vector2(1000, 220), Vector2(220, 220))
	_select.add_child(_right)

	var prev := Button.new()
	prev.text = "<"
	prev.position = Vector2(28, 300)
	prev.size = Vector2(40, 48)
	prev.pressed.connect(func(): _rotate(-1))
	_select.add_child(prev)

	var nxt := Button.new()
	nxt.text = ">"
	nxt.position = Vector2(1212, 300)
	nxt.size = Vector2(40, 48)
	nxt.pressed.connect(func(): _rotate(1))
	_select.add_child(nxt)

	_name = Label.new()
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.position = Vector2(390, 360)
	_name.size = Vector2(500, 34)
	_name.add_theme_font_size_override("font_size", 28)
	_name.add_theme_color_override("font_color", Color(0.96, 0.82, 0.45))
	_select.add_child(_name)

	_blurb = Label.new()
	_blurb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_blurb.position = Vector2(390, 396)
	_blurb.size = Vector2(500, 22)
	_blurb.add_theme_font_size_override("font_size", 14)
	_blurb.add_theme_color_override("font_color", Color(0.82, 0.80, 0.74))
	_select.add_child(_blurb)

	_loco = Label.new()
	_loco.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loco.position = Vector2(390, 420)
	_loco.size = Vector2(500, 20)
	_loco.add_theme_font_size_override("font_size", 13)
	_loco.add_theme_color_override("font_color", Color(0.70, 0.72, 0.68))
	_select.add_child(_loco)

	_stats = Label.new()
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats.position = Vector2(390, 448)
	_stats.size = Vector2(500, 22)
	_stats.add_theme_font_size_override("font_size", 14)
	_stats.add_theme_color_override("font_color", Color(0.86, 0.86, 0.88))
	_select.add_child(_stats)

	_skills = Label.new()
	_skills.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skills.position = Vector2(390, 476)
	_skills.size = Vector2(500, 22)
	_skills.add_theme_font_size_override("font_size", 15)
	_skills.add_theme_color_override("font_color", Color(0.95, 0.78, 0.42))
	_select.add_child(_skills)

	var fight := Button.new()
	fight.text = "出战"
	fight.position = Vector2(540, 520)
	fight.size = Vector2(200, 44)
	fight.add_theme_font_size_override("font_size", 20)
	_flat_button(fight, Color(0.72, 0.28, 0.14), Color(1, 0.95, 0.9))
	fight.pressed.connect(_on_fight)
	_select.add_child(fight)

	_refresh_select()


func _portrait_rect(pos: Vector2, size: Vector2) -> TextureRect:
	var t := TextureRect.new()
	t.position = pos
	t.size = size
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


func _flat_button(btn: Button, bg: Color, fg: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	btn.add_theme_stylebox_override("normal", sb)
	var sb2 := sb.duplicate() as StyleBoxFlat
	sb2.bg_color = bg.lightened(0.12)
	btn.add_theme_stylebox_override("hover", sb2)
	btn.add_theme_color_override("font_color", fg)


func _on_start() -> void:
	_poster.visible = false
	_select.visible = true
	_refresh_select()


func _rotate(delta: int) -> void:
	_index = (_index + delta) % ORDER.size()
	if _index < 0:
		_index += ORDER.size()
	_showing_combat = false
	_refresh_select()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_left"):
		if _select.visible:
			_rotate(-1)
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		if _select.visible:
			_rotate(1)
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		if _poster.visible:
			_on_start()
		elif _select.visible:
			_on_fight()
		get_viewport().set_input_as_handled()


func _refresh_select() -> void:
	var pid: String = str(ORDER[_index])
	var left_id: String = str(ORDER[(_index + ORDER.size() - 1) % ORDER.size()])
	var right_id: String = str(ORDER[(_index + 1) % ORDER.size()])
	_hero.texture = _combat[pid] if _showing_combat and _combat.get(pid) else _portraits.get(pid)
	_left.texture = _portraits.get(left_id)
	_right.texture = _portraits.get(right_id)
	_left.modulate = Color(0.75, 0.75, 0.78, 0.9)
	_right.modulate = Color(0.75, 0.75, 0.78, 0.9)
	_hero.modulate = Color(1, 1, 1, 1)
	_name.text = str(DISPLAY.get(pid, pid))
	_blurb.text = str(BLURB.get(pid, ""))
	_loco.text = str(LOCO.get(pid, ""))
	var row: Dictionary = {}
	if world and world.personas.has(pid):
		row = world.personas[pid]
	var stats: Dictionary = {}
	var raw_stats = row.get("stats", {})
	if typeof(raw_stats) == TYPE_DICTIONARY:
		stats = raw_stats
	_stats.text = "HP %s    MP %s    速 %s" % [
		str(int(float(stats.get("hp_max", 0)))),
		str(int(float(stats.get("mp_max", 0)))),
		str(int(float(stats.get("move_speed", 0)))),
	]
	var skill_ids: Array = row.get("skills", []) if typeof(row) == TYPE_DICTIONARY else []
	var labels: PackedStringArray = []
	for s in skill_ids:
		var sid := str(s)
		var sk = world.skills.get(sid, {}) if world else {}
		var nm := str(sk.get("name", sid)) if typeof(sk) == TYPE_DICTIONARY else sid
		labels.append(nm)
	_skills.text = " · ".join(labels)


func _on_fight() -> void:
	var pid: String = str(ORDER[_index])
	visible = false
	match_start.emit(pid)
