extends RefCounted
## The magneto-ninja's look: shared materials (dark hood + purple accents) and
## helpers for building placeholder models out of simple shapes.
## Use:  const Parts = preload("res://scripts/player/parts.gd")

const PURPLE := Color(0.5, 0.2, 1.0)


static func mat(color: Color, metallic := 0.0, roughness := 0.85, emission := Color.BLACK, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = glow
	return m


static func cloth() -> StandardMaterial3D:
	return mat(Color(0.06, 0.06, 0.09), 0.0, 0.95)


static func cloth_light() -> StandardMaterial3D:
	return mat(Color(0.13, 0.12, 0.18), 0.0, 0.9)


static func purple_cloth() -> StandardMaterial3D:
	return mat(Color(0.35, 0.11, 0.58), 0.0, 0.85, Color(0.35, 0.11, 0.58), 0.3)


static func purple_glow() -> StandardMaterial3D:
	return mat(PURPLE, 0.0, 0.5, PURPLE, 1.8)


static func metal() -> StandardMaterial3D:
	return mat(Color(0.17, 0.17, 0.21), 0.85, 0.35)


static func shadow() -> StandardMaterial3D:
	return mat(Color(0.01, 0.01, 0.015), 0.0, 1.0)


static func ball() -> StandardMaterial3D:
	return mat(Color(0.12, 0.1, 0.16), 1.0, 0.18, PURPLE, 0.6)  # black chrome


static func pivot(parent: Node3D, pos: Vector3, node_name := "Pivot") -> Node3D:
	var p := Node3D.new()
	p.name = node_name
	p.position = pos
	parent.add_child(p)
	return p


static func box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, layers := 1, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _add(parent, m, pos, material, layers, rot)


static func sphere(parent: Node3D, radius: float, pos: Vector3, material: Material, layers := 1, stretch := Vector3.ONE) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 20
	m.rings = 10
	var mi := _add(parent, m, pos, material, layers, Vector3.ZERO)
	mi.scale = stretch
	return mi


static func cylinder(parent: Node3D, top_radius: float, bottom_radius: float, height: float, pos: Vector3,
		material: Material, layers := 1, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = top_radius
	m.bottom_radius = bottom_radius
	m.height = height
	m.radial_segments = 20
	return _add(parent, m, pos, material, layers, rot)


static func _add(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, layers: int, rot: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation = rot
	mi.layers = layers
	parent.add_child(mi)
	return mi


## The magnet gauntlet cuff, built around a forearm whose length runs along +Y.
## Four balls sit in sockets spaced around the cuff, so it reads from any angle.
## Returns {"markers": Array[Node3D], "balls": Array[MeshInstance3D]}.
static func gauntlet_cuff(parent: Node3D, radius: float, length: float, layers := 1) -> Dictionary:
	var metal := metal()
	var glow := purple_glow()
	var dark := shadow()
	var chrome := ball()
	var mid := length * 0.5
	cylinder(parent, radius, radius * 1.12, length, Vector3(0, mid, 0), metal, layers)
	cylinder(parent, radius * 1.16, radius * 1.16, length * 0.1, Vector3(0, length * 0.08, 0), glow, layers)
	cylinder(parent, radius * 1.2, radius * 1.2, length * 0.1, Vector3(0, length * 0.92, 0), glow, layers)
	var markers: Array[Node3D] = []
	var balls: Array[MeshInstance3D] = []
	var ball_r := radius * 0.42
	for i in 4:
		var angle := PI * 0.25 + i * PI * 0.5
		var out := Vector3(cos(angle), 0, sin(angle))
		var socket_pos := out * (radius * 1.05) + Vector3(0, mid, 0)
		var socket_rot := Basis(Quaternion(Vector3.UP, out)).get_euler()  # cylinder axis -> outward
		cylinder(parent, ball_r * 1.25, ball_r * 1.25, radius * 0.2, socket_pos, glow, layers, socket_rot)
		cylinder(parent, ball_r * 0.95, ball_r * 0.95, radius * 0.24, socket_pos + out * 0.002, dark, layers, socket_rot)
		var marker := pivot(parent, out * (radius * 1.05 + ball_r * 0.55) + Vector3(0, mid, 0), "Slot%d" % i)
		markers.append(marker)
		balls.append(sphere(marker, ball_r, Vector3.ZERO, chrome, layers))
	return {"markers": markers, "balls": balls}
