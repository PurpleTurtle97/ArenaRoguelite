extends SceneTree
## Film of the reworked kit in the training ground: the Magnetize blender (R) on a
## crowd, then Magnet Kunai (right click) thrown into two enemies and pulled together.
## Frames to $OUT/f_####.jpg at 30 fps. Run with --fixed-fps 30.
var out := OS.get_environment("OUT")
var player: CharacterBody3D
var spawner: Node
var n := 0

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	load("res://scripts/fx/juice.gd").hitstop_enabled = false
	_run.call_deferred()

func frames(k: int) -> void:
	for i in k:
		await process_frame
		root.get_viewport().get_texture().get_image().save_jpg("%s/f_%04d.jpg" % [out, n], 0.85)
		n += 1

func dummy(kind: String, pos: Vector3) -> Node3D:
	var e: Node3D = spawner.spawn(kind, pos)
	e.set("slam_damage", 0.0)
	e.set("fire_interval", 9999.0)
	e.set("move_speed", 1.5)
	e.max_health = 2000.0
	e.health = 2000.0
	return e

func aim_at(p: Vector3) -> void:
	var head: Node3D = player.get_node("Head")
	var d := p - head.global_position
	player.rotation.y = atan2(-d.x, -d.z)
	head.rotation.x = atan2(d.y, Vector2(d.x, d.z).length())

func _run() -> void:
	var main = load("res://scenes/training.tscn").instantiate()
	root.add_child(main)
	await process_frame
	player = get_first_node_in_group("player")
	spawner = main.get_node_or_null("TrainingSpawner")
	if spawner == null:
		for c in main.get_children():
			if c.has_method("spawn_wave"):
				spawner = c
	spawner.set("enabled", false)
	for e in get_nodes_in_group("enemies"):
		e.free()
	player.global_position = Vector3(0, 0.1, 12)
	await frames(5)
	# Blender
	for p in [Vector3(-2, 0.1, -1), Vector3(2, 0.1, -2), Vector3(0, 0.1, 1), Vector3(-3, 0.1, 2), Vector3(3, 0.1, 1)]:
		dummy("statue" if randf() < 0.5 else "bust", p)
	await frames(10)
	aim_at(Vector3(0, 1.0, 0))
	await frames(3)
	player.get_node("Magnetize").throw()
	await frames(30)
	var g = player.get_node("Gauntlet")
	for i in 3:
		g.call("fire")
		await frames(8)
	await frames(40)
	player.get_node("Magnetize").use()
	await frames(30)
	for e in get_nodes_in_group("enemies"):
		e.free()
	# Kunai
	var a := dummy("statue", Vector3(-6, 0.1, -3))
	var b := dummy("statue", Vector3(6, 0.1, -3))
	await frames(10)
	var ku = player.get_node("Kunai")
	aim_at(a.global_position + Vector3(0, 1.2, 0))
	await frames(4)
	ku.use()
	await frames(10)
	aim_at(b.global_position + Vector3(0, 1.2, 0))
	await frames(4)
	ku.use()
	await frames(10)
	aim_at(Vector3(0, 0, -6))
	await frames(4)
	ku.use()
	await frames(20)
	aim_at(Vector3(0, 1.0, -4))
	ku.use()
	await frames(45)
	quit()
