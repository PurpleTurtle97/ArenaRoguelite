extends Node3D
## A gilded treasure chest. Look at it and press F to open: the lid swings up and it
## gives you an item. Front faces -Z.

signal opened(chest: Node3D)

const Style = preload("res://scripts/dungeon/gallery_style.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const OPEN_SOUND := preload("res://assets/sounds/chest_open.wav")

var is_open := false
var _lid: Node3D
var _glow: OmniLight3D


func _ready() -> void:
	add_to_group("chests")
	var body := StaticBody3D.new()
	add_child(body)
	_part(body, Vector3(1.3, 0.7, 0.85), Vector3(0, 0.35, 0), "wood", true)
	for x in [-0.6, 0.6]:
		_part(body, Vector3(0.1, 0.72, 0.88), Vector3(x, 0.36, 0), "gold", false)
	_part(body, Vector3(1.32, 0.08, 0.87), Vector3(0, 0.05, 0), "gold", false)
	_lid = Node3D.new()
	_lid.position = Vector3(0, 0.7, 0.42)  # hinge at the back
	add_child(_lid)
	_part(_lid, Vector3(1.3, 0.3, 0.85), Vector3(0, 0.15, -0.42), "wood", false)
	_part(_lid, Vector3(1.34, 0.08, 0.88), Vector3(0, 0.3, -0.42), "gold", false)
	_part(_lid, Vector3(0.2, 0.22, 0.06), Vector3(0, 0.0, -0.86), "gold", false)  # lock plate
	_glow = OmniLight3D.new()
	_glow.light_color = Style.GOLD
	_glow.light_energy = 0.0
	_glow.omni_range = 4.0
	_glow.position = Vector3(0, 1.0, 0)
	add_child(_glow)
	# A faint glint so chests can be spotted in dim rooms.
	var hint := OmniLight3D.new()
	hint.light_color = Style.GOLD
	hint.light_energy = 0.6
	hint.omni_range = 3.0
	hint.position = Vector3(0, 1.4, -0.8)
	add_child(hint)

	var zone := Area3D.new()
	zone.monitoring = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.5, 1.3, 1.1)
	shape.shape = box
	shape.position.y = 0.6
	zone.add_child(shape)
	add_child(zone)


func _part(parent: Node3D, size: Vector3, pos: Vector3, material: String, collide: bool) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = Style.mat(material)
	mi.position = pos
	parent.add_child(mi)
	if collide:
		var shape := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = size
		shape.shape = b
		shape.position = pos
		parent.add_child(shape)


func get_prompt() -> String:
	return "" if is_open else "[F]  Open the chest"


func interact() -> void:
	if not is_open:
		open()


func open() -> void:
	is_open = true
	var tw := create_tween()
	tw.tween_property(_lid, "rotation:x", deg_to_rad(-110.0), 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_glow.light_energy = 3.0
	create_tween().tween_property(_glow, "light_energy", 0.6, 1.5)
	Fx.burst(self, global_position + Vector3(0, 0.9, 0), Style.GOLD, 40, 6.0, 0.08, 0.8)
	Sfx.play_3d(self, OPEN_SOUND, global_position, 0.0, 0.03)
	opened.emit(self)
