extends RefCounted
## Ruins kit: builds weathered stone structures out of blocks, with collision, sitting on
## the terrain. Everything is a few metres of real geometry so it can be climbed, wall-run
## and fought around. Used by stages; materials come from the stage (stone / wood).
##
##   wall(a, b, height, thick, broken)       a broken wall from a to b (jagged top)
##   pillar(pos, radius, height)              a column (square or round), maybe snapped
##   aqueduct(points, deck_y, deck_w)         piers + arches + a walkable channel on top (level)
##   house(center, size, yaw, damage)         four walls with a door and windows, half a roof
##   stairs(from, to, width)                  steps between two points
##   block(pos, size, yaw)                    one stone block (rubble, steps, plinths)

var root: Node3D
var ground: Callable          # func(x, z) -> float
var stone: Material
var stone_dark: Material
var wood: Material
var rng := RandomNumberGenerator.new()
var walls_for_running: Array[Node3D] = []   # tall flat faces worth wall-running on


func _init(parent: Node3D, ground_fn: Callable, stone_mat: Material, wood_mat: Material, seed := 1) -> void:
	root = parent
	ground = ground_fn
	stone = stone_mat
	stone_dark = stone_mat
	wood = wood_mat
	rng.seed = seed


## One solid block with collision. pos = centre of its base (y = bottom).
func block(pos: Vector3, size: Vector3, yaw := 0.0, mat: Material = null, tilt := Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos + Vector3(0, size.y * 0.5, 0)
	body.rotation = Vector3(tilt.x, yaw, tilt.z)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat if mat else stone
	mi.set_instance_shader_parameter("ground_y", pos.y + 0.4)
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	body.add_child(cs)
	root.add_child(body)
	return body


func _gy(x: float, z: float) -> float:
	return ground.call(x, z)


## A wall from a to b (xz; y from the ground), built in segments 1.2-2.4 m long whose tops
## step up and down (broken = 0 intact .. 1 badly broken). Low point of the ground under
## each segment is used, so walls never float.
func wall(a: Vector3, b: Vector3, height: float, thick := 0.9, broken := 0.4, mat: Material = null) -> void:
	var d := Vector3(b.x - a.x, 0, b.z - a.z)
	var length := d.length()
	if length < 0.1:
		return
	var dir := d / length
	var yaw := atan2(-dir.z, dir.x)
	var t := 0.0
	while t < length - 0.05:
		var seg := minf(rng.randf_range(1.2, 2.4), length - t)
		var mid := a + dir * (t + seg * 0.5)
		var gy := minf(_gy(a.x + dir.x * t, a.z + dir.z * t), _gy(a.x + dir.x * (t + seg), a.z + dir.z * (t + seg)))
		var h := height * (1.0 - broken * rng.randf() * rng.randf() * 1.3)
		if rng.randf() < broken * 0.25:
			h *= rng.randf_range(0.15, 0.4)  # a big gap
		h = maxf(h, 0.6)
		var side := Vector3(-dir.z, 0, dir.x) * rng.randf_range(-0.06, 0.06)
		var b2 := block(Vector3(mid.x, gy - 0.4, mid.z) + side, Vector3(seg + 0.04, h + 0.4, thick * rng.randf_range(0.88, 1.08)),
			yaw + rng.randf_range(-0.035, 0.035), mat)
		if h > 3.0:
			walls_for_running.append(b2)
		# Ragged top: a smaller stone course or two stepping up/down.
		if h > 1.2 and rng.randf() < 0.6:
			var l2 := seg * rng.randf_range(0.35, 0.75)
			var off := dir * rng.randf_range(-(seg - l2) * 0.5, (seg - l2) * 0.5)
			var h2 := rng.randf_range(0.25, 0.6)
			block(Vector3(mid.x, gy + h, mid.z) + off, Vector3(l2, h2, thick * rng.randf_range(0.7, 0.95)), yaw + rng.randf_range(-0.06, 0.06), mat)
			if rng.randf() < 0.4:
				block(Vector3(mid.x, gy + h + h2, mid.z) + off * 0.5, Vector3(l2 * 0.5, rng.randf_range(0.25, 0.5), thick * 0.65), yaw, mat)
		# Fallen stones at the foot of broken bits.
		if h < height * 0.6 and rng.randf() < 0.7:
			for k in rng.randi_range(1, 3):
				var off := Vector3(rng.randf_range(-1.6, 1.6), 0, rng.randf_range(-1.6, 1.6))
				var p := mid + off
				var s := rng.randf_range(0.35, 0.8)
				block(Vector3(p.x, _gy(p.x, p.z) - 0.1, p.z), Vector3(s * 1.4, s, s), rng.randf() * TAU, mat,
					Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)))
		t += seg


func pillar(pos: Vector3, radius := 0.6, height := 6.0, snapped := false, mat: Material = null) -> void:
	var gy := _gy(pos.x, pos.z)
	var h := height * (rng.randf_range(0.3, 0.7) if snapped else 1.0)
	block(Vector3(pos.x, gy - 0.3, pos.z), Vector3(radius * 2.6, 0.7, radius * 2.6), rng.randf() * 0.2, mat)  # plinth
	var body := StaticBody3D.new()
	body.position = Vector3(pos.x, gy + 0.4 + h * 0.5, pos.z)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius * 0.92
	cm.bottom_radius = radius
	cm.height = h
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = mat if mat else stone
	mi.set_instance_shader_parameter("ground_y", gy)
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = radius
	sh.height = h
	cs.shape = sh
	body.add_child(cs)
	root.add_child(body)
	if not snapped:
		block(Vector3(pos.x, gy + 0.4 + h, pos.z), Vector3(radius * 2.4, 0.5, radius * 2.4), 0.0, mat)  # capital
	else:
		# The broken-off drum lies nearby.
		var a := rng.randf() * TAU
		var p := pos + Vector3(cos(a), 0, sin(a)) * (radius * 2.5 + 1.0)
		var drum := block(Vector3(p.x, _gy(p.x, p.z) - 0.1, p.z), Vector3(radius * 1.8, radius * 1.8, height * 0.35), a, mat)
		drum.rotation.x = 0.05


## Aqueduct along a polyline: one arched bay every `span` metres (real round-headed
## openings, half-piers built into each bay), a deck on top with low channel walls you can
## run along. Collapsed bays leave two broken pier stubs and rubble (jump the gap or
## wall-run the stubs). deck_y is the world height of the deck (level); bays get taller
## where the ground drops. collapsed = bay indices along the whole run, from 1.
func aqueduct(points: Array, deck_y: float, deck_w := 4.0, span := 9.0, collapsed: Array = []) -> void:
	var idx := 0
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var d := Vector3(b.x - a.x, 0, b.z - a.z)
		var n := maxi(1, int(round(d.length() / span)))
		var dir := d.normalized()
		var yaw := atan2(-dir.z, dir.x)
		var step := d.length() / n
		for k in n:
			idx += 1
			var c := a + dir * ((k + 0.5) * step)
			var low := INF
			for t in [0.0, 0.25, 0.5, 0.75, 1.0]:
				var q: Vector3 = a + dir * ((k + float(t)) * step)
				low = minf(low, _gy(q.x, q.z))
			var bottom := low - 1.0
			var h := deck_y - bottom
			if idx in collapsed:
				# Two broken pier stubs and rubble between them.
				for side in [-1, 1]:
					var sp: Vector3 = c + dir * float(side) * (step * 0.5 - 0.55)
					var sh := h * rng.randf_range(0.45, 0.85)
					block(Vector3(sp.x, bottom, sp.z), Vector3(1.1, sh, deck_w), yaw, stone)
				for r in 6:
					var q := c + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))
					var s := rng.randf_range(0.6, 1.4)
					block(Vector3(q.x, _gy(q.x, q.z) - 0.2, q.z), Vector3(s * 1.6, s, s * 1.2), rng.randf() * TAU, stone,
						Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4)))
				continue
			var r := step * 0.5 - 1.1
			var spring := maxf(h - r - 2.2, 0.4)
			var body := arch(Vector3(c.x, bottom, c.z), yaw, step + 0.02, h, deck_w, r, spring)
			walls_for_running.append(body)
			# Deck and channel walls.
			block(Vector3(c.x, deck_y, c.z), Vector3(step + 0.05, 0.5, deck_w + 0.6), yaw, stone)
			for side in [-1, 1]:
				var off: Vector3 = Vector3(-dir.z, 0, dir.x) * float(side) * (deck_w * 0.5 + 0.15)
				if rng.randf() < 0.8:
					block(Vector3(c.x + off.x, deck_y + 0.5, c.z + off.z), Vector3(step + 0.05, rng.randf_range(0.5, 0.9), 0.4), yaw, stone)


## A wall slab with a round-headed opening through it (an arch): `width` along the yaw
## direction, `thick` through, `height` tall, opening of half-width r whose curve starts
## at `spring` above the base. pos = centre of the base. Collision follows the shape.
func arch(pos: Vector3, yaw: float, width: float, height: float, thick: float, r: float, spring: float,
		mat: Material = null) -> StaticBody3D:
	var hw := width * 0.5
	var outline := PackedVector2Array([Vector2(-hw, 0), Vector2(-r, 0), Vector2(-r, spring)])
	var segs := 14
	for i in range(1, segs):
		var a := PI - PI * i / segs
		outline.append(Vector2(cos(a) * r, spring + sin(a) * r))
	outline.append_array([Vector2(r, spring), Vector2(r, 0), Vector2(hw, 0), Vector2(hw, height), Vector2(-hw, height)])
	var tris := Geometry2D.triangulate_polygon(outline)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0xFFFFFFFF)  # flat shading: hard stone edges
	var ht := thick * 0.5
	for face in [-1.0, 1.0]:
		for t in range(0, tris.size(), 3):
			var ids := [tris[t], tris[t + 1], tris[t + 2]]
			if face > 0.0:
				ids.reverse()
			for id in ids:
				var p: Vector2 = outline[id]
				st.add_vertex(Vector3(p.x, p.y, ht * face))
	# Side walls around the outline (including the inside of the opening).
	for i in outline.size():
		var p0: Vector2 = outline[i]
		var p1: Vector2 = outline[(i + 1) % outline.size()]
		var v := [Vector3(p0.x, p0.y, -ht), Vector3(p1.x, p1.y, -ht), Vector3(p1.x, p1.y, ht), Vector3(p0.x, p0.y, ht)]
		for id in [0, 2, 1, 0, 3, 2]:
			st.add_vertex(v[id])
	st.generate_normals()
	var mesh := st.commit()
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.y = yaw
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat if mat else stone
	mi.set_instance_shader_parameter("ground_y", pos.y + 1.0)
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	body.add_child(cs)
	root.add_child(body)
	return body


## A small stone house: walls with a door gap on the front (-z local) and window gaps, a
## half-collapsed plank roof. damage 0..1.
func house(center: Vector3, size: Vector2, yaw := 0.0, damage := 0.4, height := 4.2) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var hw := size.x * 0.5
	var hd := size.y * 0.5
	var corners := [Vector3(-hw, 0, -hd), Vector3(hw, 0, -hd), Vector3(hw, 0, hd), Vector3(-hw, 0, hd)]
	for i in 4:
		var a: Vector3 = center + basis * corners[i]
		var b: Vector3 = center + basis * corners[(i + 1) % 4]
		if i == 0:
			# Front wall with a door in the middle.
			var mid := a.lerp(b, 0.5)
			var dir := (b - a).normalized()
			wall(a, mid - dir * 0.8, height, 0.6, damage)
			wall(mid + dir * 0.8, b, height, 0.6, damage)
			var lintel_y := _gy(mid.x, mid.z) + 2.4
			if damage < 0.7:
				block(Vector3(mid.x, lintel_y, mid.z), Vector3(2.0, height - 2.4, 0.6), atan2(-dir.z, dir.x))
		else:
			wall(a, b, height * (0.75 if i == 2 else 1.0), 0.6, damage)
	# Roof: planks over half the house, sloping.
	if wood and damage < 0.9:
		var roof := StaticBody3D.new()
		roof.position = center + basis * Vector3(0, 0, -hd * 0.4) + Vector3(0, _gy(center.x, center.z) + height + 0.3, 0)
		roof.rotation = Vector3(0.32, yaw, 0.0)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(size.x + 0.6, 0.15, size.y * 0.7)
		mi.mesh = bm
		mi.material_override = wood
		roof.add_child(mi)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = bm.size
		cs.shape = sh
		roof.add_child(cs)
		root.add_child(roof)


func stairs(from: Vector3, to: Vector3, width := 3.0, mat: Material = null) -> void:
	var d := Vector3(to.x - from.x, 0, to.z - from.z)
	var rise := to.y - from.y
	var steps := maxi(2, int(absf(rise) / 0.3))
	var yaw := atan2(-d.normalized().z, d.normalized().x)
	for i in steps:
		var t := (i + 0.5) / steps
		var p := from + d * t
		var top := from.y + rise * (i + 1.0) / steps
		var gy := _gy(p.x, p.z)
		block(Vector3(p.x, minf(gy, top) - 0.6, p.z), Vector3(d.length() / steps + 0.05, top - minf(gy, top) + 0.6, width), yaw, mat)
