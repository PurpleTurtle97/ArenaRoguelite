extends Node3D
## Stage 1: the Lowlands. Builds the whole stage in code from lowlands_layout.gd:
## terrain, marsh water, sky / light / fog, the Time Keeper's tower on the horizon,
## then ruins, foliage, props, vents, chests and the bell (see the build_* functions).
## Also answers the enemy director's questions (random points, routes).

const Layout = preload("res://scripts/stages/lowlands/lowlands_layout.gd")
const Terrain = preload("res://scripts/stages/terrain.gd")
const Tex = preload("res://scripts/stages/texture_sets.gd")
const TERRAIN_SHADER := preload("res://scripts/stages/shaders/terrain.gdshader")
const WATER_SHADER := preload("res://scripts/stages/shaders/water.gdshader")
const Dressing = preload("res://scripts/stages/lowlands/lowlands_dressing.gd")
const DayCycle = preload("res://scripts/stages/day_cycle.gd")

var terrain: Node3D
var sun: DirectionalLight3D
var chests: Array[Node3D] = []
var spawn_point := Vector3.ZERO
var _tower_hands: Array[Node3D] = []
var env: Environment
var sky_mat: ProceduralSkyMaterial
## Dawn to dusk (see day_cycle.gd). The run listens for its `dusk` signal.
var day: Node
var dressing: Dressing
@export var dress := true   # false = bare terrain only (fast, for terrain debugging)


func _ready() -> void:
	build()


var timing := {}


func build() -> void:
	var t := Time.get_ticks_usec()
	_build_environment()
	_build_terrain()
	timing["terrain"] = (Time.get_ticks_usec() - t) / 1000
	_build_water()
	_build_backdrop()
	_build_tower()
	day = DayCycle.new()
	day.name = "DayCycle"
	day.sun = sun
	day.env = env
	day.sky_mat = sky_mat
	if _tower_hands.size() == 2:
		day.hour_hand = _tower_hands[0]
		day.minute_hand = _tower_hands[1]
	add_child(day)
	if dress:
		dressing = Dressing.new()
		dressing.build(self)
		timing.merge(dressing._timing)
	spawn_point = Vector3(Layout.SPAWN.x, terrain.height_at(Layout.SPAWN.x, Layout.SPAWN.z) + 0.2, Layout.SPAWN.z)


func ground(x: float, z: float) -> float:
	return terrain.height_at(x, z)


func ground_point(x: float, z: float) -> Vector3:
	return Vector3(x, terrain.height_at(x, z), z)


# --- What enemies and the director ask the level ---------------------------------------

## Open ground: head straight for the target (enemies steer round things themselves).
func next_waypoint(_from: Vector3, to: Vector3) -> Vector3:
	return to


## Flying enemies keep under this height.
func room_ceiling(pos: Vector3) -> float:
	return pos.y + 22.0


## A spot on dry ground between min_d and max_d metres from `around`, out of the deep
## water and not inside a wall (checked with a ray from above). Falls back to `around`.
func random_point_near(around: Vector3, min_d := 20.0, max_d := 45.0) -> Vector3:
	var space := get_world_3d().direct_space_state
	for attempt in 24:
		var a := randf() * TAU
		var d := randf_range(min_d, max_d)
		var x := clampf(around.x + cos(a) * d, -Layout.PLAY + 5.0, Layout.PLAY - 5.0)
		var z := clampf(around.z + sin(a) * d, -Layout.PLAY + 5.0, Layout.PLAY - 5.0)
		var h: float = terrain.height_at(x, z)
		if h < Layout.WATER - 0.4:
			continue
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, h + 40.0, z), Vector3(x, h - 2.0, z))
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var top: Vector3 = hit["position"]
		if top.y > h + 0.6 and top.y < h + 30.0 and hit["normal"].y > 0.8:
			return top   # standing on a ruin is fine
		if top.y <= h + 0.6:
			return Vector3(x, h, z)
	return around


# --- Sky, light, fog -------------------------------------------------------------------

func _build_environment() -> void:
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.45, 0.58)
	sky_mat.sky_horizon_color = Color(0.86, 0.74, 0.58)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_horizon_color = Color(0.5, 0.45, 0.38)
	sky_mat.ground_bottom_color = Color(0.12, 0.11, 0.1)
	sky_mat.sun_angle_max = 12.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 1.4
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.74, 0.7, 0.64)
	env.fog_sun_scatter = 0.25
	env.fog_depth_begin = 60.0
	env.fog_depth_end = 2600.0
	env.fog_depth_curve = 1.6
	env.fog_density = 0.35
	env.fog_aerial_perspective = 0.55
	env.fog_sky_affect = 0.25
	env.fog_height = 2.0
	env.fog_height_density = 0.08
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0035
	env.volumetric_fog_albedo = Color(0.85, 0.82, 0.76)
	env.volumetric_fog_length = 140.0
	env.volumetric_fog_anisotropy = 0.5
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.88
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.86, 0.68)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 180.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.light_volumetric_fog_energy = 1.6
	# Morning: low in the east-south-east, so the tower (north) is side-lit.
	sun.rotation_degrees = Vector3(-17.0, 112.0, 0.0)
	add_child(sun)


# --- Terrain and water -----------------------------------------------------------------

func _terrain_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TERRAIN_SHADER
	var layers := {
		"grass": ["Ground037", Color(0.42, 0.45, 0.26)],
		"mud": ["Ground106", Color(0.25, 0.2, 0.15)],
		"rock": ["Rock051", Color(0.45, 0.43, 0.4)],
		"path": ["PavingStones138", Color(0.5, 0.48, 0.42)],
	}
	for layer in layers:
		var id: String = layers[layer][0]
		if Tex.has_set(id):
			var s := Tex.get_set(id)
			m.set_shader_parameter(layer + "_albedo", s["albedo"])
			m.set_shader_parameter(layer + "_normal", s["normal"])
			m.set_shader_parameter(layer + "_rough", s["roughness"])
		else:
			m.set_shader_parameter(layer + "_tint", layers[layer][1])
	var noise := NoiseTexture2D.new()
	noise.width = 256
	noise.height = 256
	noise.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.02
	fn.fractal_octaves = 3
	noise.noise = fn
	m.set_shader_parameter("macro_noise", noise)
	m.set_shader_parameter("water_level", Layout.WATER)
	return m


func _build_terrain() -> void:
	terrain = Terrain.new()
	terrain.name = "Terrain"
	terrain.size = Layout.SIZE
	terrain.step = 1.0
	terrain.height_fn = Layout.height
	terrain.paint_fn = Layout.paint
	add_child(terrain)
	terrain.build(_terrain_material())


func _build_water() -> void:
	var water := MeshInstance3D.new()
	water.name = "Water"
	var pm := PlaneMesh.new()
	pm.size = Vector2(Layout.MARSH_R.x * 2.6, Layout.MARSH_R.y * 2.6)
	pm.subdivide_width = 1
	pm.subdivide_depth = 1
	water.mesh = pm
	water.position = Vector3(Layout.MARSH.x, Layout.WATER, Layout.MARSH.y)
	var m := ShaderMaterial.new()
	m.shader = WATER_SHADER
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	nt.as_normal_map = true
	nt.bump_strength = 6.0
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	fn.fractal_octaves = 3
	nt.noise = fn
	m.set_shader_parameter("ripple", nt)
	water.material_override = m
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)


## Far hills all round (no collision), so the horizon isn't empty: a coarse ring of land
## out to 3 km that rises in the distance and stays low to the north (the gorge / tower).
func _build_backdrop() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 9
	noise.frequency = 0.0012
	noise.fractal_octaves = 4
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 26
	var segs := 96
	var r0 := Layout.SIZE * 0.5 - 10.0
	var r1 := 3200.0
	for ri in rings + 1:
		var t := float(ri) / rings
		var r := lerpf(r0, r1, pow(t, 1.6))
		for si in segs + 1:
			var a := TAU * si / segs
			var x := cos(a) * r
			var z := sin(a) * r
			var north := clampf(-z / r, 0.0, 1.0)
			var hill := 40.0 + noise.get_noise_2d(x, z) * 70.0 + t * 120.0
			hill = lerpf(hill, -40.0 + noise.get_noise_2d(x, z) * 20.0, pow(north, 3.0) * smoothstep(0.15, 0.5, t))
			var h := lerpf(Layout.height(clampf(x, -200.0, 200.0), clampf(z, -200.0, 200.0)), hill, smoothstep(0.0, 0.12, t))
			st.set_color(Color(0.0, 0.3, 0.0, 0.2))
			st.set_uv(Vector2(x, z))
			st.add_vertex(Vector3(x, h, z))
	for ri in rings:
		for si in segs:
			var i := ri * (segs + 1) + si
			st.add_index(i)
			st.add_index(i + segs + 1)
			st.add_index(i + 1)
			st.add_index(i + 1)
			st.add_index(i + segs + 1)
			st.add_index(i + segs + 2)
	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "Backdrop"
	mi.mesh = st.commit()
	mi.material_override = _terrain_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# --- The Time Keeper's tower -----------------------------------------------------------

## The tower on the horizon: the goal of the whole run. 2.8 km tall, kilometres away, so
## it reads through the haze from everywhere. Stacked drums with buttresses and ledges,
## a great clock face near the top whose hands really turn (slowly), a lit crown.
func _build_tower() -> void:
	var root := Node3D.new()
	root.name = "KeeperTower"
	root.position = Layout.TOWER
	add_child(root)
	var stone := Tex.standard("Bricks108A", 0.02, Color(0.72, 0.68, 0.62), true) if Tex.has_set("Bricks108A") else _flat(Color(0.5, 0.48, 0.45))
	var dark := _flat(Color(0.16, 0.15, 0.14))
	var y := -60.0
	var tiers := [[300.0, 520.0], [260.0, 560.0], [230.0, 520.0], [205.0, 480.0], [185.0, 420.0], [150.0, 260.0]]
	var detail := SurfaceTool.new()   # every small piece in one mesh (cheap to draw)
	detail.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shade := SurfaceTool.new()    # dark recesses (arcade openings)
	shade.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lit := SurfaceTool.new()      # lit windows
	lit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tier_r: Array[Vector2] = []   # (y_top, radius) per tier, for the spiral road
	for ti in tiers.size():
		var tier: Array = tiers[ti]
		var r: float = tier[0]
		var h: float = tier[1]
		_cyl(root, r, r * 1.04, h, Vector3(0, y + h * 0.5, 0), stone, 64)
		_cyl(root, r * 1.08, r * 1.08, 14.0, Vector3(0, y + h, 0), dark, 64)  # ledge
		tier_r.append(Vector2(y + h, r))
		# String courses: thin bands every ~70 m.
		var bands := int(h / 70.0)
		for b in bands:
			_cyl(root, r * 1.025, r * 1.025, 3.0, Vector3(0, y + (b + 1) * h / (bands + 1), 0), dark, 64)
		var count := 32 if ti < 3 else 24
		for k in count:
			var a := TAU * k / count
			var out := Vector3(cos(a), 0, sin(a))
			var yaw := -a
			# Ribs / buttresses.
			_st_box(detail, Vector3(10.0, h * 0.94, 16.0), out * (r + 4.0) + Vector3(0, y + h * 0.47, 0), yaw)
			# Arcade: two rows of tall dark openings between the ribs, a few lit.
			var a2 := a + PI / count
			var o2 := Vector3(cos(a2), 0, sin(a2))
			for row in [0.32, 0.7]:
				var oh := minf(h * 0.18, 70.0)
				var target: SurfaceTool = lit if (k * 7 + int(row * 10.0) + ti) % 9 == 0 else shade
				_st_box(target, Vector3(r * TAU / count * 0.45, oh, 3.0), o2 * (r + 0.8) + Vector3(0, y + h * row, 0), -a2)
				_st_box(detail, Vector3(r * TAU / count * 0.6, 4.0, 5.0), o2 * (r + 1.5) + Vector3(0, y + h * row + oh * 0.5 + 2.0, 0), -a2)
		y += h
	# The spiral road: the way up, winding round the whole tower (the later stages climb
	# it). A deck on struts, ~2.5 turns, from the foot to the clock face.
	var turns := 2.6
	var steps := 420
	var y0 := -40.0
	var y1 := y - 200.0
	var prev := Vector3.ZERO
	for i in steps + 1:
		var t := float(i) / steps
		var ry := lerpf(y0, y1, t)
		var rr := 300.0
		for tr in tier_r:
			if ry < tr.x:
				rr = tr.y
				break
		var a := TAU * turns * t + 1.2
		var p := Vector3(cos(a) * (rr + 34.0), ry, sin(a) * (rr + 34.0))
		if i > 0:
			var d := p - prev
			var mid := (p + prev) * 0.5
			var seg_yaw := atan2(-d.z, d.x)
			_st_box(detail, Vector3(Vector2(d.x, d.z).length() + 1.0, 6.0, 40.0), mid, seg_yaw)
			_st_box(detail, Vector3(Vector2(d.x, d.z).length() + 1.0, 5.0, 3.0), mid + Vector3(cos(a), 0, sin(a)) * 19.0 + Vector3(0, 5, 0), seg_yaw)
			if i % 6 == 0:  # strut back to the wall
				var o := Vector3(cos(a), 0, sin(a))
				_st_box(detail, Vector3(8.0, 50.0, 36.0), o * (rr + 16.0) + Vector3(0, ry - 26.0, 0), -a)
		prev = p
	for spec in [[detail, stone], [shade, _flat(Color(0.05, 0.045, 0.04))], [lit, _glow(Color(1.0, 0.72, 0.4), 1.4)]]:
		var st: SurfaceTool = spec[0]
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = spec[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	# Clock face on the side facing the Lowlands (+z), high on the top drum.
	var face_y := y - 140.0
	var face := Node3D.new()
	face.position = Vector3(0, face_y, 188.0)
	root.add_child(face)
	_cyl(face, 120.0, 120.0, 6.0, Vector3.ZERO, _flat(Color(0.82, 0.78, 0.66)), 64).rotation.x = PI * 0.5
	_cyl(face, 128.0, 128.0, 4.0, Vector3(0, 0, -1.0), _glow(Color(1.0, 0.78, 0.4), 2.2), 64).rotation.x = PI * 0.5
	for k in 12:
		var a := TAU * k / 12.0
		var mark := _box(face, Vector3(5.0, 22.0 if k % 3 == 0 else 12.0, 2.0), Vector3(sin(a) * 104.0, cos(a) * 104.0, 3.5), dark)
		mark.rotation.z = -a
	for spec in [[0.62, 9.0, 90.0], [0.95, 6.0, 0.0]]:
		var hand := Node3D.new()
		hand.position = Vector3(0, 0, 5.0)
		face.add_child(hand)
		_box(hand, Vector3(spec[1], 120.0 * spec[0], 1.5), Vector3(0, 60.0 * spec[0], 0), dark)
		hand.rotation_degrees.z = spec[2]
		_tower_hands.append(hand)
	_cyl(face, 10.0, 10.0, 3.0, Vector3(0, 0, 6.0), dark, 24).rotation.x = PI * 0.5
	# Crown: a broken ring of spires with a light at the top.
	for k in 10:
		var a := TAU * k / 10.0
		_cyl(root, 6.0, 14.0, 120.0 + (k % 3) * 40.0, Vector3(cos(a) * 130.0, y + 60.0, sin(a) * 130.0), stone, 8)
	var beacon := OmniLight3D.new()
	beacon.position = Vector3(0, y + 80.0, 0)
	beacon.light_color = Color(1.0, 0.8, 0.5)
	beacon.light_energy = 8.0
	beacon.omni_range = 600.0
	root.add_child(beacon)


# --- Small helpers ---------------------------------------------------------------------

## Append a box (flat-shaded) to a SurfaceTool: size, centre, yaw.
func _st_box(st: SurfaceTool, size: Vector3, center: Vector3, yaw: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	var h := size * 0.5
	var c := [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
		Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]
	# Faces as quads, counter-clockwise seen from outside; emitted reversed (Godot's
	# front faces are clockwise).
	var faces := [[0, 3, 2, 1], [4, 5, 6, 7], [0, 4, 7, 3], [1, 2, 6, 5], [3, 7, 6, 2], [0, 1, 5, 4]]
	st.set_smooth_group(0xFFFFFFFF)
	for f in faces:
		var q := [center + b * c[f[0]], center + b * c[f[1]], center + b * c[f[2]], center + b * c[f[3]]]
		for id in [0, 2, 1, 0, 3, 2]:
			st.set_uv(Vector2(q[id].x + q[id].z, q[id].y) * 0.02)
			st.add_vertex(q[id])

func _flat(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _glow(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c * 0.3
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


func _box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _cyl(parent: Node, top: float, bottom: float, h: float, pos: Vector3, mat: Material, segs := 24) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi
