extends RefCounted
## Procedural nature pieces that hold up close with triplanar materials:
##   rock(pos, size, seed)      an irregular boulder: a sphere pushed in and out by noise,
##                              flattened, with a convex collision hull
##   dead_tree(pos, height)     a bare, crooked tree: tapered trunk and branches (2 levels)
## Real scanned models (Poly Haven) are used on top of these when they're in the project.

var root: Node3D
var ground: Callable
var rock_mat: Material
var bark_mat: Material
var rng := RandomNumberGenerator.new()
var _rock_meshes: Array[ArrayMesh] = []
var _rock_shapes: Array[Shape3D] = []


func _init(parent: Node3D, ground_fn: Callable, rock_material: Material, bark_material: Material, seed := 5) -> void:
	root = parent
	ground = ground_fn
	rock_mat = rock_material
	bark_mat = bark_material
	rng.seed = seed
	for i in 6:
		_rock_meshes.append(_make_rock_mesh(100 + i))
		_rock_shapes.append(_rock_meshes[i].create_convex_shape(true, true))


func _make_rock_mesh(seed: int) -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 20
	sm.rings = 12
	var arr := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.9
	noise.fractal_octaves = 3
	var cut := FastNoiseLite.new()
	cut.seed = seed * 3
	cut.frequency = 0.5
	for i in verts.size():
		var v := verts[i]
		var d := 1.0 + noise.get_noise_3dv(v * 1.3) * 0.35
		# Faceted: quantise a bit so it reads as fractured stone, not a blob.
		d += snappedf(cut.get_noise_3dv(v), 0.25) * 0.18
		v *= d
		v.y *= 0.62
		if v.y < -0.25:
			v.y = -0.25 + (v.y + 0.25) * 0.3   # flat-ish bottom that sinks into the ground
		verts[i] = v
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = null
	arr[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	var tmp := ArrayMesh.new()
	tmp.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	st.create_from(tmp, 0)
	st.deindex()
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


func rock(pos: Vector3, size: float, yaw := -1.0, collide := true) -> Node3D:
	var mi_idx := rng.randi() % _rock_meshes.size()
	var mesh: ArrayMesh = _rock_meshes[mi_idx]
	var body := StaticBody3D.new()
	var s := Vector3(size * rng.randf_range(0.8, 1.3), size * rng.randf_range(0.7, 1.1), size * rng.randf_range(0.8, 1.3))
	body.position = Vector3(pos.x, ground.call(pos.x, pos.z) + s.y * 0.12, pos.z)
	body.rotation = Vector3(rng.randf_range(-0.15, 0.15), yaw if yaw >= 0.0 else rng.randf() * TAU, rng.randf_range(-0.15, 0.15))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.scale = s
	mi.material_override = rock_mat
	mi.set_instance_shader_parameter("ground_y", body.position.y - s.y * 0.2)
	body.add_child(mi)
	if collide:
		var cs := CollisionShape3D.new()
		cs.shape = _rock_shapes[mi_idx]
		cs.scale = s
		body.add_child(cs)
	root.add_child(body)
	return body


func rock_cluster(center: Vector3, count: int, radius: float, size_range: Vector2) -> void:
	for i in count:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * radius
		rock(center + Vector3(cos(a) * r, 0, sin(a) * r), rng.randf_range(size_range.x, size_range.y))


## A bare, crooked dead tree: tapered segments that wander, with two levels of branches.
func dead_tree(pos: Vector3, height := 9.0) -> Node3D:
	var body := StaticBody3D.new()
	body.position = Vector3(pos.x, ground.call(pos.x, pos.z) - 0.3, pos.z)
	root.add_child(body)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk_r := height * 0.035
	_branch(st, Vector3.ZERO, Vector3(rng.randf_range(-0.15, 0.15), 1, rng.randf_range(-0.15, 0.15)).normalized(),
		height, trunk_r, 0)
	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = bark_mat
	mi.set_instance_shader_parameter("ground_y", body.position.y)
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = trunk_r * 1.1
	cap.height = height * 0.6
	cs.shape = cap
	cs.position = Vector3(0, height * 0.3, 0)
	body.add_child(cs)
	return body


func _branch(st: SurfaceTool, start: Vector3, dir: Vector3, length: float, radius: float, depth: int) -> void:
	var segs := 5 if depth == 0 else 3
	var p := start
	var d := dir
	var r := radius
	var seg_len := length / segs
	for i in segs:
		var next_d := (d + Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(-0.05, 0.15), rng.randf_range(-0.25, 0.25))).normalized()
		var q := p + next_d * seg_len
		var r2 := r * 0.78
		_tube(st, p, q, r, r2)
		if depth < 2 and i >= (1 if depth == 0 else 0) and rng.randf() < (0.75 if depth == 0 else 0.5):
			var side := next_d.cross(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))).normalized()
			var bd := (next_d * 0.5 + side + Vector3.UP * rng.randf_range(0.0, 0.6)).normalized()
			_branch(st, q, bd, length * rng.randf_range(0.3, 0.5), r2 * 0.6, depth + 1)
		p = q
		d = next_d
		r = r2


func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	var n := 7
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var o0 := u * cos(a0) + v * sin(a0)
		var o1 := u * cos(a1) + v * sin(a1)
		var p00 := a + o0 * ra
		var p01 := a + o1 * ra
		var p10 := b + o0 * rb
		var p11 := b + o1 * rb
		st.set_uv(Vector2(float(i) / n, 0)); st.add_vertex(p00)
		st.set_uv(Vector2(float(i + 1) / n, 0)); st.add_vertex(p01)
		st.set_uv(Vector2(float(i + 1) / n, 1)); st.add_vertex(p11)
		st.set_uv(Vector2(float(i) / n, 0)); st.add_vertex(p00)
		st.set_uv(Vector2(float(i + 1) / n, 1)); st.add_vertex(p11)
		st.set_uv(Vector2(float(i) / n, 1)); st.add_vertex(p10)
