extends Node3D
## Keeps the arena busy: every few seconds spawns an enemy somewhere away from
## the player, up to a maximum alive at once. (The future "director" grows from this.)

const Fx = preload("res://scripts/fx/fx.gd")

@export var enabled := true
@export var enemy_scene: PackedScene = preload("res://scenes/enemies/drone.tscn")
@export var max_alive := 5
@export var spawn_interval := 3.5
@export var first_spawn_delay := 2.0
@export var arena_half_size := 32.0
@export var spawn_height := 3.0
@export var min_distance_from_player := 15.0

var _timer := 0.0


func _ready() -> void:
	_timer = first_spawn_delay


func _physics_process(delta: float) -> void:
	if not enabled:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = spawn_interval
	if get_tree().get_nodes_in_group("enemies").size() < max_alive:
		spawn_random()


func spawn_random() -> Node3D:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var pos := Vector3.ZERO
	for attempt in 12:
		pos = Vector3(randf_range(-arena_half_size, arena_half_size), spawn_height,
				randf_range(-arena_half_size, arena_half_size))
		if player == null or pos.distance_to(player.global_position) >= min_distance_from_player:
			break
	return spawn_at(pos)


func spawn_at(pos: Vector3) -> Node3D:
	var enemy := enemy_scene.instantiate() as Node3D
	get_parent().add_child(enemy)
	enemy.global_position = pos
	Fx.burst(self, pos + Vector3(0, 0.6, 0), Color(0.95, 0.25, 0.35), 20, 5.0, 0.1, 0.5)
	return enemy
