extends Node3D
const L = preload("res://scripts/core/layers.gd")
## The Curator's Vault: the way out of a floor. A tall gilded door set into a wall,
## with one socket per key. Sealed until every key is found; then press F to open it
## and walk into the light to reach the next wing. Its front faces -Z.

signal opened
signal entered

const Style = preload("res://scripts/dungeon/gallery_style.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const OPEN_SOUND := preload("res://assets/sounds/vault_open.wav")

const WIDTH := 6.0
const HEIGHT := 5.2

var keys_have := 0
var keys_need := 3
var is_open := false
var _sockets: Array[MeshInstance3D] = []
var _panels: Array[Node3D] = []
var _portal: MeshInstance3D
var _ring: MeshInstance3D
var _portal_light: OmniLight3D
var _enter_area: Area3D
var _socket_on: StandardMaterial3D
var _socket_off: StandardMaterial3D


func _ready() -> void:
	add_to_group("vault")
	var body := StaticBody3D.new()
	add_child(body)
	# Gilded frame.
	for s in [-1, 1]:
		_part(body, Vector3(0.7, HEIGHT + 0.6, 0.9), Vector3(s * (WIDTH * 0.5 + 0.35), (HEIGHT + 0.6) * 0.5, -0.4), "gold")
	_part(body, Vector3(WIDTH + 2.2, 0.9, 1.1), Vector3(0, HEIGHT + 0.75, -0.45), "gold")
	_part(null, Vector3(WIDTH, HEIGHT, 0.2), Vector3(0, HEIGHT * 0.5, 0.0), "ceiling")  # dark recess

	# Light from beyond, shown when open.
	_portal = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(WIDTH - 0.2, HEIGHT - 0.1)
	_portal.mesh = quad
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.9, 0.7)
	_portal.material_override = glow
	_portal.position = Vector3(0, HEIGHT * 0.5, -0.12)
	_portal.rotation.y = PI  # quad faces +Z by default; face into the room (-Z)
	_portal.visible = false
	add_child(_portal)
	_portal_light = OmniLight3D.new()
	_portal_light.light_color = Color(1.0, 0.85, 0.6)
	_portal_light.light_energy = 4.0
	_portal_light.omni_range = 14.0
	_portal_light.position = Vector3(0, HEIGHT * 0.5, -1.5)
	_portal_light.visible = false
	add_child(_portal_light)

	# Two door panels hinged at the outer edges.
	_socket_on = Style.mat("gold_glow").duplicate() as StandardMaterial3D
	_socket_off = StandardMaterial3D.new()
	_socket_off.albedo_color = Color(0.08, 0.06, 0.05)
	for s in [-1, 1]:
		var hinge := AnimatableBody3D.new()
		hinge.sync_to_physics = false  # follow the vault when it's placed
		hinge.position = Vector3(s * WIDTH * 0.5, 0, -0.35)
		add_child(hinge)
		var panel_center := Vector3(-s * WIDTH * 0.25, HEIGHT * 0.5, 0)
		_part(hinge, Vector3(WIDTH * 0.5 - 0.05, HEIGHT, 0.3), panel_center, "gold")
		# Two dark marble insets per door, with a gold band between them.
		for y in [-1, 1]:
			_part(hinge, Vector3(WIDTH * 0.5 - 0.9, HEIGHT * 0.5 - 0.9, 0.34), panel_center + Vector3(0, y * HEIGHT * 0.25, 0), "dark_marble", false)
		_panels.append(hinge)

	# Lock ring with one socket per key, across the middle of the doors.
	var ring := MeshInstance3D.new()
	_ring = ring
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.1
	ring.mesh = torus
	ring.rotation.x = PI * 0.5
	ring.material_override = Style.mat("gold")
	ring.position = Vector3(0, HEIGHT * 0.5 + 0.3, -0.55)
	add_child(ring)
	set_key_count(keys_have, keys_need)

	var sign := Label3D.new()
	sign.text = "THE CURATOR'S VAULT"
	sign.outline_size = 16
	sign.modulate = Style.GOLD
	sign.font_size = 96
	sign.position = Vector3(0, HEIGHT + 0.75, -1.02)
	sign.rotation.y = PI
	add_child(sign)

	# Lit from above so it stands out in the dark room.
	var spot := SpotLight3D.new()
	spot.light_color = Color(1.0, 0.82, 0.55)
	spot.light_energy = 9.0
	spot.spot_range = 14.0
	spot.spot_angle = 40.0
	spot.position = Vector3(0, HEIGHT + 1.2, -4.0)
	spot.rotation.y = PI
	spot.rotation.x = deg_to_rad(-44.0)  # aimed at the middle of the doors
	add_child(spot)
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.8, 0.55)
	fill.light_energy = 1.2
	fill.omni_range = 7.0
	fill.position = Vector3(0, HEIGHT * 0.5, -2.5)
	add_child(fill)

	# F to open (the player's look ray hits this).
	var zone := Area3D.new()
	zone.monitoring = false
	var zshape := CollisionShape3D.new()
	var zbox := BoxShape3D.new()
	zbox.size = Vector3(WIDTH, HEIGHT, 1.0)
	zshape.shape = zbox
	zshape.position = Vector3(0, HEIGHT * 0.5, -0.8)
	zone.add_child(zshape)
	add_child(zone)

	# Walk into the light.
	_enter_area = Area3D.new()
	_enter_area.collision_layer = 0
	_enter_area.collision_mask = L.PHYS_PLAYER
	_enter_area.monitoring = false
	var eshape := CollisionShape3D.new()
	var ebox := BoxShape3D.new()
	ebox.size = Vector3(WIDTH - 0.6, HEIGHT, 1.2)
	eshape.shape = ebox
	eshape.position = Vector3(0, HEIGHT * 0.5, -0.6)
	_enter_area.add_child(eshape)
	add_child(_enter_area)
	_enter_area.body_entered.connect(_on_enter)


func _part(parent: Node3D, size: Vector3, pos: Vector3, material: String, collide := true) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = Style.mat(material)
	mi.position = pos
	(parent if parent else self).add_child(mi)
	if collide and parent:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		shape.position = pos
		parent.add_child(shape)


func set_key_count(have: int, need: int) -> void:
	keys_have = have
	keys_need = need
	for s in _sockets:
		s.queue_free()
	_sockets.clear()
	for i in need:
		var socket := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.2
		sphere.height = 0.4
		socket.mesh = sphere
		var a := PI * 0.5 + (i - (need - 1) * 0.5) * 0.9
		socket.position = Vector3(cos(a) * 1.0, HEIGHT * 0.5 + 0.3 + sin(a) * 1.0, -0.6)
		socket.material_override = _socket_on if i < have else _socket_off
		add_child(socket)
		_sockets.append(socket)


func is_unlocked() -> bool:
	return keys_have >= keys_need


func get_prompt() -> String:
	if is_open:
		return ""
	if not is_unlocked():
		return "The vault is sealed  -  Curator's Keys %d / %d" % [keys_have, keys_need]
	return "[F]  Open the vault"


func interact() -> void:
	if is_open or not is_unlocked():
		return
	open()


func open() -> void:
	is_open = true
	Sfx.play_3d(self, OPEN_SOUND, global_position + Vector3(0, 3, 0), 2.0, 0.0)
	var tw := create_tween().set_parallel(true)
	for i in _panels.size():
		var s := 1.0 if i == 0 else -1.0  # both swing into the room
		tw.tween_property(_panels[i], "rotation:y", s * deg_to_rad(105.0), 1.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_portal.visible = true
	_ring.visible = false
	for socket in _sockets:
		socket.visible = false
	_portal_light.visible = true
	Fx.burst(self, global_position + Vector3(0, 3, 0) - global_transform.basis.z, Style.GOLD, 60, 8.0, 0.12, 1.0)
	_enter_area.monitoring = true
	opened.emit()


func _on_enter(body: Node3D) -> void:
	if is_open and body.is_in_group("player"):
		entered.emit()
