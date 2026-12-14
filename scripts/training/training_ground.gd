extends Node3D
## Training Ground: a big open space for testing characters and builds (not a level).
## 160 x 160 m of neutral concrete with tall walls to wall-run on, pillars, raised
## platforms with ramps, and an open middle. Built in code from a fixed layout.

const SIZE := 160.0
const WALL_HEIGHT := 12.0

var _body: StaticBody3D
var _mat_floor: StandardMaterial3D
var _mat_block: StandardMaterial3D
var _mat_accent: StandardMaterial3D


func _ready() -> void:
	_mat_floor = StandardMaterial3D.new()
	_mat_floor.albedo_texture = _grid_texture(Color(0.5, 0.5, 0.52), Color(0.36, 0.36, 0.38))
	_mat_floor.uv1_triplanar = true
	_mat_floor.uv1_world_triplanar = true
	_mat_floor.uv1_scale = Vector3.ONE * 0.25
	_mat_floor.roughness = 0.9
	_mat_block = StandardMaterial3D.new()
	_mat_block.albedo_texture = _grid_texture(Color(0.68, 0.68, 0.7), Color(0.55, 0.55, 0.58))
	_mat_block.uv1_triplanar = true
	_mat_block.uv1_world_triplanar = true
	_mat_block.uv1_scale = Vector3.ONE * 0.5
	_mat_block.roughness = 0.85
	_mat_accent = StandardMaterial3D.new()
	_mat_accent.albedo_color = Color(1.0, 0.55, 0.15)
	_mat_accent.emission_enabled = true
	_mat_accent.emission = Color(1.0, 0.5, 0.1)
	_mat_accent.emission_energy_multiplier = 0.6

	_body = StaticBody3D.new()
	_body.name = "Geometry"
	add_child(_body)

	var half := SIZE * 0.5
	_box(Vector3(SIZE, 1.0, SIZE), Vector3(0, -0.5, 0), _mat_floor)
	for s in [-1, 1]:
		_box(Vector3(SIZE + 2.0, WALL_HEIGHT, 1.0), Vector3(0, WALL_HEIGHT * 0.5, s * (half + 0.5)), _mat_block)
		_box(Vector3(1.0, WALL_HEIGHT, SIZE + 2.0), Vector3(s * (half + 0.5), WALL_HEIGHT * 0.5, 0), _mat_block)
	# Orange stripe along the base of the outer walls.
	for s in [-1, 1]:
		_box(Vector3(SIZE, 0.4, 0.1), Vector3(0, 1.0, s * (half - 0.05)), _mat_accent, false)
		_box(Vector3(0.1, 0.4, SIZE), Vector3(s * (half - 0.05), 1.0, 0), _mat_accent, false)

	# Ring of tall wall-run walls around the middle.
	for i in 8:
		var a := i * TAU / 8.0 + PI / 8.0
		var p := Vector3(cos(a), 0, sin(a)) * 34.0
		var wall := _box(Vector3(18.0, 8.0, 1.0), p + Vector3(0, 4.0, 0), _mat_block)
		wall.rotation.y = -a + PI * 0.5
		_rotate_last_shape(wall.rotation.y)
		var stripe := _box(Vector3(18.0, 0.25, 1.06), p + Vector3(0, 7.6, 0), _mat_accent, false)
		stripe.rotation.y = wall.rotation.y

	# Pillars and a few wall pairs further out (corridors to chain wall jumps through).
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 14:
		var a := rng.randf() * TAU
		var r := rng.randf_range(48.0, 70.0)
		var p := Vector3(cos(a), 0, sin(a)) * r
		var h := rng.randf_range(6.0, 12.0)
		_box(Vector3(3.0, h, 3.0), p + Vector3(0, h * 0.5, 0), _mat_block)
		_box(Vector3(3.06, 0.25, 3.06), p + Vector3(0, h - 0.4, 0), _mat_accent, false)
	for i in 4:
		var a := i * TAU / 4.0
		var p := Vector3(cos(a), 0, sin(a)) * 58.0
		var along := Vector3(-sin(a), 0, cos(a))
		for s in [-1, 1]:
			var wp: Vector3 = p + along * s * 3.5
			var w := _box(Vector3(1.0, 9.0, 20.0), wp + Vector3(0, 4.5, 0), _mat_block)
			w.rotation.y = -a
			_rotate_last_shape(w.rotation.y)

	# Raised platforms with ramps up to them.
	for i in 4:
		var a := i * TAU / 4.0 + PI / 4.0
		var p := Vector3(cos(a), 0, sin(a)) * 56.0
		_box(Vector3(12.0, 3.0, 12.0), p + Vector3(0, 1.5, 0), _mat_block)
		_box(Vector3(12.06, 0.2, 12.06), p + Vector3(0, 2.95, 0), _mat_accent, false)
		var inward := -Vector3(cos(a), 0, sin(a))
		var ramp_center := p + inward * 11.0 + Vector3(0, 1.45, 0)
		var ramp := _box(Vector3(5.0, 0.5, 10.6), ramp_center, _mat_block)
		ramp.basis = Basis.looking_at(-inward, Vector3.UP) * Basis(Vector3.RIGHT, atan2(3.0, 10.0))
		var shape := _body.get_child(_body.get_child_count() - 1) as CollisionShape3D
		shape.basis = ramp.basis


func _box(size: Vector3, pos: Vector3, mat: Material, collide := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	_body.add_child(mi)
	if collide:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		shape.position = pos
		_body.add_child(shape)
	return mi


func _rotate_last_shape(yaw: float) -> void:
	var shape := _body.get_child(_body.get_child_count() - 1) as CollisionShape3D
	shape.rotation.y = yaw


func _grid_texture(base: Color, line: Color) -> Texture2D:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.08
	for y in size:
		for x in size:
			var c := base.lerp(base.darkened(0.15), noise.get_noise_2d(x, y) * 0.5 + 0.5)
			if x % 64 < 2 or y % 64 < 2:
				c = line
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
