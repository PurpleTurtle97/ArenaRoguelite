@tool
extends Node3D
## Builds the greybox arena from the numbers below: a square floor, four walls,
## a doorway with a sliding door in each cardinal direction, and a short dead-end
## corridor behind each door (placeholders for exits to future stages).
##
## Runs in the editor too (@tool), so changing a number in the Inspector rebuilds it.
## The generated pieces are not saved in the scene; they are rebuilt every time.

const DOOR_SCENE := preload("res://scenes/door.tscn")

## name, rotation around Y (degrees), door colour. Each side is built as if it
## were the north side, then rotated into place.
const SIDES := [
	{"name": "NORTH", "angle": 0.0, "color": Color(0.85, 0.25, 0.2)},
	{"name": "EAST", "angle": -90.0, "color": Color(0.95, 0.7, 0.15)},
	{"name": "SOUTH", "angle": 180.0, "color": Color(0.2, 0.6, 0.9)},
	{"name": "WEST", "angle": 90.0, "color": Color(0.3, 0.8, 0.35)},
]

@export var arena_size := 80.0:
	set(value):
		arena_size = value
		_queue_rebuild()
@export var wall_height := 8.0:
	set(value):
		wall_height = value
		_queue_rebuild()
@export var wall_thickness := 1.0:
	set(value):
		wall_thickness = value
		_queue_rebuild()
@export var door_width := 4.0:
	set(value):
		door_width = value
		_queue_rebuild()
@export var door_height := 5.0:
	set(value):
		door_height = value
		_queue_rebuild()
@export var corridor_length := 14.0:
	set(value):
		corridor_length = value
		_queue_rebuild()

var _generated: Node3D
var _rebuild_pending := false


func _ready() -> void:
	_rebuild()


func _queue_rebuild() -> void:
	if not is_node_ready() or _rebuild_pending:
		return
	_rebuild_pending = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_pending = false
	if _generated:
		remove_child(_generated)
		_generated.queue_free()
	_generated = Node3D.new()
	_generated.name = "Generated"
	add_child(_generated)

	var floor_mat := _grid_material(Color(0.2, 0.2, 0.25), Color(0.16, 0.16, 0.2), 4.0)
	var wall_mat := _grid_material(Color(0.28, 0.28, 0.34), Color(0.24, 0.24, 0.3), 4.0)
	var corridor_mat := _grid_material(Color(0.2, 0.2, 0.25), Color(0.17, 0.17, 0.21), 2.0)

	# Floor (top surface at y = 0), extended under the walls.
	var floor_size := arena_size + wall_thickness * 2.0
	_add_box(_generated, Vector3(floor_size, 1.0, floor_size), Vector3(0, -0.5, 0), floor_mat)

	# Glowing ring in the middle of the floor.
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 5.8
	torus.outer_radius = 6.0
	torus.rings = 64
	ring.mesh = torus
	ring.material_override = _neon(Color(0.55, 0.2, 1.0), 3.0)
	ring.position.y = 0.02
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_generated.add_child(ring)

	for side in SIDES:
		var pivot := Node3D.new()
		pivot.name = side["name"].capitalize()
		pivot.rotation.y = deg_to_rad(side["angle"])
		_generated.add_child(pivot)
		_build_side(pivot, side["name"], side["color"], wall_mat, corridor_mat)


## Builds one side in "north" coordinates: the wall runs along X at z = -arena_size/2.
func _build_side(pivot: Node3D, side_name: String, color: Color, wall_mat: Material, corridor_mat: Material) -> void:
	var half := arena_size * 0.5
	var t := wall_thickness
	var wall_z := -(half + t * 0.5)

	# Wall pieces either side of the doorway (they run past the corners to close them).
	var outer := half + t
	var seg_len := outer - door_width * 0.5
	var seg_x := (outer + door_width * 0.5) * 0.5
	for s in [-1.0, 1.0]:
		_add_box(pivot, Vector3(seg_len, wall_height, t), Vector3(s * seg_x, wall_height * 0.5, wall_z), wall_mat)

	# Neon trim along the inside of the wall: purple at the base, cyan along the top.
	var inner_z := -half + 0.03
	var purple := _neon(Color(0.55, 0.2, 1.0), 4.0)
	var cyan := _neon(Color(0.1, 0.75, 1.0), 3.0)
	var strip_len := half - door_width * 0.5 - 0.4
	var strip_x := (half + door_width * 0.5 + 0.4) * 0.5
	for s in [-1.0, 1.0]:
		_add_strip(pivot, Vector3(strip_len, 0.1, 0.06), Vector3(s * strip_x, 0.18, inner_z), purple)
		_add_strip(pivot, Vector3(strip_len, 0.08, 0.06), Vector3(s * strip_x, wall_height - 0.25, inner_z), cyan)
		var lamp_pool := OmniLight3D.new()
		lamp_pool.light_color = Color(0.55, 0.25, 1.0) if s < 0.0 else Color(0.15, 0.7, 1.0)
		lamp_pool.light_energy = 2.0
		lamp_pool.omni_range = 16.0
		lamp_pool.position = Vector3(s * half * 0.5, wall_height - 1.5, -half + 1.5)
		pivot.add_child(lamp_pool)

	# Glowing frame around the doorway in the door's colour.
	var frame := _neon(color, 3.0)
	for s in [-1.0, 1.0]:
		_add_strip(pivot, Vector3(0.12, door_height, 0.08), Vector3(s * (door_width * 0.5 + 0.08), door_height * 0.5, inner_z + 0.01), frame)
	_add_strip(pivot, Vector3(door_width + 0.28, 0.12, 0.08), Vector3(0, door_height + 0.06, inner_z + 0.01), frame)

	# Lintel above the doorway.
	var lintel_h := wall_height - door_height
	_add_box(pivot, Vector3(door_width, lintel_h, t), Vector3(0, door_height + lintel_h * 0.5, wall_z), wall_mat)

	# The door itself.
	var door := DOOR_SCENE.instantiate() as Node3D
	door.name = "Door"
	door.set("door_name", side_name)
	door.set("door_color", color)
	door.position = Vector3(0, 0, wall_z)
	pivot.add_child(door)

	# Dead-end corridor behind the door.
	var cw := door_width + 2.0
	var ch := door_height + 0.5
	var start_z := -(half + t)
	var mid_z := start_z - corridor_length * 0.5
	var end_z := start_z - corridor_length
	_add_box(pivot, Vector3(cw + t * 2.0, 1.0, corridor_length), Vector3(0, -0.5, mid_z), corridor_mat)
	for s in [-1.0, 1.0]:
		_add_box(pivot, Vector3(t, ch, corridor_length), Vector3(s * (cw + t) * 0.5, ch * 0.5, mid_z), corridor_mat)
	_add_box(pivot, Vector3(cw + t * 2.0, ch, t), Vector3(0, ch * 0.5, end_z - t * 0.5), corridor_mat)
	_add_box(pivot, Vector3(cw + t * 2.0, t, corridor_length + t), Vector3(0, ch + t * 0.5, mid_z - t * 0.5), corridor_mat)

	var lamp := OmniLight3D.new()
	lamp.light_color = color.lightened(0.3)
	lamp.light_energy = 1.5
	lamp.omni_range = corridor_length
	lamp.position = Vector3(0, ch - 0.6, mid_z)
	pivot.add_child(lamp)

	var note := Label3D.new()
	note.text = "%s EXIT\n(next stage goes here)" % side_name
	note.font_size = 48
	note.outline_size = 12
	note.position = Vector3(0, 2.5, end_z + 0.05)
	pivot.add_child(note)


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos

	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)

	var box := BoxMesh.new()
	box.size = size
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	mesh.material_override = mat
	body.add_child(mesh)

	parent.add_child(body)
	return body


## A thin glowing strip (no collision).
func _add_strip(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var box := BoxMesh.new()
	box.size = size
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	mesh.material_override = mat
	mesh.position = pos
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)


func _neon(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


## A checkerboard "dev texture" projected in world space, so every surface gets
## the same scale of squares no matter its size. One pattern repeat = tile_metres.
func _grid_material(a: Color, b: Color, tile_metres: float) -> StandardMaterial3D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	var line := a.darkened(0.25)
	for y in 64:
		for x in 64:
			var c := b if ((x < 32) != (y < 32)) else a
			if x == 0 or y == 0 or x == 32 or y == 32:
				c = line
			img.set_pixel(x, y, c)
	img.generate_mipmaps()

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE / tile_metres
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.roughness = 0.75
	return mat
