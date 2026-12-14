extends Node
## The Curator (spawn director). Earns spawn credits over time and spends them on
## exhibits that wake up in rooms near the player. It earns faster the longer the run
## goes and on every new floor, and enemies get tougher (level) too - so runs get busier
## and busier. Nothing about it is shown on screen.

const Statue = preload("res://scripts/enemies/statue.gd")
const Bust = preload("res://scripts/enemies/bust.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Style = preload("res://scripts/dungeon/gallery_style.gd")

## What the director can buy: cost in credits, and the lowest difficulty it appears at.
const CARDS := [
	{"kind": "bust", "cost": 10.0, "min_coeff": 1.0},
	{"kind": "statue", "cost": 16.0, "min_coeff": 1.0},
]

@export var enabled := true
## Credits earned per second at the start of a run.
@export var base_credit_rate := 0.9
## How much the difficulty rises per minute (0.3 = +30% per minute).
@export var per_minute := 0.3
## Multiplier per floor cleared.
@export var per_floor := 1.3
@export var first_wave_delay := 4.0
@export var starting_credits := 18.0

var level: Node  # the floor's generator
var floor_number := 1
var run_time := 0.0
var credits := 0.0
var _wave_timer := 0.0


func start_floor(generator: Node, number: int) -> void:
	level = generator
	floor_number = number
	credits = starting_credits
	_wave_timer = first_wave_delay


func difficulty() -> float:
	return (1.0 + run_time / 60.0 * per_minute) * pow(per_floor, floor_number - 1)


func enemy_level() -> int:
	return 1 + int((difficulty() - 1.0) * 2.5)


func max_alive() -> int:
	return 8 + 3 * floor_number


func _physics_process(delta: float) -> void:
	if not enabled or level == null or not is_instance_valid(level):
		return
	run_time += delta
	credits += base_credit_rate * difficulty() * delta
	_wave_timer -= delta
	if _wave_timer <= 0.0:
		_wave_timer = randf_range(5.0, 9.0) / sqrt(difficulty())
		spawn_wave()


func spawn_wave() -> int:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return 0
	var cell: Vector2i = _pick_room(player.global_position)
	var spawned := 0
	var alive := get_tree().get_nodes_in_group("enemies").size()
	while spawned < 6 and alive + spawned < max_alive():
		var options := CARDS.filter(func(c): return c["cost"] <= credits and c["min_coeff"] <= difficulty())
		if options.is_empty():
			break
		var card: Dictionary = options[randi() % options.size()]
		credits -= card["cost"]
		var pos: Vector3 = level.call("random_point_in_room", cell, 3.0)
		if pos.distance_to(player.global_position) < 9.0:
			pos = level.call("random_point_in_room", cell, 3.0)
		spawn(card["kind"], pos)
		spawned += 1
	return spawned


func spawn(kind: String, pos: Vector3) -> Node3D:
	var enemy: Node3D = Statue.new() if kind == "statue" else Bust.new()
	enemy.set("level", enemy_level())
	enemy.set("nav", level)
	enemy.position = level.to_local(pos + Vector3(0, 0.1 if kind == "statue" else 2.5, 0))
	level.add_child(enemy)
	Fx.burst(level, enemy.global_position + Vector3(0, 1.0, 0), Style.GOLD, 24, 5.0, 0.1, 0.6)
	return enemy


## A room one or two rooms away from the player (or the player's own room if it's big
## and there's nowhere else).
func _pick_room(player_pos: Vector3) -> Vector2i:
	var here: Vector2i = level.call("cell_of", player_pos)
	var rooms: Dictionary = level.get("rooms")
	if not rooms.has(here):
		return rooms.keys()[randi() % rooms.size()]
	var dist: Dictionary = level.call("graph_distances", here)
	var near: Array = dist.keys().filter(func(c): return dist[c] >= 1 and dist[c] <= 2)
	if near.is_empty():
		return here
	return near[randi() % near.size()]
