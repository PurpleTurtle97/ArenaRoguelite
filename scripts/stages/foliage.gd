extends Node3D
## Grass and reeds as MultiMesh clumps (the standard way to draw a lot of grass):
## each instance is a clump of tapered blades; a shader colours them root-to-tip and
## sways them in the wind. Instances are placed by a density function per square metre
## and split into 30 m chunks with a visibility range, so far chunks aren't drawn.
##
##   scatter(kind, area_half, density_fn)   density_fn(x, z) -> instances per m² (0 = none)
## kind: "grass" (short, dense, green-gold) or "reeds" (tall, thin, along water).

const SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform vec4 root_color : source_color = vec4(0.16, 0.18, 0.08, 1.0);
uniform vec4 tip_color : source_color = vec4(0.62, 0.6, 0.34, 1.0);
uniform vec4 dry_color : source_color = vec4(0.62, 0.52, 0.32, 1.0);
uniform float sway = 0.18;
uniform float wind_speed = 1.1;
uniform float translucency = 0.35;
// Colour from the ground under the blade, so grass melts into the terrain (the way most
// games do it): root = ground colour darkened, tip = ground colour pushed toward tip_color.
uniform sampler2D ground_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float ground_scale = 0.28;
uniform float use_ground = 0.0;
varying float tip;
varying float dryness;
varying vec3 wroot;
void vertex() {
	tip = UV.y;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float inst = INSTANCE_CUSTOM.x;
	dryness = INSTANCE_CUSTOM.y;
	wroot = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float w = sin(TIME * wind_speed + wp.x * 0.25 + wp.z * 0.18 + inst * 6.28) * 0.6
		+ sin(TIME * wind_speed * 2.3 + wp.x * 0.9 + inst * 3.0) * 0.25;
	VERTEX.x += w * sway * tip * tip;
	VERTEX.z += w * sway * 0.5 * tip * tip;
}
void fragment() {
	vec3 g = textureLod(ground_tex, wroot.xz * ground_scale, 4.0).rgb;
	vec3 rootc = mix(root_color.rgb, g * 0.75, use_ground);
	vec3 tipc = mix(tip_color.rgb, mix(g * 1.35, tip_color.rgb, 0.45), use_ground);
	vec3 c = mix(rootc, mix(tipc, dry_color.rgb, dryness * 0.7), smoothstep(0.0, 1.0, tip));
	ALBEDO = c;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	BACKLIGHT = c * translucency;
	AO = mix(0.35, 1.0, tip);
	AO_LIGHT_AFFECT = 0.6;
}
"""

const KINDS := {
	"grass": {"blades": 12, "segs": 2, "height": [0.2, 0.55], "width": 0.05, "spread": 0.32, "bend": 0.12,
		"root": Color(0.2, 0.22, 0.1), "tip": Color(0.58, 0.58, 0.32), "dry": Color(0.68, 0.58, 0.36), "sway": 0.1},
	"reeds": {"blades": 7, "segs": 4, "height": [1.2, 2.2], "width": 0.03, "spread": 0.22, "bend": 0.2,
		"root": Color(0.12, 0.13, 0.08), "tip": Color(0.58, 0.52, 0.32), "dry": Color(0.7, 0.6, 0.4), "sway": 0.3},
}

@export var chunk := 30.0
@export var view_range := 80.0

var ground: Callable   # func(x, z) -> float
var ground_texture: Texture2D   # the terrain's grass albedo (optional)
var normal: Callable   # func(x, z) -> Vector3
var rng := RandomNumberGenerator.new()
var _mats := {}
var _meshes := {}


func scatter(kind: String, area_half: float, density_fn: Callable, seed := 3) -> int:
	rng.seed = seed
	var mesh := _clump_mesh(kind)
	var mat := _material(kind)
	var total := 0
	var cells := int(ceil(area_half * 2.0 / chunk))
	for cz in cells:
		for cx in cells:
			var x0 := -area_half + cx * chunk
			var z0 := -area_half + cz * chunk
			var xforms: Array[Transform3D] = []
			var customs: Array[Color] = []
			# Jittered grid sampling at 0.5 m, kept by density.
			var s := 0.7
			var x := x0
			while x < x0 + chunk:
				var z := z0
				while z < z0 + chunk:
					var px := x + rng.randf() * s
					var pz := z + rng.randf() * s
					var dens: float = density_fn.call(px, pz)
					if dens > 0.0 and rng.randf() < dens * s * s:
						var y: float = ground.call(px, pz)
						var up: Vector3 = normal.call(px, pz)
						var basis := Basis(Vector3.UP, rng.randf() * TAU)
						var tilt := Vector3.UP.cross(up)
						if tilt.length() > 0.001:
							basis = Basis(tilt.normalized(), Vector3.UP.angle_to(up) * 0.6) * basis
						var sc := rng.randf_range(0.75, 1.25)
						xforms.append(Transform3D(basis.scaled(Vector3(sc, sc * rng.randf_range(0.8, 1.2), sc)), Vector3(px, y - 0.03, pz)))
						customs.append(Color(rng.randf(), clampf(rng.randf() * 1.4 - 0.4, 0.0, 1.0), 0, 0))
					z += s
				x += s
			if xforms.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = mesh
			mm.instance_count = xforms.size()
			for i in xforms.size():
				mm.set_instance_transform(i, xforms[i])
				mm.set_instance_custom_data(i, customs[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "%s_%d_%d" % [kind, cx, cz]
			mmi.multimesh = mm
			mmi.material_override = mat
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = view_range if kind == "grass" else view_range * 1.6
			mmi.visibility_range_end_margin = 10.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			add_child(mmi)
			total += xforms.size()
	return total


func _material(kind: String) -> ShaderMaterial:
	if _mats.has(kind):
		return _mats[kind]
	var k: Dictionary = KINDS[kind]
	var sh := Shader.new()
	sh.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("root_color", k["root"])
	m.set_shader_parameter("tip_color", k["tip"])
	m.set_shader_parameter("dry_color", k["dry"])
	m.set_shader_parameter("sway", k["sway"])
	if ground_texture:
		m.set_shader_parameter("ground_tex", ground_texture)
		m.set_shader_parameter("use_ground", 1.0 if kind == "grass" else 0.5)
	_mats[kind] = m
	return m


## A clump: several tapered, slightly bent blades around the origin (UV.y = 0 root .. 1 tip).
func _clump_mesh(kind: String) -> ArrayMesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var k: Dictionary = KINDS[kind]
	var r := RandomNumberGenerator.new()
	r.seed = 11
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in k["blades"]:
		var a := r.randf() * TAU
		var base: Vector3 = Vector3(cos(a), 0, sin(a)) * r.randf() * float(k["spread"])
		var h: float = r.randf_range(k["height"][0], k["height"][1])
		var w: float = k["width"] * r.randf_range(0.7, 1.3)
		var face := r.randf() * TAU
		var side := Vector3(cos(face), 0, sin(face))
		var lean: Vector3 = Vector3(-side.z, 0, side.x) * float(k["bend"]) * r.randf_range(0.3, 1.0) + base.normalized() * 0.08
		var segs: int = k["segs"]
		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		for i in segs + 1:
			var t := float(i) / segs
			var c: Vector3 = base + Vector3(0, h * t, 0) + lean * h * t * t
			var half := w * (1.0 - t * 0.92) * 0.5
			var l: Vector3 = c - side * half
			var rr: Vector3 = c + side * half
			if i > 0:
				var t0 := float(i - 1) / segs
				var nrm := side.cross(Vector3.UP).normalized()
				for v in [[prev_l, t0], [prev_r, t0], [rr, t], [prev_l, t0], [rr, t], [l, t]]:
					st.set_normal(nrm)
					st.set_uv(Vector2(0.5, v[1]))
					st.add_vertex(v[0])
			prev_l = l
			prev_r = rr
	var mesh := st.commit()
	_meshes[kind] = mesh
	return mesh
