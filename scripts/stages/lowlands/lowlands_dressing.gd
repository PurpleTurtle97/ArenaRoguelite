extends RefCounted
## Dresses the Lowlands: everything placed on top of the terrain.
##   ruins     spawn gatehouse, the ridge aqueduct and its broken branch to the bell
##             outcrop, the drowned village and its watchtower, the marsh colonnade,
##             walls along the old road
##   bell      the bell tower on the outcrop (the stage's landmark and objective), with
##             frozen leaves hanging in the air around it
##   nature    boulders, dead trees, grass and reeds
##   travel    boardwalks across the marsh, updraft vents, stairs
##   chests    a few, off the main road (rewards for exploring)
## All positions come from lowlands_layout.gd.

const Layout = preload("res://scripts/stages/lowlands/lowlands_layout.gd")
const Tex = preload("res://scripts/stages/texture_sets.gd")
const Ruins = preload("res://scripts/stages/ruins.gd")
const Nature = preload("res://scripts/stages/nature.gd")
const Foliage = preload("res://scripts/stages/foliage.gd")
const Vent = preload("res://scripts/stages/vent.gd")
const Props = preload("res://scripts/stages/props.gd")
const STONE_SHADER := preload("res://scripts/stages/shaders/stone.gdshader")
const CHEST := preload("res://scripts/dungeon/chest.gd")

var stage: Node3D
var ground: Callable
var ruins: Ruins
var nature: Nature
var props: Props
var stone: ShaderMaterial
var stone_dark: ShaderMaterial
var rock: ShaderMaterial
var wood: Material
var bark: ShaderMaterial
var bell_point := Vector3.ZERO
var bell_node: Node3D
var chest_points: Array[Vector3] = []
var rng := RandomNumberGenerator.new()
var _t := 0
var _timing := {}   # build time per part (ms), for profiling


func build(s: Node3D) -> void:
	stage = s
	ground = s.ground
	rng.seed = 4242
	_materials()
	var r := Node3D.new()
	r.name = "Ruins"
	stage.add_child(r)
	ruins = Ruins.new(r, ground, stone, wood, 17)
	var n := Node3D.new()
	n.name = "Nature"
	stage.add_child(n)
	nature = Nature.new(n, ground, rock, bark, 23)
	var pr := Node3D.new()
	pr.name = "Props"
	stage.add_child(pr)
	props = Props.new(pr)
	_t = Time.get_ticks_usec()
	_gatehouse()
	_timing["gatehouse"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_aqueduct()
	_timing["aqueduct"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_village()
	_timing["village"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_marsh_colonnade()
	_timing["marsh_colonnade"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_road_walls()
	_timing["road_walls"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_bell_tower()
	_timing["bell_tower"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_boardwalks()
	_timing["boardwalks"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_vents()
	_timing["vents"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_rocks_and_trees()
	_timing["rocks_and_trees"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_foliage()
	_timing["foliage"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_scanned_props()
	_timing["scanned_props"] = (Time.get_ticks_usec() - _t) / 1000
	_t = Time.get_ticks_usec()
	_chests()
	_timing["chests"] = (Time.get_ticks_usec() - _t) / 1000


# --- Materials -------------------------------------------------------------------------

func _stone_mat(id: String, fallback: Color, moss := 0.6, scale := 0.45, tint := Color.WHITE) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = STONE_SHADER
	if Tex.has_set(id):
		var t := Tex.get_set(id)
		m.set_shader_parameter("albedo_tex", t["albedo"])
		m.set_shader_parameter("normal_tex", t["normal"])
		m.set_shader_parameter("rough_tex", t["roughness"])
		if t["ao"]:
			m.set_shader_parameter("ao_tex", t["ao"])
		m.set_shader_parameter("tint", tint)
	else:
		m.set_shader_parameter("tint", fallback)
	if Tex.has_set("Ground037"):
		m.set_shader_parameter("moss_tex", Tex.get_set("Ground037")["albedo"])
		m.set_shader_parameter("moss_tint", Color(0.8, 0.85, 0.6))
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	fn.fractal_octaves = 3
	nt.noise = fn
	m.set_shader_parameter("noise_tex", nt)
	m.set_shader_parameter("moss_amount", moss)
	m.set_shader_parameter("scale", scale)
	return m


func _materials() -> void:
	stone = _stone_mat("Bricks108A", Color(0.56, 0.53, 0.48), 0.6, 0.7)
	stone_dark = _stone_mat("Bricks108A", Color(0.36, 0.34, 0.31), 0.4, 0.7, Color(0.7, 0.68, 0.64))
	rock = _stone_mat("Rock064", Color(0.5, 0.48, 0.44), 0.75, 0.22)
	bark = _stone_mat("Bark014", Color(0.3, 0.26, 0.22), 0.25, 0.7)
	bark.set_shader_parameter("grime_height", 0.4)
	if Tex.has_set("Planks040"):
		wood = Tex.standard("Planks040", 0.5, Color(0.8, 0.74, 0.66), true)
	else:
		var w := StandardMaterial3D.new()
		w.albedo_color = Color(0.32, 0.25, 0.18)
		w.roughness = 0.9
		wood = w


func _gp(x: float, z: float) -> Vector3:
	return Vector3(x, ground.call(x, z), z)


# --- Ruins -----------------------------------------------------------------------------

## Spawn: a ruined gatehouse on the hill. You start inside the gate, looking north down
## the valley at the marsh, the bell tower on its outcrop, and the Keeper's tower beyond.
func _gatehouse() -> void:
	var c := Layout.SPAWN
	var gy: float = ground.call(c.x, c.z)
	for side in [-1, 1]:
		var tx: float = c.x + side * 7.0
		ruins.block(Vector3(tx, gy - 0.5, c.z), Vector3(5.0, 11.0 + side * 1.5, 5.0), 0.0, stone_dark)
		ruins.block(Vector3(tx, gy + 11.5 + side * 1.5 - 0.5, c.z), Vector3(5.8, 0.8, 5.8), 0.0, stone_dark)
		# Wall running off each side of the gate.
		ruins.wall(Vector3(tx + side * 2.5, 0, c.z), Vector3(tx + side * 26.0, 0, c.z + 6.0), 5.5, 1.0, 0.55, stone)
	# The arch over the gate.
	ruins.arch(Vector3(c.x, gy - 0.5, c.z), 0.0, 9.0, 8.7, 4.0, 3.4, 4.2, stone_dark)
	# Stairs up the east tower's side onto the arch (a vantage point at the start).
	ruins.stairs(Vector3(c.x + 9.5, gy, c.z + 9.0), Vector3(c.x + 9.5, gy + 8.2, c.z + 2.6), 2.2, stone)
	# Torches either side of the gate.
	for side in [-1, 1]:
		_torch(Vector3(c.x + side * 4.3, gy + 3.0, c.z - 2.7))


## The ridge aqueduct: runs north along the high ground, then a branch strikes east
## across the low ground toward the bell outcrop on 20 m piers. Two spans have fallen
## (jump, or wall-run along the piers). The deck is the fast high route to the bell.
func _aqueduct() -> void:
	var x := Layout.AQUEDUCT_X
	var deck := 23.0
	ruins.aqueduct([Vector3(x, 0, 66), Vector3(x, 0, -96)], deck, 4.0, 9.0, [6, 12])
	ruins.aqueduct([Vector3(x, 0, -96), Vector3(-40, 0, -104)], deck, 4.0, 9.0, [4])
	# The branch ends broken over the outcrop: a drop down to the bell.
	# A ruined stair tower at the south end climbs from the ridge onto the deck.
	var s := Vector3(x, 0, 74)
	var gy: float = ground.call(s.x, s.z)
	ruins.block(Vector3(s.x - 4.0, gy - 0.5, s.z + 2.0), Vector3(3.0, deck - gy + 0.5, 6.0), 0.0, stone_dark)
	ruins.stairs(Vector3(s.x + 3.5, gy, s.z + 10.0), Vector3(s.x + 0.5, deck + 0.5, s.z - 7.5), 3.0, stone)


## The drowned village to the east: low stone houses on terraces, half the roofs gone,
## a lane through the middle, and a watchtower you reach with the vent.
func _village() -> void:
	var c := Layout.VILLAGE
	var houses := [
		[Vector2(-18, -14), Vector2(8, 6), 0.1], [Vector2(-4, -22), Vector2(7, 9), 1.6],
		[Vector2(14, -16), Vector2(9, 7), -0.2], [Vector2(22, 2), Vector2(7, 7), 1.4],
		[Vector2(-20, 8), Vector2(10, 7), 0.05], [Vector2(-4, 18), Vector2(8, 8), -1.5],
		[Vector2(16, 20), Vector2(7, 9), 0.3], [Vector2(32, -26), Vector2(6, 6), 0.9],
	]
	for i in houses.size():
		var h: Array = houses[i]
		var p: Vector2 = h[0]
		ruins.house(Vector3(c.x + p.x, 0, c.z + p.y), h[1], h[2], [0.25, 0.6, 0.4, 0.8, 0.3, 0.55, 0.45, 0.9][i])
	# Low terrace walls (retaining walls down toward the marsh).
	ruins.wall(Vector3(c.x - 34, 0, c.z - 36), Vector3(c.x - 38, 0, c.z + 30), 2.2, 1.2, 0.3, stone)
	ruins.wall(Vector3(c.x - 26, 0, c.z + 34), Vector3(c.x + 26, 0, c.z + 40), 2.0, 1.2, 0.35, stone)
	# Watchtower: four corner piers and a lookout deck at 17 m (vent beside it).
	var t := Vector3(112, 0, -14)
	var gy: float = ground.call(t.x, t.z)
	for k in 4:
		var o := Vector3(-2.6 if k % 2 == 0 else 2.6, 0, -2.6 if k < 2 else 2.6)
		ruins.block(Vector3(t.x + o.x, gy - 0.5, t.z + o.z), Vector3(1.6, 17.5, 1.6), 0.0, stone_dark)
	ruins.block(Vector3(t.x, gy + 17.0, t.z), Vector3(7.6, 0.6, 7.6), 0.0, stone_dark)
	for k in 4:
		var a := k * PI * 0.5
		var o := Vector3(cos(a), 0, sin(a)) * 3.6
		ruins.block(Vector3(t.x + o.x, gy + 17.6, t.z + o.z), Vector3(7.6 if k % 2 else 0.4, 1.0, 0.4 if k % 2 else 7.6), 0.0, stone)
	_torch(Vector3(t.x, gy + 18.6, t.z))


## A colonnade that used to cross the marsh: pillars standing in the water, a few still
## carrying lintels (run along them), most snapped.
func _marsh_colonnade() -> void:
	var a := Vector2(-40, 30)
	var b := Vector2(54, -46)
	var n := 14
	var prev := Vector3.ZERO
	var prev_whole := false
	for i in n:
		var t := float(i) / (n - 1)
		var p := a.lerp(b, t) + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		var whole := rng.randf() < 0.45
		ruins.pillar(Vector3(p.x, 0, p.y), 0.7, 7.5, not whole, stone)
		var top: float = ground.call(p.x, p.y) + 0.4 + 7.5 + 0.5
		if whole and prev_whole:
			var mid := (prev + Vector3(p.x, top, p.y)) * 0.5
			var d := Vector3(p.x, top, p.y) - prev
			ruins.block(Vector3(mid.x, minf(prev.y, top), mid.z), Vector3(Vector2(d.x, d.z).length() + 1.2, 0.8, 1.5),
				atan2(-d.z, d.x), stone)
		prev = Vector3(p.x, top, p.y)
		prev_whole = whole


## Broken walls along stretches of the old road (cover, and wall-run lines).
func _road_walls() -> void:
	var segs := [[2, 3, 1], [4, 5, -1], [6, 7, 1], [7, 8, -1]]
	for s in segs:
		var a: Vector2 = Layout.ROAD[s[0]]
		var b: Vector2 = Layout.ROAD[s[1]]
		var d := (b - a).normalized()
		var off: Vector2 = Vector2(-d.y, d.x) * 5.5 * float(s[2])
		ruins.wall(Vector3(a.x + off.x, 0, a.y + off.y), Vector3(b.x + off.x, 0, b.y + off.y), 3.6, 0.8, 0.5, stone)
	# Milestones.
	for i in [1, 3, 5, 8]:
		var p: Vector2 = Layout.ROAD[i]
		ruins.block(Vector3(p.x + 3.0, ground.call(p.x + 3.0, p.y) - 0.3, p.y), Vector3(0.6, 1.6, 0.4), rng.randf() * TAU, stone_dark)


# --- The bell --------------------------------------------------------------------------

## The bell tower on the outcrop: a broken campanile, 26 m, with the great bronze bell
## hanging in its open top and a warm light - visible from the spawn and the ridge.
## Around it leaves and debris hang frozen in the air (time is already wrong here).
func _bell_tower() -> void:
	var c := Layout.BELL
	var gy: float = ground.call(c.x, c.z)
	var root := Node3D.new()
	root.name = "BellTower"
	root.position = Vector3(c.x, gy, c.z)
	stage.add_child(root)
	bell_node = root
	# Shaft (four thick walls, a doorway on the south side).
	var h := 18.0
	for k in 4:
		var a := k * PI * 0.5
		var o := Vector3(sin(a), 0, cos(a)) * 3.2
		var size := Vector3(7.4, h, 1.0) if k % 2 == 0 else Vector3(1.0, h, 7.4)
		if k == 0:  # south wall: two halves with a door between
			ruins.block(Vector3(c.x - 2.5, gy - 0.5, c.z + 3.2), Vector3(2.4, h, 1.0), 0.0, stone_dark)
			ruins.block(Vector3(c.x + 2.5, gy - 0.5, c.z + 3.2), Vector3(2.4, h, 1.0), 0.0, stone_dark)
			ruins.block(Vector3(c.x, gy + 3.2, c.z + 3.2), Vector3(2.6, h - 3.7, 1.0), 0.0, stone_dark)
		else:
			ruins.block(Vector3(c.x + o.x, gy - 0.5, c.z + o.z), size, 0.0, stone_dark)
	# Belfry: four corner piers with an open top, then a broken cap.
	for k in 4:
		var o := Vector3(-3.0 if k % 2 == 0 else 3.0, 0, -3.0 if k < 2 else 3.0)
		ruins.block(Vector3(c.x + o.x, gy + h - 0.5, c.z + o.z), Vector3(1.6, 7.0, 1.6), 0.0, stone)
	ruins.block(Vector3(c.x, gy + h - 0.6, c.z), Vector3(7.6, 0.6, 7.6), 0.0, stone)
	ruins.block(Vector3(c.x, gy + h + 6.5, c.z), Vector3(8.2, 1.2, 8.2), 0.0, stone_dark)
	ruins.block(Vector3(c.x - 1.0, gy + h + 7.7, c.z + 0.5), Vector3(5.0, 2.4, 5.0), 0.35, stone_dark, Vector3(0.12, 0, -0.08))
	# The bell (bronze, green with age) hanging from a beam.
	var bronze := StandardMaterial3D.new()
	bronze.albedo_color = Color(0.42, 0.33, 0.2)
	bronze.metallic = 0.85
	bronze.roughness = 0.42
	var verd := StandardMaterial3D.new()
	verd.albedo_color = Color(0.3, 0.42, 0.36)
	verd.metallic = 0.3
	verd.roughness = 0.75
	var bell := Node3D.new()
	bell.name = "Bell"
	bell.position = Vector3(0, h + 4.8, 0)
	root.add_child(bell)
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.9
	cm.bottom_radius = 1.9
	cm.height = 2.8
	cm.radial_segments = 28
	body.mesh = cm
	body.position.y = -1.4
	body.material_override = bronze
	bell.add_child(body)
	var crown := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.95
	sm.height = 1.2
	crown.mesh = sm
	crown.material_override = verd
	bell.add_child(crown)
	var lip := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.75
	tm.outer_radius = 2.05
	lip.mesh = tm
	lip.position.y = -2.75
	lip.material_override = verd
	bell.add_child(lip)
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(7.0, 0.5, 0.5)
	beam.mesh = bm
	beam.position = Vector3(0, 0.6, 0)
	beam.material_override = wood
	bell.add_child(beam)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.76, 0.42)
	light.light_energy = 3.0
	light.omni_range = 26.0
	light.position = Vector3(0, h + 2.0, 0)
	light.shadow_enabled = true
	root.add_child(light)
	bell_point = Vector3(c.x, gy, c.z + 6.0)
	# The arena around it: a ring of broken walls and snapped columns (the hold zone).
	for k in 9:
		var a := TAU * k / 9.0 + 0.2
		var p := Vector3(c.x + cos(a) * 20.0, 0, c.z + sin(a) * 17.0)
		if k % 3 == 0:
			ruins.pillar(p, 0.65, 6.5, rng.randf() < 0.5, stone)
		else:
			var t := Vector3(-sin(a), 0, cos(a)) * 4.5
			ruins.wall(p - t, p + t, 3.2, 0.8, 0.6, stone)
	_frozen_leaves(Vector3(c.x, gy, c.z), 30.0)


## Leaves, twigs and grit hanging motionless in mid-air around the bell, turning very
## slowly - the first hint that time is wrong. (Pure visuals, no collision.)
func _frozen_leaves(center: Vector3, radius: float) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.11)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.4, 0.2)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.8
	m.emission_enabled = true
	m.emission = Color(1.0, 0.75, 0.4)
	m.emission_energy_multiplier = 0.25
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = 900
	for i in mm.instance_count:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * radius
		var x := center.x + cos(a) * r
		var z := center.z + sin(a) * r
		var y: float = ground.call(x, z) + rng.randf_range(0.4, 9.0) * (1.0 - r / radius * 0.5)
		var basis := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
		var sc := rng.randf_range(0.6, 1.5)
		mm.set_instance_transform(i, Transform3D(basis.scaled(Vector3.ONE * sc), Vector3(x, y, z)))
		var tone := rng.randf()
		mm.set_instance_color(i, Color(0.45 + tone * 0.3, 0.32 + tone * 0.15, 0.16, 1.0) if tone > 0.25 else Color(0.35, 0.33, 0.3))
	m.vertex_color_use_as_albedo = true
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "FrozenLeaves"
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(mmi)


# --- Travel ----------------------------------------------------------------------------

## Plank boardwalks on posts across the marsh, sagging and broken in places.
func _boardwalks() -> void:
	for line in Layout.BOARDWALKS:
		for i in line.size() - 1:
			var a: Vector2 = line[i]
			var b: Vector2 = line[i + 1]
			var d := b - a
			var n := int(d.length() / 2.4)
			var yaw := atan2(-d.y, d.x)
			for k in n:
				if rng.randf() < 0.07:
					continue  # a missing section
				var p := a + d * ((k + 0.5) / n)
				var y: float = maxf(ground.call(p.x, p.y), Layout.WATER) + 0.45 + sin(k * 0.7) * 0.06
				ruins.block(Vector3(p.x, y - 0.12, p.y), Vector3(d.length() / n + 0.06, 0.14, 2.2), yaw, wood,
					Vector3(0, 0, rng.randf_range(-0.04, 0.04)))
				if k % 2 == 0:
					for side in [-1, 1]:
						var o: Vector2 = Vector2(-d.normalized().y, d.normalized().x) * float(side)
						var q: Vector2 = p + o
						var py: float = ground.call(q.x, q.y)
						ruins.block(Vector3(q.x, py - 0.6, q.y), Vector3(0.22, y - py + 0.95, 0.22), 0.0, wood)


func _vents() -> void:
	var pushes := [Vector3(0, 0, -3.5), Vector3(-6.0, 0, 0), Vector3(-5.0, 0, 0), Vector3(4.0, 0, 0)]
	var powers := [25.0, 25.0, 25.0, 27.0]
	for i in Layout.VENTS.size():
		var p: Vector2 = Layout.VENTS[i]
		var v := Vent.new()
		v.power = powers[i]
		v.push = pushes[i]
		v.stone = stone
		v.position = _gp(p.x, p.y)
		stage.add_child(v)


# --- Nature ----------------------------------------------------------------------------

func _rocks_and_trees() -> void:
	# Boulder clusters: ridge top, outcrop rim, valley floor, marsh islands.
	var clusters := [
		[Vector3(-120, 0, 20), 6, 10.0, Vector2(1.2, 3.5)], [Vector3(-130, 0, -60), 7, 12.0, Vector2(1.5, 4.0)],
		[Vector3(-110, 0, -130), 5, 9.0, Vector2(1.0, 3.0)], [Vector3(-40, 0, -128), 6, 8.0, Vector2(1.5, 3.5)],
		[Vector3(18, 0, -140), 5, 10.0, Vector2(1.2, 3.0)], [Vector3(-36, 0, 84), 5, 9.0, Vector2(1.0, 2.6)],
		[Vector3(40, 0, 96), 4, 8.0, Vector2(1.0, 2.4)], [Vector3(-60, 0, 40), 4, 7.0, Vector2(0.8, 2.2)],
		[Vector3(130, 0, 60), 5, 10.0, Vector2(1.2, 3.0)], [Vector3(60, 0, -120), 6, 12.0, Vector2(1.2, 3.2)],
		[Vector3(-80, 0, -20), 8, 6.0, Vector2(1.5, 4.5)],  # scree under the cliff
		[Vector3(-80, 0, 50), 6, 6.0, Vector2(1.2, 3.5)],
	]
	for c in clusters:
		for i in int(c[1]):
			var a := rng.randf() * TAU
			var rr := sqrt(rng.randf()) * float(c[2])
			var p: Vector3 = c[0] + Vector3(cos(a) * rr, 0, sin(a) * rr)
			_rock(p, rng.randf_range(c[3].x, c[3].y))
	# Single big stones out in the open (cover in fights).
	for i in 40:
		var x := rng.randf_range(-150, 150)
		var z := rng.randf_range(-150, 150)
		if Layout.marsh_t(x, z) > 0.5 or Layout.dist_to_polyline(Vector2(x, z), Layout.ROAD) < 6.0:
			continue
		if Vector2(x - Layout.SPAWN.x, z - Layout.SPAWN.z).length() < 16.0:
			continue
		_rock(Vector3(x, 0, z), rng.randf_range(0.6, 2.2))
	# Dead trees: along the marsh edge and scattered on the low ground.
	var placed := 0
	var tries := 0
	while placed < 46 and tries < 2000:
		tries += 1
		var x := rng.randf_range(-155, 155)
		var z := rng.randf_range(-155, 155)
		var mt := Layout.marsh_t(x, z)
		var edge := mt > 0.15 and mt < 0.75
		if not edge and rng.randf() > 0.25:
			continue
		if Layout.dist_to_polyline(Vector2(x, z), Layout.ROAD) < 5.0:
			continue
		nature.dead_tree(Vector3(x, 0, z), rng.randf_range(6.0, 13.0))
		placed += 1


func _foliage() -> void:
	var f := Foliage.new()
	f.name = "Foliage"
	f.ground = ground
	f.normal = stage.terrain.normal_at
	if Tex.has_set("Ground037"):
		f.ground_texture = Tex.get_set("Ground037")["albedo"]
	stage.add_child(f)
	var grass := func(x: float, z: float) -> float:
		var h: float = ground.call(x, z)
		if h < Layout.WATER + 0.35:
			return 0.0
		if Layout.dist_to_polyline(Vector2(x, z), Layout.ROAD) < 2.6:
			return 0.0
		var slope: float = stage.terrain.slope_at(x, z)
		if slope > 0.45:
			return 0.0
		var patch := Layout._noise.get_noise_2d(x * 3.0, z * 3.0)
		return clampf(1.3 + patch * 1.8, 0.0, 2.6) * (1.0 - slope * 1.8)
	var reeds := func(x: float, z: float) -> float:
		var h: float = ground.call(x, z)
		var depth := Layout.WATER - h
		if depth > 0.7 or depth < -0.5:
			return 0.0
		var patch := Layout._detail.get_noise_2d(x * 1.5, z * 1.5)
		return clampf(patch * 3.0 + 0.6, 0.0, 1.6)
	var half := Layout.PLAY + 20.0
	f.scatter("grass", half, grass, 3)
	f.scatter("reeds", half, reeds, 4)


## A stone: a scanned mossy rock when available (sizes up to ~3 m), else procedural.
func _rock(p: Vector3, size: float) -> void:
	if size <= 3.2 and props.has("rock_moss_set_01"):
		var set_id := "rock_moss_set_01" if rng.randf() < 0.5 else "rock_moss_set_02"
		var part := rng.randi() % props.part_count(set_id)
		props.place(set_id, part, _gp(p.x, p.z), rng.randf() * TAU, size * (0.75 if set_id.ends_with("01") else 1.1), true, 0.25)
	else:
		nature.rock(p, size)


## Scanned props: cliff faces under the ridge, big boulders, fallen logs, stumps, ferns,
## nettles, scattered branches, statues and the village's clutter.
func _scanned_props() -> void:
	# Rock faces breaking up the ridge cliff (facing east, into the valley).
	if props.has("rock_face_01"):
		for i in 14:
			var z := lerpf(50.0, -110.0, float(i) / 13.0) + rng.randf_range(-4, 4)
			var x := Layout.RIDGE_X + 1.0 + rng.randf_range(-1.5, 2.0)
			props.place("rock_face_01", -1, _gp(x, z), PI * 0.5 + rng.randf_range(-0.4, 0.4), rng.randf_range(2.2, 3.6), true, 0.3)
	# Landmark boulders.
	if props.has("boulder_01"):
		for p in [Vector2(-30, 90), Vector2(52, 70), Vector2(-120, -20), Vector2(126, 40), Vector2(36, -128), Vector2(-56, -140)]:
			props.place("boulder_01", -1, _gp(p.x, p.y), rng.randf() * TAU, rng.randf_range(2.5, 4.0), true, 0.3)
	# Fallen logs: on the marsh edges and bridging little channels.
	for id in ["dead_tree_trunk", "dead_tree_trunk_02"]:
		if not props.has(id):
			continue
		var placed := 0
		var tries := 0
		while placed < 9 and tries < 600:
			tries += 1
			var x := rng.randf_range(-100, 120)
			var z := rng.randf_range(-80, 80)
			var mt := Layout.marsh_t(x, z)
			if mt < 0.1 or mt > 0.8:
				continue
			props.place(id, -1, _gp(x, z), rng.randf() * TAU, rng.randf_range(1.6, 2.6), true, 0.15)
			placed += 1
	# Stumps.
	if props.has("tree_stump_01"):
		for i in 18:
			var x := rng.randf_range(-150, 150)
			var z := rng.randf_range(-150, 150)
			if Layout.marsh_t(x, z) > 0.6:
				continue
			props.place("tree_stump_01", -1, _gp(x, z), rng.randf() * TAU, rng.randf_range(0.8, 1.4), true, 0.1)
	# Ferns: in the lee of walls and rocks - along the ridge foot, round the village and
	# the outcrop, under the aqueduct.
	if props.has("fern_02"):
		var ferns := [[], [], [], []]
		for i in 1600:
			var x := rng.randf_range(-160, 160)
			var z := rng.randf_range(-160, 160)
			var near_cliff := absf(x - Layout.RIDGE_X) < 12.0
			var near_ruin := Vector2(x - Layout.VILLAGE.x, z - Layout.VILLAGE.z).length() < 45.0 \
				or Vector2(x - Layout.BELL.x, z - Layout.BELL.z).length() < 40.0 or absf(x - Layout.AQUEDUCT_X) < 8.0
			if not (near_cliff or near_ruin) and rng.randf() > 0.08:
				continue
			var h: float = ground.call(x, z)
			if h < Layout.WATER + 0.3 or stage.terrain.slope_at(x, z) > 0.5:
				continue
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(1.0, 1.8)), Vector3(x, h - 0.02, z))
			ferns[rng.randi() % 4].append(xf)
		for k in 4:
			props.scatter("fern_02", k, ferns[k], 70.0)
	# Nettles round the village and the road (they're tiny in the scan: scale them up).
	if props.has("nettle_plant"):
		var nets := [[], [], [], [], [], []]
		for i in 900:
			var x := rng.randf_range(-160, 160)
			var z := rng.randf_range(-160, 160)
			var rd := Layout.dist_to_polyline(Vector2(x, z), Layout.ROAD)
			var vil := Vector2(x - Layout.VILLAGE.x, z - Layout.VILLAGE.z).length()
			if not ((rd > 3.0 and rd < 7.0) or vil < 40.0):
				continue
			var h: float = ground.call(x, z)
			if h < Layout.WATER + 0.3:
				continue
			nets[rng.randi() % 6].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(4.0, 6.5)), Vector3(x, h - 0.02, z)))
		for k in 6:
			props.scatter("nettle_plant", k, nets[k], 45.0)
	# Dead branches on the ground.
	if props.has("dry_branches_medium_01"):
		var br := [[], [], []]
		for i in 400:
			var x := rng.randf_range(-160, 160)
			var z := rng.randf_range(-160, 160)
			var h: float = ground.call(x, z)
			if h < Layout.WATER + 0.1:
				continue
			br[rng.randi() % 3].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(1.0, 2.0)), Vector3(x, h, z)))
		for k in 3:
			props.scatter("dry_branches_medium_01", k, br[k], 50.0)
	# Statues: at the bell arena's entrance, in the village square, by the road.
	if props.has("gothic_statue"):
		var spots := [[Vector2(Layout.BELL.x + 4, Layout.BELL.z + 26), PI], [Vector2(Layout.VILLAGE.x + 2, Layout.VILLAGE.z + 2), 2.0],
			[Vector2(Layout.ROAD[6].x + 6, Layout.ROAD[6].y), -1.2], [Vector2(-6, 104), 0.2]]
		for sp in spots:
			var p: Vector2 = sp[0]
			ruins.block(_gp(p.x, p.y) - Vector3(0, 0.4, 0), Vector3(2.2, 1.2, 2.2), float(sp[1]), stone_dark)
			props.place("gothic_statue", -1, _gp(p.x, p.y) + Vector3(0, 0.8, 0), float(sp[1]), 1.5, true, 0.0)
	# Village and camp clutter.
	var c := Layout.VILLAGE
	var clutter := [["wooden_barrels_01", Vector2(-12, -8)], ["wooden_barrels_01", Vector2(8, 12)],
		["wooden_crate_01", Vector2(-2, -4)], ["wooden_crate_01", Vector2(18, -6)], ["wooden_crate_01", Vector2(-14, 20)],
		["stone_fire_pit", Vector2(4, 0)]]
	for cl in clutter:
		var p: Vector2 = cl[1]
		if not props.has(cl[0]):
			continue
		if cl[0] == "wooden_barrels_01":
			for k in props.part_count(cl[0]):
				var b := props.place(cl[0], k, _gp(c.x + p.x + rng.randf_range(-1.5, 1.5), c.z + p.y + rng.randf_range(-1.5, 1.5)),
					rng.randf() * TAU, 1.0, k < 2, 0.0)
				if k >= 4:
					break
		else:
			props.place(cl[0], -1, _gp(c.x + p.x, c.z + p.y), rng.randf() * TAU, 1.3, true, 0.0)
	# The start camp inside the gatehouse.
	var s := Layout.SPAWN
	if props.has("stone_fire_pit"):
		props.place("stone_fire_pit", -1, _gp(s.x + 3.0, s.z + 7.0), 0.0, 1.0, true, 0.0)
		_torch(_gp(s.x + 3.0, s.z + 7.0) + Vector3(0, 0.5, 0))
	if props.has("wooden_crate_01"):
		props.place("wooden_crate_01", -1, _gp(s.x - 4.0, s.z + 8.0), 0.4, 1.4, true, 0.0)
	# Lanterns hung along the boardwalks (a few, lit).
	if props.has("wooden_lantern_01"):
		for line in Layout.BOARDWALKS:
			for i in range(1, line.size(), 2):
				var p: Vector2 = line[i]
				var y := maxf(ground.call(p.x, p.y), Layout.WATER) + 0.45
				ruins.block(Vector3(p.x + 1.3, ground.call(p.x + 1.3, p.y) - 0.6, p.y), Vector3(0.2, y + 2.6 - ground.call(p.x + 1.3, p.y), 0.2), 0.0, wood)
				props.place("wooden_lantern_01", -1, Vector3(p.x + 1.3, y + 2.0, p.y), 0.0, 1.6, false, 0.0)
				var l := OmniLight3D.new()
				l.position = Vector3(p.x + 1.3, y + 2.3, p.y)
				l.light_color = Color(1.0, 0.7, 0.38)
				l.light_energy = 1.2
				l.omni_range = 7.0
				stage.add_child(l)


# --- Chests ----------------------------------------------------------------------------

## Off the main line: in village houses, under the aqueduct, on the watchtower, in the
## gatehouse, on a marsh island and on the outcrop's back side.
func _chests() -> void:
	var spots := [
		Vector2(Layout.VILLAGE.x - 4, Layout.VILLAGE.z - 22), Vector2(Layout.VILLAGE.x + 22, Layout.VILLAGE.z + 2),
		Vector2(Layout.AQUEDUCT_X + 4, -40), Vector2(-62, -10), Vector2(30, -30), Vector2(-30, -140),
		Vector2(-12, 120),
	]
	for p in spots:
		var c := Node3D.new()
		c.set_script(CHEST)
		c.position = _gp(p.x, p.y)
		c.rotation.y = rng.randf() * TAU
		stage.add_child(c)
		chest_points.append(c.position)
	# On the watchtower deck.
	var t := Vector3(112, 0, -14)
	var wc := Node3D.new()
	wc.set_script(CHEST)
	wc.position = Vector3(t.x + 1.5, ground.call(t.x, t.z) + 17.6, t.z)
	stage.add_child(wc)


func _torch(pos: Vector3) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = Color(1.0, 0.62, 0.3)
	l.light_energy = 2.2
	l.omni_range = 9.0
	stage.add_child(l)
	var flame := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.4
	flame.mesh = sm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.7, 0.35)
	fm.emission_enabled = true
	fm.emission = Color(1.0, 0.6, 0.25)
	fm.emission_energy_multiplier = 4.0
	flame.material_override = fm
	flame.position = pos
	stage.add_child(flame)
