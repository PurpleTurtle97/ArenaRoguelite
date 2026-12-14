extends "res://scripts/dungeon/director.gd"
## Director for open stages: instead of rooms, enemies wake up at points on the ground a
## fair way from the player (the level's random_point_near), in loose packs. `boost`
## multiplies spending (raised during the bell's hold).

@export var near := 20.0
@export var far := 45.0
var boost := 1.0


func _physics_process(delta: float) -> void:
	if not enabled or level == null or not is_instance_valid(level):
		return
	run_time += delta
	credits += base_credit_rate * difficulty() * boost * delta
	_wave_timer -= delta
	if _wave_timer <= 0.0:
		_wave_timer = randf_range(5.0, 9.0) / sqrt(difficulty() * boost)
		spawn_wave()


func max_alive() -> int:
	return int((10 + 3 * floor_number) * (1.4 if boost > 1.0 else 1.0))


func spawn_wave() -> int:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return 0
	var center: Vector3 = level.call("random_point_near", player.global_position, near, far)
	var spawned := 0
	var alive := get_tree().get_nodes_in_group("enemies").size()
	while spawned < 6 and alive + spawned < max_alive():
		var options := CARDS.filter(func(c): return c["cost"] <= credits and c["min_coeff"] <= difficulty())
		if options.is_empty():
			break
		var card: Dictionary = options[randi() % options.size()]
		credits -= card["cost"]
		var pos: Vector3 = level.call("random_point_near", center, 0.0, 6.0)
		spawn(card["kind"], pos)
		spawned += 1
	return spawned
