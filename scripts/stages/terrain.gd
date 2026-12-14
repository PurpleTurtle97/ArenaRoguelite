extends Node3D
## Heightfield terrain built in code from two functions:
##   height_fn(x, z) -> float              ground height (metres) at a world point
##   paint_fn(x, z, h, slope) -> Color      splat weights: r = mud, g = rock, b = path, a = moss
## Builds square mesh chunks (for culling), a HeightMapShape3D for collision, and answers
## height / normal / slope queries for placing things on the ground.
## The material (terrain.gdshader) blends the textures by those weights and by slope.

@export var size := 420.0       # metres across (square, centred on the node)
@export var step := 1.0         # metres between height samples
@export var chunk := 60.0       # metres per mesh chunk

var height_fn: Callable
var paint_fn: Callable
var heights := PackedFloat32Array()
var n := 0                      # samples per side
var _half := 0.0


func build(material: Material) -> void:
	n = int(round(size / step)) + 1
	_half = size * 0.5
	heights.resize(n * n)
	for iz in n:
		for ix in n:
			heights[iz * n + ix] = height_fn.call(-_half + ix * step, -_half + iz * step)
	_build_meshes(material)
	_build_collision()


func height_at(x: float, z: float) -> float:
	var fx := clampf((x + _half) / step, 0.0, n - 1.001)
	var fz := clampf((z + _half) / step, 0.0, n - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var a := heights[iz * n + ix]
	var b := heights[iz * n + ix + 1]
	var c := heights[(iz + 1) * n + ix]
	var d := heights[(iz + 1) * n + ix + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func normal_at(x: float, z: float) -> Vector3:
	var e := step
	var hx := height_at(x + e, z) - height_at(x - e, z)
	var hz := height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()


func slope_at(x: float, z: float) -> float:
	return 1.0 - normal_at(x, z).y


func _build_meshes(material: Material) -> void:
	var per := int(round(chunk / step))
	var chunks := int(ceil(float(n - 1) / per))
	for cz in chunks:
		for cx in chunks:
			var x0 := cx * per
			var z0 := cz * per
			var x1 := mini(x0 + per, n - 1)
			var z1 := mini(z0 + per, n - 1)
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for iz in range(z0, z1 + 1):
				for ix in range(x0, x1 + 1):
					var x := -_half + ix * step
					var z := -_half + iz * step
					var h := heights[iz * n + ix]
					var nrm := normal_at(x, z)
					st.set_color(paint_fn.call(x, z, h, 1.0 - nrm.y))
					st.set_normal(nrm)
					st.set_uv(Vector2(x, z))
					st.add_vertex(Vector3(x, h, z))
			var w := x1 - x0 + 1
			for iz in range(z1 - z0):
				for ix in range(x1 - x0):
					var i := iz * w + ix
					st.add_index(i)
					st.add_index(i + 1)
					st.add_index(i + w)
					st.add_index(i + 1)
					st.add_index(i + w + 1)
					st.add_index(i + w)
			st.generate_tangents()
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [cx, cz]
			mi.mesh = st.commit()
			mi.material_override = material
			add_child(mi)


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	add_child(body)
	var shape := HeightMapShape3D.new()
	shape.map_width = n
	shape.map_depth = n
	shape.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(step, 1.0, step)  # HeightMapShape3D samples are 1 unit apart
	body.add_child(cs)
