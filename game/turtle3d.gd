class_name Turtle3D
extends Node3D

## Simple 3D turtle asleep on the nest. Not a billboard.

const SHELL := Color(0.40, 0.46, 0.30)
const DARK := Color(0.28, 0.32, 0.20)
const SKIN := Color(0.55, 0.52, 0.32)

var cell := Vector3i.ZERO
var hp := 100.0
var hp_max := 100.0


func build() -> void:
	name = "Boulder"
	_sphere("Shell", 0.42, 0.36, Vector3(0.0, 0.20, 0.0), SHELL)
	_box("Plastron", Vector3(0.46, 0.08, 0.38), Vector3(0.0, 0.08, 0.0), DARK)
	_box("LegFL", Vector3(0.10, 0.08, 0.12), Vector3(-0.22, 0.05, 0.16), SKIN)
	_box("LegFR", Vector3(0.10, 0.08, 0.12), Vector3(0.22, 0.05, 0.16), SKIN)
	_box("LegBL", Vector3(0.10, 0.08, 0.12), Vector3(-0.22, 0.05, -0.16), SKIN)
	_box("LegBR", Vector3(0.10, 0.08, 0.12), Vector3(0.22, 0.05, -0.16), SKIN)
	# Head tucked. A short stub under the shell rim.
	_box("Head", Vector3(0.14, 0.10, 0.12), Vector3(0.0, 0.12, 0.22), SKIN)


func place(at: Vector3i) -> void:
	cell = at
	global_position = origin(at)


func origin(at: Vector3i) -> Vector3:
	return Vector3(at.x + 0.5, float(at.y), at.z + 0.5)


func hurt(amt: float) -> void:
	hp = maxf(0.0, hp - amt)


func _box(node_name: String, size: Vector3, pos: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.8
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)


func _sphere(node_name: String, radius: float, height: float, pos: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = height
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.65
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)
