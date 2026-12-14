extends Node3D
## A run of stage 1, the Lowlands. You arrive at dawn; the sun crosses the sky (7 min).
## Explore, open chests, then ring the bell on the outcrop - or don't: at dusk it tolls
## by itself. Ringing early makes the sun race to dusk. Either way the Keeper notices, and you must hold the ground round the bell for a minute
## while the director throws everything at you. Then time stops around you and the
## debris hanging in the air becomes a stair - climb it to leave the Lowlands.
## Dying restarts the stage.

const Stage = preload("res://scripts/stages/lowlands/lowlands.gd")
const Layout = preload("res://scripts/stages/lowlands/lowlands_layout.gd")
const BellPull = preload("res://scripts/stages/bell_pull.gd")
const Items = preload("res://scripts/dungeon/items.gd")
const Shrine = preload("res://scripts/relics/relic_shrine.gd")
const RelicDB = preload("res://scripts/relics/relic_db.gd")
const Hit = preload("res://scripts/relics/hit.gd")

## Relic sites (a fixed template for now; random placement comes later): kind, x, z, facing.
const RELIC_SITES := [
	["reliquary", 98.0, 4.0, 0.0],      # the drowned village's lane
	["trial", -112.0, -96.0, 0.0],      # north end of the ridge, by the aqueduct
	["sword", -6.0, -30.0, 0.0],        # an island in the marsh, by the boardwalk
]
const Fx = preload("res://scripts/fx/fx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const BELL_SOUND := preload("res://assets/sounds/bell_toll.wav")

enum State { EXPLORE, HOLD, CLIMB, DONE }

@export var hold_time := 60.0
@export var hold_radius := 24.0
@export var hold_boost := 2.2

var stage: Node3D
var state := State.EXPLORE
var hold_left := 0.0
var items: Array[Dictionary] = []
var _bell_center := Vector3.ZERO
var _zone: MeshInstance3D
var _swing := 0.0
var _toll_timer := 0.0
var _exit_area: Area3D

@onready var player: CharacterBody3D = $Player
@onready var gauntlet: Node = $Player/Gauntlet
@onready var director: Node = $Director
@onready var hud: Control = $RunHUD/Root


func _ready() -> void:
	stage = Stage.new()
	stage.name = "Lowlands"
	add_child(stage)
	var start := Transform3D(Basis.IDENTITY, stage.spawn_point)   # facing north, at the bell and the tower
	player.global_transform = start
	player.set("spawn_transform", start)
	player.died.connect(_on_player_died)
	for chest in get_tree().get_nodes_in_group("chests"):
		chest.opened.connect(_on_chest_opened)
	var d = stage.get("dressing")
	_bell_center = Vector3(Layout.BELL.x, stage.ground(Layout.BELL.x, Layout.BELL.z), Layout.BELL.z)
	var pull := BellPull.new()
	pull.position = d.bell_point if d else _bell_center + Vector3(0, 0, 6)
	stage.add_child(pull)
	pull.rung.connect(_on_bell_rung)
	director.call("start_floor", stage, 1)
	_place_relic_sites()
	director.set("enabled", true)
	hud.call("set_items", items)
	hud.call("banner", "THE LOWLANDS - DAWN", "Ring the bell on the outcrop before dusk, or it rings itself")
	var day: Node = stage.get("day")
	if day:
		day.connect("dusk", _on_dusk)
	_update_explore_status()


func _process(delta: float) -> void:
	# Fell off the world: back to the start (no damage - the edges are hills anyway).
	if player.global_position.y < -30.0:
		player.global_transform = player.get("spawn_transform")
		player.velocity = Vector3.ZERO
	_animate_bell(delta)
	match state:
		State.EXPLORE:
			_update_explore_status()
		State.HOLD:
			var flat := Vector2(player.global_position.x - _bell_center.x, player.global_position.z - _bell_center.z)
			var inside := flat.length() <= hold_radius
			if inside:
				hold_left -= delta
			var secs := int(ceil(maxf(hold_left, 0.0)))
			hud.call("set_status", "HOLD THE BELL  %d:%02d" % [secs / 60, secs % 60],
				"" if inside else "Get back to the bell!")
			if _zone:
				var m := _zone.material_override as StandardMaterial3D
				m.emission_energy_multiplier = 1.5 + 1.0 * sin(Time.get_ticks_msec() * 0.006) if inside else 4.0
			if hold_left <= 0.0:
				_on_hold_done()


func _animate_bell(delta: float) -> void:
	var d = stage.get("dressing")
	if d == null or d.bell_node == null:
		return
	var bell := d.bell_node.get_node_or_null("Bell") as Node3D
	if bell == null:
		return
	if state == State.HOLD:
		_toll_timer -= delta
		if _toll_timer <= 0.0:
			_toll_timer = 6.0
			_swing = 0.45
			Sfx.play_3d(stage, BELL_SOUND, bell.global_position, 6.0, 0.0)
	_swing = move_toward(_swing, 0.0, delta * 0.05)
	bell.rotation.x = sin(Time.get_ticks_msec() * 0.0025) * _swing


func _update_explore_status() -> void:
	var day: Node = stage.get("day")
	if day == null:
		hud.call("set_status", "THE LOWLANDS", "Ring the bell on the outcrop")
		return
	var s := int(ceil(float(day.call("seconds_to_dusk"))))
	hud.call("set_status", "THE LOWLANDS - %s" % String(day.call("phase_name")).to_upper(),
		"Dusk in %d:%02d - ring the bell" % [s / 60, s % 60])


## Dusk: the bell tolls on its own - the hold starts wherever you are.
func _on_dusk() -> void:
	if state != State.EXPLORE:
		return
	for n in stage.get_children():
		if n.has_signal("rung") and not n.get("used"):
			n.set("used", true)
	_on_bell_rung()
	hud.call("banner", "DUSK - THE BELL TOLLS", "Get to the bell and hold the ground", 4.0)


func _on_bell_rung() -> void:
	var day: Node = stage.get("day")
	if day and float(day.get("progress")) < 1.0:
		var bag := player.get_node_or_null("Relics")
		if bag:
			bag.call("on_bell_rung_early", float(day.call("seconds_to_dusk")))
		day.call("rush_to_dusk", 5.0)  # ringing early: the sun races across the sky
	state = State.HOLD
	hold_left = hold_time
	_toll_timer = 0.0
	director.set("boost", hold_boost)
	director.set("credits", director.get("credits") + 40.0)
	hud.call("banner", "THE KEEPER HEARS", "Hold the ground round the bell", 4.0)
	# The hold zone: a ring of light on the ground.
	_zone = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = hold_radius - 0.25
	tm.outer_radius = hold_radius + 0.25
	tm.rings = 96
	_zone.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.78, 0.45)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.72, 0.35)
	m.emission_energy_multiplier = 2.0
	_zone.material_override = m
	_zone.position = _bell_center + Vector3(0, 0.35, 0)
	_zone.scale = Vector3(1, 0.3, 1)
	stage.add_child(_zone)


func _on_hold_done() -> void:
	state = State.CLIMB
	director.set("enabled", false)
	director.set("boost", 1.0)
	# Time stops round you: every enemy freezes, then shatters.
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.has_method("take_damage"):
			Hit.deal(e, 99999.0, e.global_position, 0.0, Hit.STATUS)  # no relic procs
		else:
			e.queue_free()
	if _zone:
		_zone.queue_free()
	Fx.burst(stage, _bell_center + Vector3(0, 3, 0), Color(1.0, 0.8, 0.5), 80, 14.0, 0.15, 1.2)
	hud.call("set_status", "THE WAY UP", "Climb the frozen debris")
	hud.call("banner", "TIME STOPS", "The way up hangs in the air - climb it", 4.0)
	_build_exit_stair()
	# The Keeper's price: a Cursed relic (big power, a real cost) - the guardian's reward
	# once the guardian exists.
	get_tree().create_timer(2.0).timeout.connect(func():
		var bag := player.get_node_or_null("Relics")
		if bag:
			bag.call("offer", bag.call("roll", [RelicDB.CURSED], 3), "THE KEEPER'S PRICE  -  CHOOSE A CURSED RELIC"))


## A stair of stone slabs frozen in mid-air, rising north from the outcrop to a gate of
## light. Each step is an easy jump; the gate ends the stage.
func _build_exit_stair() -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.5, 0.47, 0.42)
	stone.roughness = 0.9
	stone.emission_enabled = true
	stone.emission = Color(1.0, 0.75, 0.4)
	stone.emission_energy_multiplier = 0.15
	var start := _bell_center + Vector3(0, 0, -12)
	var p := start
	var dir := Vector3(0, 0, -1)
	for i in 16:
		p += dir.rotated(Vector3.UP, sin(i * 0.7) * 0.5) * 3.4 + Vector3(0, 1.05, 0)
		var body := StaticBody3D.new()
		body.position = p
		body.rotation = Vector3(randf_range(-0.06, 0.06), randf() * TAU, randf_range(-0.06, 0.06))
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(randf_range(2.4, 3.4), 0.6, randf_range(2.2, 3.0))
		mi.mesh = bm
		mi.material_override = stone
		body.add_child(mi)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = bm.size
		cs.shape = sh
		body.add_child(cs)
		stage.add_child(body)
		Fx.burst(stage, p, Color(1.0, 0.8, 0.5), 10, 3.0, 0.08, 0.6)
	# The gate at the top.
	var gate := p + dir * 4.0 + Vector3(0, 0.6, 0)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.6
	tm.outer_radius = 3.1
	ring.mesh = tm
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = Color(1.0, 0.85, 0.55)
	gm.emission_enabled = true
	gm.emission = Color(1.0, 0.78, 0.45)
	gm.emission_energy_multiplier = 4.0
	ring.material_override = gm
	ring.position = gate + Vector3(0, 3.0, 0)
	ring.rotation.x = PI * 0.5
	stage.add_child(ring)
	var light := OmniLight3D.new()
	light.position = gate + Vector3(0, 3.0, 0)
	light.light_color = Color(1.0, 0.78, 0.45)
	light.light_energy = 4.0
	light.omni_range = 14.0
	stage.add_child(light)
	var landing := StaticBody3D.new()
	landing.position = gate - Vector3(0, 0.3, 0)
	var lcs := CollisionShape3D.new()
	var lsh := BoxShape3D.new()
	lsh.size = Vector3(6, 0.6, 6)
	lcs.shape = lsh
	landing.add_child(lcs)
	var lmi := MeshInstance3D.new()
	var lbm := BoxMesh.new()
	lbm.size = lsh.size
	lmi.mesh = lbm
	lmi.material_override = stone
	landing.add_child(lmi)
	stage.add_child(landing)
	_exit_area = Area3D.new()
	_exit_area.collision_mask = preload("res://scripts/core/layers.gd").PHYS_PLAYER
	var acs := CollisionShape3D.new()
	var ash := CylinderShape3D.new()
	ash.radius = 2.6
	ash.height = 5.0
	acs.shape = ash
	_exit_area.add_child(acs)
	_exit_area.position = gate + Vector3(0, 2.8, 0)
	stage.add_child(_exit_area)
	_exit_area.body_entered.connect(_on_exit)


func _on_exit(body: Node) -> void:
	if state != State.CLIMB or body != player:
		return
	state = State.DONE
	var t: float = director.get("run_time")
	hud.call("set_status", "LOWLANDS CLEARED", "%d:%02d" % [int(t) / 60, int(t) % 60])
	hud.call("banner", "THE LOWLANDS ARE BEHIND YOU", "Cleared in %d:%02d   -   Buttress Town is next (press F to run it again)" % [int(t) / 60, int(t) % 60], 9999.0)


func _unhandled_input(event: InputEvent) -> void:
	if state == State.DONE and event.is_action_pressed("interact"):
		get_tree().reload_current_scene()


## Chests (until they're replaced by relic sites) give a Worn relic.
func _on_chest_opened(_chest: Node3D) -> void:
	var bag := player.get_node_or_null("Relics")
	if bag == null:
		return
	var got: Array = bag.call("roll", [RelicDB.WORN], 1)
	if not got.is_empty():
		bag.call("add", got[0])


func _place_relic_sites() -> void:
	for site in RELIC_SITES:
		var shrine := Shrine.new()
		shrine.kind = site[0]
		shrine.director = director
		var d = stage.get("dressing")
		if d:
			shrine.stone = d.stone
			shrine.rock = d.rock
		var y: float = stage.call("ground", site[1], site[2])
		if site[0] == "sword":
			y = maxf(y, Layout.WATER + 0.1)
		shrine.position = Vector3(site[1], y, site[2])
		shrine.rotation.y = site[3]
		stage.add_child(shrine)


func _on_player_died() -> void:
	hud.call("banner", "THE LOWLANDS TAKE YOU", "Starting again", 3.0)
	get_tree().create_timer(2.5).timeout.connect(func(): get_tree().reload_current_scene())
