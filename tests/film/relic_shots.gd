## Stills of the relic sites in the Lowlands, the choice screen and the statuses.
## OUT=/dir xvfb-run godot --path . --resolution 960x540 --script res://tests/film/relic_shots.gd
extends SceneTree

const Status = preload("res://scripts/relics/status.gd")
var out := OS.get_environment("OUT")


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	_run.call_deferred()


func shot(name: String) -> void:
	await frames(3)
	root.get_viewport().get_texture().get_image().save_jpg(out + "/" + name + ".jpg", 0.9)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var run: Node3D = load("res://scenes/lowlands.tscn").instantiate()
	root.add_child(run)
	await frames(20)
	run.get_node("Director").set("enabled", false)
	var player: Node3D = run.get_node("Player")
	var cam := Camera3D.new()
	cam.fov = 70.0
	run.add_child(cam)
	cam.current = true
	var day = run.get("stage").get("day")
	day.running = false
	day.progress = 0.25
	day.apply(0.25)
	for s in get_nodes_in_group("relic_sites"):
		var p: Vector3 = s.global_position
		cam.global_position = p + Vector3(5.0, 2.6, 6.0)
		cam.look_at(p + Vector3(0, 1.2, 0))
		await frames(30)
		await shot("site_" + s.kind)
	# Statuses on three statues by the reliquary.
	var director: Node = run.get_node("Director")
	var rq: Node3D
	for s in get_nodes_in_group("relic_sites"):
		if s.kind == "reliquary":
			rq = s
	var base := rq.global_position + Vector3(0, 0, 8)
	var es := []
	for i in 3:
		var e: Node3D = director.call("spawn", "statue", base + Vector3(-3.5 + 3.5 * i, 0, 0))
		e.set("move_speed", 0.0)
		es.append(e)
	await frames(10)
	for e in es:
		e.max_health = 99999.0
		e.health = 99999.0
	Status.bleed(es[0], 6)
	Status.burn(es[1], 30.0)
	Status.daze(es[2], 30.0)
	player.global_position = base + Vector3(0, 0, 30)
	cam.global_position = base + Vector3(0, 2.5, 7.5)
	cam.look_at(base + Vector3(0, 1.3, 0))
	await frames(40)
	await shot("statuses")
	# The choice screen.
	var bag: Node = player.get_node("Relics")
	bag.call("add", "whetstone")
	bag.call("add", "falcon")
	bag.call("add", "candle")
	bag.call("add", "candle")
	bag.call("offer", ["censer", "crown", "candle"], "THE RELIQUARY  -  CHOOSE A RELIC")
	await frames(10)
	await shot("choice")
	quit()
