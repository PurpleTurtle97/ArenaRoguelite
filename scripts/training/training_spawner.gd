extends Node3D
const L = preload("res://scripts/core/layers.gd")
## Training Ground enemies: keeps a crowd of statues and busts around you. The crowd
## grows over time and enemies level up, so it gets hectic - good for testing builds.
## Keys: K spawn a big wave now, P pause/resume spawning, J clear all enemies,
## L free level-up, Tab show your build.

const Statue = preload("res://scripts/enemies/statue.gd")
const Bust = preload("res://scripts/enemies/bust.gd")
const Fx = preload("res://scripts/fx/fx.gd")

@export var enabled := true
@export var start_alive := 10
## One more enemy kept alive every this many seconds...
@export var grow_every := 20.0
## ...up to this many.
@export var max_alive := 30
## Enemy level goes up by 1 every this many seconds.
@export var level_every := 45.0
@export var bust_chance := 0.45
@export var min_distance := 18.0
@export var max_distance := 40.0

var time := 0.0
var _timer := 2.0
var _label: Label


func _ready() -> void:
	# Free level-ups with L in the training ground.
	var progression := get_tree().get_first_node_in_group("player_progression")
	if progression:
		progression.set("debug_levels", true)
	# No ability cooldowns in the training ground.
	var player := get_tree().get_first_node_in_group("player")
	if player:
		for ability in ["Magnetize", "Tether", "Kunai"]:
			var node := player.get_node_or_null(ability)
			if node:
				node.set("cooldown", 0.0)
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(16, 44)
	_label.add_theme_font_size_override("font_size", 15)
	_label.add_theme_color_override("font_color", Color(1.0, 0.75, 0.45))
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 4)
	layer.add_child(_label)


func target_alive() -> int:
	return mini(start_alive + int(time / grow_every), max_alive)


var _relics_ready := false


func enemy_level() -> int:
	return 1 + int(time / level_every)


func alive() -> int:
	return get_tree().get_nodes_in_group("enemies").size()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("spawn_wave"):
		spawn_wave(10)
	elif event.is_action_pressed("toggle_spawning"):
		enabled = not enabled
	elif event.is_action_pressed("clear_enemies"):
		for e in get_tree().get_nodes_in_group("enemies"):
			e.queue_free()


func _ready_relics() -> void:
	var bag := get_tree().get_first_node_in_group("relic_bag")
	if bag:
		bag.set("debug", true)


func _physics_process(delta: float) -> void:
	if not _relics_ready:
		_relics_ready = true
		_ready_relics()
	if enabled:
		time += delta
		_timer -= delta
		if _timer <= 0.0:
			_timer = 0.6
			var missing := target_alive() - alive()
			if missing > 0:
				spawn_wave(mini(missing, 4))
	_label.text = "TRAINING GROUND (no cooldowns)   enemies %d / %d   enemy level %d   %s\nK spawn wave   P %s spawning   J clear enemies   L choose a relic (hold Tab: your relics)" % [
		alive(), target_alive(), enemy_level(), "" if enabled else "(spawning paused)", "resume" if not enabled else "pause"]


func spawn_wave(count: int) -> int:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return 0
	var made := 0
	for i in count:
		var pos := _find_spot(player.global_position)
		if pos == Vector3.INF:
			continue
		spawn("bust" if randf() < bust_chance else "statue", pos)
		made += 1
	return made


func spawn(kind: String, pos: Vector3) -> Node3D:
	var enemy: Node3D = Bust.new() if kind == "bust" else Statue.new()
	enemy.set("level", enemy_level())
	# Position before adding: a physics body added at the origin and moved afterwards
	# can briefly overlap others there.
	enemy.position = to_local(pos + Vector3(0, 2.5 if kind == "bust" else 0.1, 0))
	add_child(enemy)
	Fx.burst(self, enemy.global_position + Vector3(0, 1.0, 0), Color(1.0, 0.72, 0.3), 20, 5.0, 0.1, 0.5)
	return enemy


## A clear spot on the floor at a good distance from the player.
func _find_spot(around: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var probe := CapsuleShape3D.new()
	probe.radius = 0.8
	probe.height = 2.6
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = probe
	params.collision_mask = L.PHYS_WORLD | L.PHYS_ENEMY
	for attempt in 20:
		var a := randf() * TAU
		var r := randf_range(min_distance, max_distance)
		var p := around + Vector3(cos(a) * r, 0, sin(a) * r)
		p.y = 0.0
		if absf(p.x) > 76.0 or absf(p.z) > 76.0:
			continue
		params.transform = Transform3D(Basis(), p + Vector3(0, 1.45, 0))
		if space.intersect_shape(params, 1).is_empty():
			return p
	return Vector3.INF
