@tool
extends RefCounted
## Effects library ("stylized realism"): layered effects instead of single shapes.
## Every big effect is built from a few of these layers:
##   glow (soft billboard flash), sparks (fast hot specks), smoke (slow soft puffs),
##   a light flash, heat-haze (screen distortion), scorch marks (decals) and electric arcs.
## Textures and shaders are made in code once and cached, so nothing needs importing.
## Use:  const Vfx = preload("res://scripts/fx/vfx.gd")   Vfx.sparks(self, pos, color)

static var _tex := {}
static var _mats := {}

# --- Textures -------------------------------------------------------------------

static func tex(kind: String) -> Texture2D:
	if _tex.has(kind):
		return _tex[kind]
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 0.09
	for y in size:
		for x in size:
			var u := (x + 0.5) / size * 2.0 - 1.0
			var v := (y + 0.5) / size * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var a := 0.0
			match kind:
				"glow":  # soft round glow with a hot centre
					a = exp(-r * r * 5.0) + 0.6 * exp(-r * r * 40.0)
				"spark":  # small, very bright dot
					a = exp(-r * r * 18.0)
				"smoke":  # lumpy soft puff
					var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
					a = clampf(1.0 - r, 0.0, 1.0) * (0.45 + 0.55 * n)
					a = smoothstep(0.0, 0.7, a)
				"ring":  # thin bright ring
					a = exp(-pow((r - 0.8) * 9.0, 2.0))
				"scorch":  # dark burn with a ragged edge
					var n2 := noise.get_noise_2d(x * 1.5, y * 1.5) * 0.5 + 0.5
					a = clampf((1.0 - r) * 1.6 - n2 * 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex[kind] = t
	return t


static func noise_tex() -> Texture2D:
	if _tex.has("noise"):
		return _tex["noise"]
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.04
	noise.fractal_octaves = 3
	var img := noise.get_seamless_image(128, 128)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex["noise"] = t
	return t


# --- Particle materials ---------------------------------------------------------

## Billboard sprite material for particles: additive (glow / sparks) or blended (smoke).
static func sprite_mat(kind: String, additive: bool) -> Material:
	var key := kind + ("+" if additive else "")
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.albedo_texture = tex(kind)
	m.disable_receive_shadows = true
	_mats[key] = m
	return m


static func _quad(kind: String, additive: bool, size: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	q.material = sprite_mat(kind, additive)
	return q


static func _fade(color: Color, hot := true) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1).lerp(color, 0.35) if hot else color)
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	g.add_point(0.35, color)
	return g


static func _curve(points: Array) -> Curve:
	var c := Curve.new()
	for p in points:
		c.add_point(p)
	return c


static func _emitter(context: Node, pos: Vector3, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 1.0
	p.lifetime = life
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	context.get_tree().root.add_child(p)
	p.global_position = pos
	p.get_tree().create_timer(life + 0.5).timeout.connect(p.queue_free)
	return p


# --- Layers -----------------------------------------------------------------------

## Fast, hot specks flying out and falling.
static func sparks(context: Node, pos: Vector3, color: Color, amount := 24, speed := 8.0, size := 0.12, life := 0.45, dir := Vector3.ZERO) -> void:
	if not _ok(context):
		return
	var p := _emitter(context, pos, life)
	p.amount = amount
	p.mesh = _quad("spark", true, size)
	p.direction = dir if dir != Vector3.ZERO else Vector3.UP
	p.spread = 180.0 if dir == Vector3.ZERO else 40.0
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -14, 0)
	p.damping_min = 2.0
	p.damping_max = 5.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	p.scale_amount_curve = _curve([Vector2(0, 1), Vector2(1, 0)])
	p.color_ramp = _fade(color)
	p.emitting = true


## A soft glow that blooms and fades (the "core" of an impact).
static func glow(context: Node, pos: Vector3, color: Color, size := 1.5, life := 0.25) -> void:
	if not _ok(context):
		return
	var p := _emitter(context, pos, life)
	p.amount = 1
	p.mesh = _quad("glow", true, size)
	p.gravity = Vector3.ZERO
	p.initial_velocity_max = 0.0
	p.scale_amount_curve = _curve([Vector2(0, 0.4), Vector2(0.25, 1.0), Vector2(1, 1.3)])
	# Softer than the sparks: additive glow over bright stone saturates fast.
	var g := Gradient.new()
	g.set_color(0, Color(color.lightened(0.3), 0.55))
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = g
	p.emitting = true


## Slow, soft puffs that drift up and linger.
static func smoke(context: Node, pos: Vector3, color: Color, amount := 8, size := 1.2, life := 1.2, spread_speed := 2.0) -> void:
	if not _ok(context):
		return
	var p := _emitter(context, pos, life)
	p.amount = amount
	p.explosiveness = 0.85
	p.mesh = _quad("smoke", false, size)
	p.spread = 180.0
	p.initial_velocity_min = spread_speed * 0.3
	p.initial_velocity_max = spread_speed
	p.gravity = Vector3(0, 0.8, 0)
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.3
	p.scale_amount_curve = _curve([Vector2(0, 0.5), Vector2(1, 1.6)])
	var g := Gradient.new()
	g.set_color(0, Color(color.r, color.g, color.b, 0.55))
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = g
	p.emitting = true


## A quick flash of light that lights up the surroundings.
static func light_flash(context: Node, pos: Vector3, color: Color, energy := 4.0, light_range := 6.0, life := 0.3) -> void:
	if not _ok(context):
		return
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	context.get_tree().root.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(l.queue_free)


## Heat-haze shockwave: a sphere that bends the image behind it as it expands.
static func shockwave(context: Node, pos: Vector3, radius := 6.0, life := 0.45, strength := 0.05) -> void:
	if not _ok(context):
		return
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.radial_segments = 32
	s.rings = 16
	mi.mesh = s
	var mat := distortion_mat(strength)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	context.get_tree().root.add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * 0.3
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * radius, life).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "shader_parameter/strength", 0.0, life).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


## A scorch mark on whatever is below `pos`, fading out after a while.
static func scorch(context: Node, pos: Vector3, radius := 2.0, tint := Color(0.25, 0.1, 0.35), life := 6.0) -> void:
	if not _ok(context):
		return
	var d := Decal.new()
	d.texture_albedo = tex("scorch")
	d.modulate = Color(tint.r, tint.g, tint.b, 0.85)
	d.size = Vector3(radius * 2.0, 3.0, radius * 2.0)
	d.cull_mask = 1
	context.get_tree().root.add_child(d)
	d.global_position = pos
	d.rotation.y = randf() * TAU
	var tw := d.create_tween()
	tw.tween_interval(life * 0.6)
	tw.tween_property(d, "modulate:a", 0.0, life * 0.4)
	tw.tween_callback(d.queue_free)


## A crackling electric arc between two points (a few flickering frames).
static func arc(context: Node, a: Vector3, b: Vector3, color: Color, life := 0.12, width := 0.03, jag := 0.18, layers := 1) -> void:
	if not _ok(context):
		return
	var mi := MeshInstance3D.new()
	var mesh := ImmediateMesh.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color.lightened(0.4)
	mi.material_override = mat
	if layers & preload("res://scripts/core/layers.gd").VIS_VIEWMODEL:
		mi.material_override = preload("res://scripts/core/viewmodel_render.gd").material_for(mat)
	mi.layers = layers
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	context.get_tree().root.add_child(mi)
	var camera := context.get_viewport().get_camera_3d()
	var draw := func():
		mesh.clear_surfaces()
		var segs := 7
		var pts: Array[Vector3] = []
		for i in segs + 1:
			var t := float(i) / segs
			var p := a.lerp(b, t)
			if i > 0 and i < segs:
				p += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * jag * a.distance_to(b) * 0.25
			pts.append(p)
		var eye := camera.global_position if camera else a + Vector3.UP
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in pts.size():
			var fwd := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
			var side := fwd.cross((eye - pts[i]).normalized()).normalized() * width
			mesh.surface_add_vertex(pts[i] - side)
			mesh.surface_add_vertex(pts[i] + side)
		mesh.surface_end()
	draw.call()
	var tw := mi.create_tween()
	for k in 3:
		tw.tween_interval(life / 3.0)
		tw.tween_callback(draw)
	tw.tween_callback(mi.queue_free)


## Chunks of stone that fly off and tumble down (statues and busts breaking).
static func debris(context: Node, pos: Vector3, color: Color, amount := 14, speed := 7.0, size := 0.16, life := 1.1) -> void:
	if not _ok(context):
		return
	var p := _emitter(context, pos, life)
	p.amount = amount
	var box := BoxMesh.new()
	box.size = Vector3.ONE * size
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	box.material = m
	p.mesh = box
	p.spread = 180.0
	p.direction = Vector3.UP
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -22, 0)
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	p.particle_flag_rotate_y = true
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.5
	p.scale_amount_curve = _curve([Vector2(0, 1), Vector2(0.8, 1), Vector2(1, 0)])
	p.emitting = true


## The standard layered impact: sparks + glow (+ light, + smoke for big ones).
static func impact(context: Node, pos: Vector3, color: Color, amount := 24, speed := 6.0, size := 0.12, life := 0.5, with_light := true) -> void:
	sparks(context, pos, color, amount, speed, size * 1.4, life)
	glow(context, pos, color, size * 7.0 + 0.3, minf(life * 0.4, 0.2))
	if with_light:
		light_flash(context, pos, color, 3.0, 6.0, 0.3)
	if amount >= 30:
		smoke(context, pos, color.darkened(0.55), amount / 10, size * 9.0, life * 2.0, speed * 0.25)


# --- Shaders --------------------------------------------------------------------

const ENERGY_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
uniform vec4 color : source_color = vec4(0.62, 0.28, 1.0, 1.0);
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform float intensity = 1.6;
uniform float speed = 0.5;
uniform float rim_power = 2.2;
uniform float veins = 1.0;
void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	vec2 uv1 = UV * vec2(2.0, 1.0) + vec2(TIME * speed, TIME * speed * 0.3);
	vec2 uv2 = UV * vec2(3.0, 1.5) - vec2(TIME * speed * 0.7, TIME * speed * 0.45);
	float n = texture(noise_tex, uv1).r * texture(noise_tex, uv2).r * 2.2;
	float v = smoothstep(0.42, 0.62, n) * veins;
	vec3 c = color.rgb * (rim * 1.6 + v * 1.3 + 0.12) + vec3(1.0) * pow(rim, 6.0) * 0.6;
	ALBEDO = c * intensity;
}
"""

const DISTORT_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_back, shadows_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float strength = 0.04;
uniform vec4 tint : source_color = vec4(1.0, 0.95, 1.0, 1.0);
void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = 1.0 - facing;
	vec2 n = texture(noise_tex, UV * 3.0 + vec2(TIME * 0.3, TIME * 0.17)).rg - 0.5;
	vec2 offs = (n * 0.6 + normalize(NORMAL).xy * 0.4) * strength * (0.25 + edge * 1.5);
	vec3 col = textureLod(screen_tex, SCREEN_UV + offs, 0.0).rgb;
	ALBEDO = col * mix(vec3(1.0), tint.rgb, edge * 0.5);
	ALPHA = 1.0;
}
"""

## "Dark matter": an opaque near-black body with slow violet veins and a thin hot rim -
## the darksaber / black-hole look (dark core, bright edge) instead of plain glow.
const VOID_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
uniform vec4 rim_color : source_color = vec4(0.5, 0.15, 1.0, 1.0);
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform float rim_strength = 3.0;
uniform float speed = 0.6;
void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - facing, 3.0);
	vec2 uv1 = UV * vec2(2.0, 1.0) + vec2(TIME * speed, TIME * speed * 0.4);
	vec2 uv2 = UV * vec2(3.0, 1.5) - vec2(TIME * speed * 0.6, TIME * speed * 0.5);
	float n = texture(noise_tex, uv1).r * texture(noise_tex, uv2).r * 2.2;
	float v = smoothstep(0.5, 0.66, n);
	vec3 body = vec3(0.012, 0.006, 0.022) + rim_color.rgb * v * 0.35;
	ALBEDO = body + rim_color.rgb * rim * rim_strength + vec3(1.0) * pow(rim, 8.0) * rim_strength * 0.4;
}
"""

static var _void_shader: Shader
static var _energy_shader: Shader
static var _distort_shader: Shader


## Swirling energy surface (glowing rim + moving veins) for orbs and balls.
static func energy_mat(color: Color, intensity := 1.6, speed := 0.5) -> ShaderMaterial:
	if _energy_shader == null:
		_energy_shader = Shader.new()
		_energy_shader.code = ENERGY_SHADER
	var m := ShaderMaterial.new()
	m.shader = _energy_shader
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("noise_tex", noise_tex())
	m.set_shader_parameter("intensity", intensity)
	m.set_shader_parameter("speed", speed)
	return m


## Dark-matter surface (see VOID_SHADER) for blades, cores and balls.
static func void_mat(rim_color: Color, rim_strength := 3.0, speed := 0.6) -> ShaderMaterial:
	if _void_shader == null:
		_void_shader = Shader.new()
		_void_shader.code = VOID_SHADER
	var m := ShaderMaterial.new()
	m.shader = _void_shader
	m.set_shader_parameter("rim_color", rim_color)
	m.set_shader_parameter("noise_tex", noise_tex())
	m.set_shader_parameter("rim_strength", rim_strength)
	m.set_shader_parameter("speed", speed)
	return m


## A trail of dark smoke wisps to hang off something moving (child it to the mover).
## Dark, blended (not glowing) - gives the violet glow something to stand out against.
static func dark_trail(size := 0.35, amount := 24, life := 0.45) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.gravity = Vector3(0, 0.3, 0)
	p.initial_velocity_max = 0.4
	p.spread = 180.0
	p.angle_max = 360.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.1
	p.scale_amount_curve = _curve([Vector2(0, 0.6), Vector2(1, 1.5)])
	p.mesh = _quad("smoke", false, size)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var g := Gradient.new()
	g.set_color(0, Color(0.05, 0.01, 0.09, 0.85))
	g.set_color(1, Color(0.02, 0.0, 0.05, 0.0))
	g.add_point(0.25, Color(0.16, 0.04, 0.28, 0.7))
	p.color_ramp = g
	return p


## A puff of dark smoke (dark-energy impacts).
static func dark_puff(context: Node, pos: Vector3, amount := 10, size := 1.4, life := 0.9, spread_speed := 3.0) -> void:
	smoke(context, pos, Color(0.05, 0.01, 0.09), amount, size, life, spread_speed)


## Heat-haze: bends whatever is behind the surface.
static func distortion_mat(strength := 0.04) -> ShaderMaterial:
	if _distort_shader == null:
		_distort_shader = Shader.new()
		_distort_shader.code = DISTORT_SHADER
	var m := ShaderMaterial.new()
	m.shader = _distort_shader
	m.set_shader_parameter("noise_tex", noise_tex())
	m.set_shader_parameter("strength", strength)
	return m


static func _ok(context: Node) -> bool:
	return context != null and is_instance_valid(context) and context.is_inside_tree()
