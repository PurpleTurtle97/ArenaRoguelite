extends RefCounted
## PBR texture sets (ambientCG layout) for stages and props:
##   res://assets/stages/textures/<Id>/<Id>_1K-JPG_Color.jpg, _NormalGL.jpg, _Roughness.jpg,
##   _AmbientOcclusion.jpg (OpenGL-style normals, which is what Godot uses).
## get(id) -> {"albedo", "normal", "roughness", "ao"} (missing maps are null), cached.
## standard(id, uv_scale, tint) -> a StandardMaterial3D using the set (triplanar optional).

const ROOT := "res://assets/stages/textures/"

static var _cache := {}


static func has_set(id: String) -> bool:
	return ResourceLoader.exists(_path(id, "Color"))


static func get_set(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var d := {
		"albedo": _load(id, "Color"),
		"normal": _load(id, "NormalGL"),
		"roughness": _load(id, "Roughness"),
		"ao": _load(id, "AmbientOcclusion"),
	}
	_cache[id] = d
	return d


static func standard(id: String, uv_scale := 1.0, tint := Color.WHITE, triplanar := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var s := get_set(id)
	m.albedo_color = tint
	if s["albedo"]:
		m.albedo_texture = s["albedo"]
	if s["normal"]:
		m.normal_enabled = true
		m.normal_texture = s["normal"]
	if s["roughness"]:
		m.roughness_texture = s["roughness"]
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	if s["ao"]:
		m.ao_enabled = true
		m.ao_texture = s["ao"]
		m.ao_light_affect = 0.4
	m.uv1_scale = Vector3.ONE * uv_scale
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _path(id: String, map: String) -> String:
	return "%s%s/%s_1K-JPG_%s.jpg" % [ROOT, id, id, map]


static func _load(id: String, map: String) -> Texture2D:
	var p := _path(id, map)
	return load(p) if ResourceLoader.exists(p) else null
