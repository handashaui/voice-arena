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
var radius := 12.0
var damage := 20.0
var ttl := 2.0
var speed := 400.0
var pierce := 0
var homing := false
var knockback := 0.0
var friendly_fire := false
var homing_id := ""
var proj_state := "moving"

var _hits_left := 1
var _hit_ids := {}
var _world: Node
var _sprite: Sprite2D
var _vel := Vector2.ZERO
var _tex: Texture2D
var _chroma: ShaderMaterial


func setup(p_world: Node, p_id: String, p_kind: String, p_owner: String, p_team: int, p_pos: Vector2, p_dir: Vector2, desc: Dictionary, p_tex: Texture2D, chroma: ShaderMaterial, p_home: String) -> void:
	_world = p_world
	eid = p_id
	kind = p_kind
	owner_id = p_owner
	team = p_team
	position = p_pos
	facing = p_dir.normalized() if p_dir.length() > 0.0 else Vector2.RIGHT
	speed = float(desc.get("speed", 400.0))
	damage = float(desc.get("damage", 20.0))
	ttl = float(desc.get("lifetime", 2.0))
	radius = float(desc.get("radius", 12.0))
	pierce = int(desc.get("pierce", 0))
	homing = bool(desc.get("homing", false))
	knockback = float(desc.get("knockback", 0.0))
	friendly_fire = bool(desc.get("friendly_fire", false))
	homing_id = p_home
	_hits_left = 1 + pierce
	_tex = p_tex
	_chroma = chroma
	_vel = facing * speed
	collision_layer = LAYER_PROJECTILE
	collision_mask = LAYER_CREATURE | LAYER_WALL
	monitoring = true
	monitorable = false
	add_to_group("projectile")
	body_entered.connect(_on_body_entered)


func _ready() -> void:
	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _chroma:
		_sprite.material = _chroma
	if _tex:
		_sprite.texture = _tex
		var h := float(_tex.get_height())
		if h > 0.0:
			var s := BODY_PX / h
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
	if homing and homing_id != "" and _world and _world.has_method("entity_pos"):
		var hp = _world.entity_pos(homing_id)
		if hp != null:
			var d: Vector2 = (hp as Vector2) - position
			if d.length() > 0.001:
				facing = d.normalized()
				_vel = facing * speed
	position += _vel * delta
	ttl -= delta
	_sprite.rotation = facing.angle()
	if ttl <= 0.0 or _out_of_arena():
		_die()


func _out_of_arena() -> bool:
	return position.x < -40.0 or position.y < -40.0 or position.x > 1320.0 or position.y > 760.0


func _on_body_entered(body: Node) -> void:
	if proj_state == "dead":
		return
	if body.is_in_group("wall"):
		_die()
		return
	if not body.is_in_group("creature"):
		return
	var other := body as Creature
	if other == null:
		return
	if other.eid == owner_id:
		return
	if other.eid in _hit_ids:
		return
	if not friendly_fire and other.team == team:
		return
	_hit_ids[other.eid] = true
	var kb := facing * knockback
	other.take_hit(damage, kb)
	_hits_left -= 1
	if _hits_left <= 0:
		_die()


func _die() -> void:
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
