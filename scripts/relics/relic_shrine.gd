extends Node3D
## A place in a stage where relics come from. Look at it and press F.
##   kind "reliquary" - a gilded casket on a plinth: choose 1 of 3 (Worn, sometimes Gilded). Once.
##   kind "trial"     - a ring of standing stones: start it, survive `trial_time` seconds of
##                      enemies, then choose 1 of 2 Gilded relics.
##   kind "sword"     - the Sword in the Stone: pull it once you have `sword_kills` kills this era.
##   kind "pedestal"  - one relic (`relic_id`) floating over a stone: take it.
## Built in code; the stage run places them (a fixed template for now - random later).

const DB = preload("res://scripts/relics/relic_db.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const BELL_SOUND := preload("res://assets/sounds/bell_toll.wav")

@export var kind := "reliquary"
@export var relic_id := ""
@export var trial_time := 45.0
@export var sword_kills := 100

var used := false
var director: Node
## The stage's own stone / rock materials (set by the stage run; plain grey otherwise).
var stone: Material
var rock: Material
var _trial_left := -1.0
var _spawn_t := 0.0
var _lid: Node3D
var _light: OmniLight3D
var _label: Label3D
var _gem: MeshInstance3D
var _sword: Node3D
var _stone_mat: StandardMaterial3D
var _gold_mat: StandardMaterial3D


func _ready() -> void:
	add_to_group("relic_sites")
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(0.46, 0.44, 0.4)
	plain.roughness = 0.95
	_stone_mat = plain
	var stone_m: Material = stone if stone else plain
	var rock_m: Material = rock if rock else stone_m
	_gold_mat = StandardMaterial3D.new()
	_gold_mat.albedo_color = Color(0.85, 0.65, 0.25)
	_gold_mat.metallic = 0.9
	_gold_mat.roughness = 0.3
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.8, 0.45)
	_light.light_energy = 1.6
	_light.omni_range = 6.0
	_light.position.y = 2.0
	add_child(_light)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 40
	_label.outline_size = 10
	_label.pixel_size = 0.01
	_label.no_depth_test = true
	_label.fixed_size = false
	_label.position.y = 3.4
	add_child(_label)
	match kind:
		"reliquary":
			_box(Vector3(2.4, 0.3, 1.8), Vector3(0, 0.15, 0), stone_m)
			_box(Vector3(1.8, 1.0, 1.2), Vector3(0, 0.75, 0), stone_m)
			for x in [-1.3, 1.3]:
				_box(Vector3(0.35, 2.6, 0.35), Vector3(x, 1.3, -0.6), stone_m)
			_box(Vector3(3.0, 0.35, 0.5), Vector3(0, 2.75, -0.6), stone_m)
			_box(Vector3(1.0, 0.5, 0.6), Vector3(0, 1.5, 0), _gold_mat, false)
			_lid = Node3D.new()
			_lid.position = Vector3(0, 1.75, 0.3)
			add_child(_lid)
			var lid := _box(Vector3(1.04, 0.22, 0.64), Vector3(0, 0.11, -0.3), _gold_mat, false)
			lid.get_parent().remove_child(lid)
			_lid.add_child(lid)
			_label.text = "RELIQUARY"
			_label.modulate = Color(1.0, 0.85, 0.5)
		"trial":
			for i in 5:
				var a := TAU * i / 5.0
				var h := 3.0 + 0.6 * sin(i * 2.3)
				var menhir := _box(Vector3(1.1, h, 0.7), Vector3(cos(a) * 6.0, h * 0.5 - 0.3, sin(a) * 6.0), rock_m)
				menhir.rotation = Vector3(0.05 * sin(i * 1.7), -a, 0.06 * cos(i * 2.1))
				menhir.scale = Vector3(1.0, 1.0, 1.0)
			_box(Vector3(1.6, 0.9, 1.6), Vector3(0, 0.45, 0), stone_m)
			_box(Vector3(2.2, 0.25, 2.2), Vector3(0, 0.1, 0), stone_m)
			for i in 3:
				var candle := _cyl(0.05, 0.25, Vector3(-0.4 + 0.4 * i, 1.03, 0.4), Color(0.92, 0.88, 0.75))
				candle.name = "Candle%d" % i
			_light.light_color = Color(1.0, 0.55, 0.25)
			_label.text = "TRIAL SHRINE"
			_label.modulate = Color(1.0, 0.6, 0.35)
		"sword":
			# A craggy boulder: a few tilted blocks of the stage's rock.
			var crag := [[Vector3(2.6, 1.4, 2.2), Vector3(0, 0.3, 0), Vector3(0.1, 0.3, -0.05)],
				[Vector3(1.7, 1.2, 1.6), Vector3(0.5, 1.0, 0.2), Vector3(-0.2, 0.9, 0.15)],
				[Vector3(1.4, 0.9, 1.3), Vector3(-0.7, 0.9, -0.3), Vector3(0.25, -0.4, 0.1)],
				[Vector3(1.2, 0.8, 1.0), Vector3(0.1, 1.55, -0.1), Vector3(0.15, 0.2, -0.2)]]
			for c in crag:
				var b := _box(c[0], c[1], rock_m, false)
				b.rotation = c[2]
			_collider(Vector3(3.0, 2.0, 2.6), Vector3(0, 0.6, 0))
			_sword = Node3D.new()
			_sword.position = Vector3(0, 1.5, 0)
			_sword.rotation_degrees = Vector3(0, 30, 8)
			add_child(_sword)
			var steel := StandardMaterial3D.new()
			steel.albedo_color = Color(0.8, 0.82, 0.86)
			steel.metallic = 1.0
			steel.roughness = 0.2
			steel.emission_enabled = true
			steel.emission = Color(0.5, 0.75, 1.0)
			steel.emission_energy_multiplier = 0.4
			_box(Vector3(0.12, 1.5, 0.03), Vector3(0, 0.55, 0), steel, false, _sword)
			_box(Vector3(0.6, 0.08, 0.1), Vector3(0, 1.32, 0), _gold_mat, false, _sword)
			_box(Vector3(0.07, 0.4, 0.07), Vector3(0, 1.56, 0), _gold_mat, false, _sword)
			_light.light_color = Color(0.6, 0.8, 1.0)
			_label.modulate = Color(0.65, 0.85, 1.0)
			_label.text = "THE SWORD IN THE STONE"
		"pedestal":
			_box(Vector3(0.9, 1.0, 0.9), Vector3(0, 0.5, 0), stone_m)
			_gem = MeshInstance3D.new()
			var gm := SphereMesh.new()
			gm.radius = 0.22
			gm.height = 0.44
			gm.radial_segments = 6
			gm.rings = 3
			_gem.mesh = gm
			_gem.position.y = 1.55
			var col := DB.color(relic_id)
			_gem.material_override = Vfx.energy_mat(col, 3.0, 1.0)
			add_child(_gem)
			_light.light_color = col
			_label.text = String(DB.info(relic_id).get("name", "RELIC")).to_upper()
			_label.modulate = col
			_label.position.y = 2.3


func _box(size: Vector3, pos: Vector3, mat: Material, collide := true, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	(parent if parent else self).add_child(mi)
	if collide:
		_collider(size, pos, mi.rotation)
	return mi


func _cyl(r: float, h: float, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mi.mesh = mesh
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = Color(1.0, 0.6, 0.25)
	m.emission_energy_multiplier = 0.3
	mi.material_override = m
	add_child(mi)
	return mi


func _collider(size: Vector3, pos: Vector3, rot := Vector3.ZERO) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	shape.shape = b
	shape.position = pos
	shape.rotation = rot
	body.add_child(shape)
	add_child(body)


func _bag() -> Node:
	return get_tree().get_first_node_in_group("relic_bag")


func get_prompt() -> String:
	if used:
		return ""
	match kind:
		"reliquary":
			return "[F]  Open the reliquary  -  choose a relic"
		"trial":
			return "" if _trial_left >= 0.0 else "[F]  Begin the trial  -  survive %d s for a Gilded relic" % int(trial_time)
		"sword":
			var bag := _bag()
			var k: int = bag.get("kills_this_era") if bag else 0
			if k >= sword_kills:
				return "[F]  Pull the sword"
			return "The sword will not move.  Kills this era: %d / %d" % [k, sword_kills]
		"pedestal":
			var r := DB.info(relic_id)
			return "[F]  Take %s  -  %s" % [r.get("name", "?"), r.get("desc", "")]
	return ""


func interact() -> void:
	var bag := _bag()
	if used or bag == null:
		return
	match kind:
		"reliquary":
			used = true
			var ids: Array[String] = []
			for i in 3:
				var rarity := DB.GILDED if randf() < 0.3 else DB.WORN
				var got: Array[String] = bag.call("roll", [rarity], 6)
				for id in got:
					if not ids.has(id):
						ids.append(id)
						break
			create_tween().tween_property(_lid, "rotation:x", deg_to_rad(-110.0), 0.4).set_trans(Tween.TRANS_BACK)
			Fx.burst(self, global_position + Vector3(0, 1.6, 0), Color(1.0, 0.8, 0.4), 40, 6.0, 0.08, 0.8)
			_light.light_energy = 0.4
			_label.text = ""
			bag.call("offer", ids, "THE RELIQUARY  -  CHOOSE A RELIC")
		"trial":
			if _trial_left >= 0.0:
				return
			_trial_left = trial_time
			_spawn_t = 0.0
			Sfx.play_3d(self, BELL_SOUND, global_position, -4.0, 0.0)
			bag.call("show_toast", "THE TRIAL BEGINS", "Survive %d seconds" % int(trial_time), Color(1.0, 0.6, 0.35))
		"sword":
			if int(bag.get("kills_this_era")) < sword_kills:
				return
			used = true
			var tw := create_tween()
			tw.tween_property(_sword, "position:y", 4.0, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_callback(_sword.queue_free)
			Fx.burst(self, global_position + Vector3(0, 2.0, 0), Color(0.7, 0.85, 1.0), 60, 9.0, 0.1, 1.0)
			_label.text = ""
			bag.call("add", "sword")
		"pedestal":
			used = true
			Fx.burst(self, _gem.global_position, DB.color(relic_id), 30, 5.0, 0.08, 0.6)
			bag.call("add", relic_id)
			queue_free()


func _process(delta: float) -> void:
	if _gem:
		_gem.rotation.y += delta * 1.5
		_gem.position.y = 1.55 + sin(Time.get_ticks_msec() * 0.003) * 0.08
	if kind == "sword" and not used and _label:
		var bag := _bag()
		var k: int = bag.get("kills_this_era") if bag else 0
		_label.text = "THE SWORD IN THE STONE\n%d / %d" % [mini(k, sword_kills), sword_kills]
	if kind == "trial" and _trial_left >= 0.0 and not used:
		_trial_left -= delta
		_label.text = "SURVIVE  %d" % ceili(maxf(_trial_left, 0.0))
		_spawn_t -= delta
		if _spawn_t <= 0.0 and _trial_left > 4.0:
			_spawn_t = 7.0
			_spawn_pack()
		if _trial_left <= 0.0:
			used = true
			_label.text = ""
			_light.light_energy = 0.4
			Fx.burst(self, global_position + Vector3(0, 1.5, 0), Color(1.0, 0.7, 0.3), 60, 8.0, 0.1, 1.0)
			var bag := _bag()
			if bag:
				bag.call("offer", bag.call("roll", [DB.GILDED], 2), "TRIAL WON  -  CHOOSE A GILDED RELIC")


func _spawn_pack() -> void:
	if director == null or not is_instance_valid(director) or not director.has_method("spawn"):
		return
	for i in 4:
		var a := randf() * TAU
		var p := global_position + Vector3(cos(a), 0, sin(a)) * randf_range(9.0, 14.0)
		var level: Node = director.get("level")
		if level and level.has_method("ground"):
			p.y = level.call("ground", p.x, p.z)
		director.call("spawn", "statue" if randf() < 0.5 else "bust", p)
