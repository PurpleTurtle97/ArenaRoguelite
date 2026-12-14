extends Node3D
const L = preload("res://scripts/core/layers.gd")
## A Curator's Key: a floating golden key on a small display stand. Walk into it to
## pick it up. Collect them all to unlock the vault.

signal collected(key: Node3D)

const Style = preload("res://scripts/dungeon/gallery_style.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const PICKUP_SOUND := preload("res://assets/sounds/key_pickup.wav")

var taken := false
var _key: Node3D
var _t := 0.0


func _ready() -> void:
	add_to_group("keys")
	_t = randf() * TAU
	# Display stand: dark marble with a gold top, and a glass-like cone of light.
	var stand := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.35
	cyl.bottom_radius = 0.45
	cyl.height = 0.8
	stand.mesh = cyl
	stand.material_override = Style.mat("dark_marble")
	stand.position.y = 0.4
	add_child(stand)
	var cap := MeshInstance3D.new()
	var cap_mesh := CylinderMesh.new()
	cap_mesh.top_radius = 0.42
	cap_mesh.bottom_radius = 0.42
	cap_mesh.height = 0.06
	cap.mesh = cap_mesh
	cap.material_override = Style.mat("gold")
	cap.position.y = 0.82
	add_child(cap)

	_key = Node3D.new()
	_key.position.y = 1.55
	add_child(_key)
	var bow := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.12
	torus.outer_radius = 0.2
	bow.mesh = torus
	bow.rotation.x = PI * 0.5
	bow.position.y = 0.3
	bow.material_override = Style.mat("gold_glow")
	_key.add_child(bow)
	var shaft := MeshInstance3D.new()
	var shaft_mesh := BoxMesh.new()
	shaft_mesh.size = Vector3(0.07, 0.6, 0.07)
	shaft.mesh = shaft_mesh
	shaft.material_override = Style.mat("gold_glow")
	_key.add_child(shaft)
	for i in 2:
		var tooth := MeshInstance3D.new()
		var tooth_mesh := BoxMesh.new()
		tooth_mesh.size = Vector3(0.16, 0.06, 0.06)
		tooth.mesh = tooth_mesh
		tooth.material_override = Style.mat("gold_glow")
		tooth.position = Vector3(0.1, -0.22 + i * 0.12, 0)
		_key.add_child(tooth)

	var light := OmniLight3D.new()
	light.light_color = Style.GOLD
	light.light_energy = 2.0
	light.omni_range = 6.0
	light.position.y = 1.6
	add_child(light)
	var beam := SpotLight3D.new()
	beam.light_color = Style.GOLD
	beam.light_energy = 6.0
	beam.spot_range = 9.0
	beam.spot_angle = 12.0
	beam.position.y = 7.0
	beam.rotation.x = -PI * 0.5
	add_child(beam)

	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = L.PHYS_PLAYER
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.4
	shape.shape = sphere
	shape.position.y = 1.2
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	if taken:
		return
	_t += delta
	_key.rotation.y += delta * 1.6
	_key.position.y = 1.55 + sin(_t * 2.0) * 0.12


func _on_body_entered(body: Node3D) -> void:
	if taken or not body.is_in_group("player"):
		return
	collect()


func collect() -> void:
	taken = true
	Fx.burst(self, _key.global_position, Style.GOLD, 40, 7.0, 0.1, 0.7)
	Sfx.play_3d(self, PICKUP_SOUND, _key.global_position, 0.0, 0.0)
	collected.emit(self)
	_key.visible = false
	for c in get_children():
		if c is Light3D:
			(c as Light3D).visible = false
