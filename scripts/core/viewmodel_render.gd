extends RefCounted
## Draws first-person (viewmodel) meshes on top of the world, the way shooters do it
## (CoD, Titanfall, Valorant render the arms in their own pass): each viewmodel
## material writes a depth squeezed right up to the camera, so a wall can never cut
## through the hands, while the arm still hides its own parts correctly and lighting
## stays the same. Same idea as the Godot "First Person View Model Shader".
##
## Use: ViewmodelRender.apply(node) after building first-person meshes, or
## ViewmodelRender.material_for(material) for one material. It converts
## every viewmodel-layer mesh under `node` (StandardMaterial3D and ShaderMaterial).
## Viewmodel meshes must not cast shadows (the squeezed depth would skew them).

const L = preload("res://scripts/core/layers.gd")

## How much of the depth range the viewmodel keeps (reverse-Z): 0.02 puts all of it in
## the closest 2% of depth, in front of any wall the player's capsule can reach.
const SQUEEZE := 0.02
const DEPTH_LINE := "\tDEPTH = 1.0 - (1.0 - FRAGCOORD.z) * 0.02;\n"  # 0.02 = SQUEEZE

const PBR_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_normal = false;
uniform sampler2D texture_normal : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_scale = 1.0;
uniform float metallic = 0.0;
uniform sampler2D texture_metallic : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 metallic_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float roughness = 1.0;
uniform sampler2D texture_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform vec4 roughness_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float specular = 0.5;
uniform bool use_emission = false;
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform sampler2D texture_emission : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform bool emission_multiply = false;
uniform bool use_emission_texture = false;
uniform float emission_energy = 1.0;
void fragment() {
	vec4 a = texture(texture_albedo, UV);
	ALBEDO = albedo.rgb * a.rgb;
	METALLIC = metallic * dot(texture(texture_metallic, UV), metallic_channel);
	ROUGHNESS = roughness * dot(texture(texture_roughness, UV), roughness_channel);
	SPECULAR = specular;
	if (use_normal) {
		NORMAL_MAP = texture(texture_normal, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	if (use_emission) {
		vec3 e = emission.rgb;
		if (use_emission_texture) {
			vec3 t = texture(texture_emission, UV).rgb;
			e = emission_multiply ? e * t : e + t;
		}
		EMISSION = e * emission_energy;
	}
}
"""

## Off = old behaviour (viewmodel depth-tested against the world). For A/B checks.
static var enabled := true

static var _pbr_shaders := {}     # material flags -> Shader
static var _shader_cache := {}    # original Shader -> squeezed Shader
static var _mat_cache := {}       # original Material instance id -> converted Material


## Convert every viewmodel-layer mesh under `root` (including root itself).
static func apply(root: Node) -> void:
	if not enabled:
		return
	var nodes: Array = root.find_children("*", "GeometryInstance3D", true, false)
	if root is GeometryInstance3D:
		nodes.append(root)
	for node in nodes:
		var gi := node as GeometryInstance3D
		if (gi.layers & L.VIS_VIEWMODEL) == 0:
			continue
		if gi.material_override:
			gi.material_override = material_for(gi.material_override)
		elif gi is MeshInstance3D and (gi as MeshInstance3D).mesh:
			var mi := gi as MeshInstance3D
			for i in mi.mesh.get_surface_count():
				var m := mi.get_active_material(i)
				if m:
					mi.set_surface_override_material(i, material_for(m))


## A viewmodel version of `mat` (cached; returns `mat` itself if it can't convert it).
static func material_for(mat: Material) -> Material:
	if mat == null or not enabled or mat.has_meta("viewmodel"):
		return mat
	var key := mat.get_instance_id()
	if _mat_cache.has(key):
		return _mat_cache[key]
	var out: Material = mat
	if mat is StandardMaterial3D:
		out = _from_standard(mat as StandardMaterial3D)
	elif mat is ShaderMaterial:
		out = _from_shader_material(mat as ShaderMaterial)
	out.set_meta("viewmodel", true)
	_mat_cache[key] = out
	return out


static func _from_standard(m: StandardMaterial3D) -> ShaderMaterial:
	var unshaded := m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
	var blend_add := m.blend_mode == BaseMaterial3D.BLEND_MODE_ADD
	var alpha := m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
	var normal := m.normal_enabled and m.normal_texture != null
	var key := "%d_%s_%s_%s_%s" % [m.cull_mode, unshaded, blend_add, alpha, normal]
	if not _pbr_shaders.has(key):
		var code: String = PBR_SHADER
		var cull_mode: String = ["cull_back", "cull_front", "cull_disabled"][m.cull_mode]
		code = code.replace("cull_back", cull_mode)
		if not normal:  # no normal map: don't ask the mesh for tangents
			code = code.replace("""	if (use_normal) {
		NORMAL_MAP = texture(texture_normal, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
""", "")
		if blend_add:
			code = code.replace("blend_mix", "blend_add")
		if unshaded:
			code = code.replace("diffuse_burley, specular_schlick_ggx", "unshaded")
		if alpha:
			code = code.replace("depth_draw_opaque", "depth_draw_never")
			code = code.replace("ALBEDO = albedo.rgb * a.rgb;", "ALBEDO = albedo.rgb * a.rgb;\n\tALPHA = albedo.a * a.a;")
		var s := Shader.new()
		s.code = squeeze_code(code)
		_pbr_shaders[key] = s
	var out := ShaderMaterial.new()
	out.shader = _pbr_shaders[key]
	out.render_priority = m.render_priority
	out.set_shader_parameter("albedo", m.albedo_color)
	if m.albedo_texture:
		out.set_shader_parameter("texture_albedo", m.albedo_texture)
	out.set_shader_parameter("use_normal", normal)
	if m.normal_texture:
		out.set_shader_parameter("texture_normal", m.normal_texture)
	out.set_shader_parameter("normal_scale", m.normal_scale)
	out.set_shader_parameter("metallic", m.metallic)
	if m.metallic_texture:
		out.set_shader_parameter("texture_metallic", m.metallic_texture)
	out.set_shader_parameter("metallic_channel", _channel(m.metallic_texture_channel))
	out.set_shader_parameter("roughness", m.roughness)
	if m.roughness_texture:
		out.set_shader_parameter("texture_roughness", m.roughness_texture)
	out.set_shader_parameter("roughness_channel", _channel(m.roughness_texture_channel))
	out.set_shader_parameter("specular", m.metallic_specular)
	out.set_shader_parameter("use_emission", m.emission_enabled)
	out.set_shader_parameter("emission", m.emission)
	out.set_shader_parameter("use_emission_texture", m.emission_texture != null)
	if m.emission_texture:
		out.set_shader_parameter("texture_emission", m.emission_texture)
	out.set_shader_parameter("emission_multiply", m.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY)
	out.set_shader_parameter("emission_energy", m.emission_energy_multiplier)
	return out


static func _from_shader_material(m: ShaderMaterial) -> ShaderMaterial:
	if m.shader == null:
		return m
	if not _shader_cache.has(m.shader):
		var s := Shader.new()
		s.code = squeeze_code(m.shader.code)
		_shader_cache[m.shader] = s
	var out := m.duplicate() as ShaderMaterial
	out.shader = _shader_cache[m.shader]
	return out


## Add the depth squeeze at the end of a spatial shader's fragment() (or add one).
static func squeeze_code(code: String) -> String:
	var start := code.find("void fragment()")
	if start < 0:
		return code + "\nvoid fragment() {\n" + DEPTH_LINE + "}\n"
	var open := code.find("{", start)
	var depth := 0
	for i in range(open, code.length()):
		var c := code[i]
		if c == "{":
			depth += 1
		elif c == "}":
			depth -= 1
			if depth == 0:
				return code.substr(0, i) + DEPTH_LINE + code.substr(i)
	return code


static func _channel(ch: int) -> Vector4:
	match ch:
		BaseMaterial3D.TEXTURE_CHANNEL_GREEN:
			return Vector4(0, 1, 0, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_BLUE:
			return Vector4(0, 0, 1, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_ALPHA:
			return Vector4(0, 0, 0, 1)
		BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE:
			return Vector4(0.333333, 0.333333, 0.333333, 0)
	return Vector4(1, 0, 0, 0)
