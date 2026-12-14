extends Node3D
## The bell's pull: a stone post with an iron ring at the foot of the bell tower. Press F
## to ring the bell (once). Emits `rung`.

signal rung

var used := false


func _ready() -> void:
	var body := StaticBody3D.new()
	add_child(body)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.16, 0.14, 0.12)
	iron.metallic = 0.8
	iron.roughness = 0.55
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.4, 0.38, 0.34)
	stone.roughness = 0.95
	_part(body, BoxMesh.new(), Vector3(0.8, 1.1, 0.8), Vector3(0, 0.55, 0), stone, true)
	# The chain rises up into the tower.
	var chain := CylinderMesh.new()
	chain.top_radius = 0.05
	chain.bottom_radius = 0.05
	_part(body, chain, Vector3(1, 1, 1), Vector3(0, 0, 0), iron, false).scale = Vector3(1, 1, 1)
	var c := body.get_child(body.get_child_count() - 1) as MeshInstance3D
	(c.mesh as CylinderMesh).height = 16.0
	c.position = Vector3(0, 9.0, -1.2)
	c.rotation.x = -0.08
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.16
	tm.outer_radius = 0.24
	ring.mesh = tm
	ring.material_override = iron
	ring.position = Vector3(0, 1.25, 0)
	ring.rotation.x = PI * 0.5
	body.add_child(ring)
	var glint := OmniLight3D.new()
	glint.light_color = Color(1.0, 0.78, 0.45)
	glint.light_energy = 0.8
	glint.omni_range = 4.0
	glint.position = Vector3(0, 1.8, 0.6)
	add_child(glint)


func _part(parent: Node3D, mesh: Mesh, size: Vector3, pos: Vector3, mat: Material, collide: bool) -> MeshInstance3D:
	if mesh is BoxMesh:
		(mesh as BoxMesh).size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	if collide:
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = size + Vector3(0.4, 0.6, 0.4)
		cs.shape = b
		cs.position = pos + Vector3(0, 0.3, 0)
		parent.add_child(cs)
	return mi


func get_prompt() -> String:
	return "" if used else "[F]  Ring the bell"


func interact() -> void:
	if used:
		return
	used = true
	rung.emit()
