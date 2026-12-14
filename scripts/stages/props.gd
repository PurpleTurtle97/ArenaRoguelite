extends RefCounted
## Scanned props (Poly Haven, CC0) under res://assets/stages/models/<id>/<id>_1k.gltf.
## Each model is split into its parts (a "set" of rocks is many rocks), so one part can be
## placed on its own.
##   has(id)                                  model present?
##   part_count(id)
##   place(id, part, pos, yaw, scale, collide)  one instance (part -1 = the whole model)
##   scatter(id, points)                      many small instances via MultiMesh (no collision)
## Instances fade out past a distance set by their size, so dense props stay cheap.

const ROOT := "res://assets/stages/models/"

var root: Node3D
var _parts := {}   # id -> Array of {mesh, xform, aabb}


func _init(parent: Node3D) -> void:
	root = parent


func has(id: String) -> bool:
	return ResourceLoader.exists(_path(id))


func part_count(id: String) -> int:
	return _parts_of(id).size()


func _path(id: String) -> String:
	return "%s%s/%s_1k.gltf" % [ROOT, id, id]


func _parts_of(id: String) -> Array:
	if _parts.has(id):
		return _parts[id]
	var out := []
	if has(id):
		var scene: PackedScene = load(_path(id))
		var inst := scene.instantiate()
		_collect(inst, Transform3D.IDENTITY, out)
		inst.free()
	_parts[id] = out
	return out


func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	var x := xf
	if n is Node3D:
		x = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var m: Mesh = (n as MeshInstance3D).mesh
		# Parts are re-centred on their own base so each stands on its own.
		var a: AABB = x * m.get_aabb()
		var base := Vector3(a.get_center().x, a.position.y, a.get_center().z)
		out.append({"mesh": m, "xform": Transform3D(x.basis, x.origin - base), "aabb": AABB(a.position - base, a.size)})
	for c in n.get_children():
		_collect(c, x, out)


## Place one part (or the whole model with part = -1) with its base at pos.
func place(id: String, part: int, pos: Vector3, yaw := 0.0, scale := 1.0, collide := true, sink := 0.05) -> Node3D:
	var parts := _parts_of(id)
	if parts.is_empty():
		return null
	var list := parts if part < 0 else [parts[part % parts.size()]]
	var body: Node3D = StaticBody3D.new() if collide else Node3D.new()
	body.position = pos - Vector3(0, sink * scale, 0)
	body.rotation.y = yaw
	body.scale = Vector3.ONE * scale
	var size := 0.0
	for p in list:
		var mi := MeshInstance3D.new()
		mi.mesh = p["mesh"]
		mi.transform = p["xform"]
		size = maxf(size, (p["aabb"] as AABB).size.length() * scale)
		body.add_child(mi)
		if collide:
			var cs := CollisionShape3D.new()
			if not p.has("shape"):   # once per part
				var m: Mesh = p["mesh"]
				var verts: int = m.surface_get_array_len(0)
				if verts > 12000:
					# Dense scans: a slightly shrunk box is plenty and builds instantly.
					var a: AABB = m.get_aabb()
					var b := BoxShape3D.new()
					b.size = a.size * Vector3(0.85, 0.9, 0.85)
					p["shape"] = b
					p["shape_offset"] = a.get_center()
				else:
					p["shape"] = m.create_convex_shape(true, true)
			cs.shape = p["shape"]
			cs.transform = (p["xform"] as Transform3D) * Transform3D(Basis.IDENTITY, p.get("shape_offset", Vector3.ZERO))
			body.add_child(cs)
	for c in body.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).visibility_range_end = clampf(size * 45.0, 40.0, 400.0)
			(c as MeshInstance3D).visibility_range_end_margin = 8.0
			(c as MeshInstance3D).visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(body)
	return body


## Many copies of one part: xforms are Transform3D (base position, rotation, scale).
## Split into 40 m cells so each cell fades out on its own past `view` metres.
func scatter(id: String, part: int, xforms: Array, view := 60.0, shadows := false) -> void:
	var parts := _parts_of(id)
	if parts.is_empty() or xforms.is_empty():
		return
	var p: Dictionary = parts[part % parts.size()]
	var cells := {}
	for x in xforms:
		var o: Vector3 = (x as Transform3D).origin
		var key := Vector2i(floori(o.x / 40.0), floori(o.z / 40.0))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(x)
	for key in cells:
		var list: Array = cells[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = p["mesh"]
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, (list[i] as Transform3D) * (p["xform"] as Transform3D))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d_%d" % [id, part, key.x, key.y]
		mmi.multimesh = mm
		mmi.visibility_range_end = view
		mmi.visibility_range_end_margin = 6.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)
