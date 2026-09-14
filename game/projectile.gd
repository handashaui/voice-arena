class_name Projectile
extends Area2D

const LAYER_PROJECTILE := 2
const LAYER_CREATURE := 1
const LAYER_WALL := 4
const BODY_PX := 24.0

var eid := ""
var kind := "fireball"
var owner_id := ""
var team := 0
var facing := Vector2.RIGHT
var radius := 14.0
var damage := 16.0
var ttl := 2.8
var speed := 400.0
var pierce := 0
var homing := false
var knockback := 0.0
var friendly_fire := false
var homing_id := ""
var proj_state := "moving"
var travel := true
var hits := 1

var _hits_left := 1
var _hit_ids := {}
var _world: Node
var _sprite: Sprite2D
var _vel := Vector2.ZERO
var _tex: Texture2D
var _chroma: ShaderMaterial
var _pulse_left := 0
var _pulse_every := 0.0
var _next_pulse := 0.0


func setup(p_world: Node, p_id: String, p_kind: String, p_owner: String, p_team: int, p_pos: Vector2, p_dir: Vector2, desc: Dictionary, p_tex: Texture2D, chroma: ShaderMaterial, p_home: String) -> void:
	_world = p_world
	eid = p_id
	kind = p_kind
	owner_id = p_owner
	team = p_team
	position = PixelVfx.snap(p_pos)
	facing = p_dir.normalized() if p_dir.length() > 0.0 else Vector2.RIGHT
	speed = float(desc.get("speed", 400.0))
	damage = float(desc.get("damage", 16.0))
	ttl = float(desc.get("lifetime", 2.8))
	radius = float(desc.get("radius", 14.0))
	pierce = int(desc.get("pierce", 0))
	homing = bool(desc.get("homing", false))
	knockback = float(desc.get("knockback", 0.0))
	friendly_fire = bool(desc.get("friendly_fire", false))
	homing_id = p_home
	hits = max(1, int(desc.get("hits", 1)))
	_hits_left = 1 + pierce
	_tex = p_tex
	_chroma = chroma
	travel = speed > 0.01 and str(desc.get("kind", "projectile")) != "melee"
	if travel:
		_vel = facing * speed
	else:
		_vel = Vector2.ZERO
		_pulse_left = hits
		_pulse_every = ttl / float(hits) if hits > 0 and ttl > 0.0 else ttl
		_next_pulse = 0.0
	collision_layer = LAYER_PROJECTILE
	collision_mask = LAYER_CREATURE if not travel else (LAYER_CREATURE | LAYER_WALL | LAYER_PROJECTILE)
	monitoring = true
	monitorable = travel
	add_to_group("projectile")
	body_entered.connect(_on_body_entered)
	if travel:
		area_entered.connect(_on_area_entered)


func _ready() -> void:
	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _chroma:
		_sprite.material = _chroma
	if _tex:
		_sprite.texture = _tex
		var h := float(_tex.get_height())
		if h > 0.0:
			var s := (radius * 2.0) / h
			_sprite.scale = Vector2(s, s)
	_sprite.rotation = facing.angle()
	add_child(_sprite)

	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	cs.shape = circle
	add_child(cs)


func _physics_process(delta: float) -> void:
	if proj_state == "dead":
		queue_free()
		return
	if travel:
		if homing and homing_id != "" and _world and _world.has_method("entity_pos"):
			var hp = _world.entity_pos(homing_id)
			if hp != null:
				var d: Vector2 = (hp as Vector2) - position
				if d.length() > 0.001:
					facing = d.normalized()
					_vel = facing * speed
		position += _vel * delta
		position = PixelVfx.snap(position)
		if _sprite:
			_sprite.rotation = facing.angle()
		_scan_hits()
		if _out_of_arena():
			_die()
			return
	else:
		_next_pulse -= delta
		if _pulse_left > 0 and _next_pulse <= 0.0:
			_melee_pulse()
			_pulse_left -= 1
			_next_pulse = _pulse_every
	ttl -= delta
	if ttl <= 0.0:
		_die()


func _out_of_arena() -> bool:
	return position.x < -40.0 or position.y < -40.0 or position.x > 1320.0 or position.y > 760.0


func _melee_pulse() -> void:
	if proj_state == "dead":
		return
	_hit_ids.clear()
	_scan_hits()
	for body in get_overlapping_bodies():
		_try_hit(body)


func _scan_hits() -> void:
	if proj_state == "dead" or _world == null:
		return
	var bodies = _world.creatures
	if typeof(bodies) != TYPE_DICTIONARY:
		return
	for id in bodies.keys():
		var c = bodies[id]
		if c == null or not is_instance_valid(c):
			continue
		if not c.has_method("body_radius"):
			continue
		var reach := radius + float(c.body_radius())
		if position.distance_to(c.position) <= reach:
			_try_hit(c)


func _try_hit(body: Node) -> void:
	if proj_state == "dead":
		return
	if not body.is_in_group("creature"):
		return
	if not body.has_method("take_hit"):
		return
	if body.eid == owner_id:
		return
	if body.eid in _hit_ids:
		return
	if not friendly_fire and body.team == team:
		return
	_hit_ids[body.eid] = true
	var kb := facing * knockback
	body.take_hit(damage, kb)
	if kind == "flame_bite" and _world and _world.has_method("on_hit_burst"):
		_world.on_hit_burst(body.position, true)
	if travel:
		_hits_left -= 1
		if _hits_left <= 0:
			_die()


func _on_body_entered(body: Node) -> void:
	if proj_state == "dead":
		return
	if not travel:
		return
	if body.is_in_group("wall"):
		if _world and _world.has_method("on_proj_wall"):
			_world.on_proj_wall(self, body)
		_die()
		return
	_try_hit(body)


func _on_area_entered(area: Node) -> void:
	if proj_state == "dead":
		return
	if not travel:
		return
	if not area.is_in_group("projectile"):
		return
	if _world and _world.has_method("resolve_projectile_clash"):
		_world.resolve_projectile_clash(self, area)


func clash_power() -> float:
	return maxf(0.0, damage) * maxf(1.0, radius)


func fizzle() -> void:
	_die()


func _die() -> void:
	if proj_state == "dead":
		return
	proj_state = "dead"
	queue_free()


func export_entity() -> Dictionary:
	return {
		"id": eid,
		"type": "projectile",
		"kind": kind,
		"owner": owner_id,
		"team": team,
		"pos": [position.x, position.y],
		"vel": [_vel.x, _vel.y],
		"facing": [facing.x, facing.y],
		"hp": 1.0,
		"hp_max": 1.0,
		"mp": 0.0,
		"mp_max": 0.0,
		"state": proj_state,
		"radius": radius,
		"damage": damage,
		"ttl": ttl,
	}
