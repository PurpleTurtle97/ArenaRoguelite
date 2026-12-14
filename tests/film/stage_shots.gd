extends SceneTree
## Still shots of a stage from set cameras (no player): env OUT, STAGE (script path).
var out := OS.get_environment("OUT")
func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()
func shot(cam: Camera3D, name: String, pos: Vector3, look: Vector3, fov := 70.0, ortho := 0.0) -> void:
	cam.position = pos
	cam.look_at(look, Vector3.UP if absf((look - pos).normalized().y) < 0.99 else Vector3.FORWARD)
	cam.fov = fov
	if ortho > 0.0:
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = ortho
	else:
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	for i in 8:
		await process_frame
	root.get_viewport().get_texture().get_image().save_jpg(out + "/" + name + ".jpg", 0.9)
func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var stage: Node3D = load(OS.get_environment("STAGE")).new()
	root.add_child(stage)
	print("build ms ", Time.get_ticks_msec() - t0)
	var cam := Camera3D.new()
	cam.far = 6000.0
	root.add_child(cam)
	cam.current = true
	for i in 4:
		await process_frame
	var g = func(x, z, up): return Vector3(x, stage.ground(x, z) + up, z)
	var shots := OS.get_environment("SHOTS").split(",") if OS.get_environment("SHOTS") != "" else PackedStringArray(["top", "spawn", "marsh", "ridge", "village", "bell"])
	# TOD=0,0.5,1 : take every shot at each time of day (0 dawn .. 1 dusk); names get _t<n>.
	var tods := OS.get_environment("TOD").split(",") if OS.get_environment("TOD") != "" else PackedStringArray([""])
	for tod in tods:
		if tod != "" and stage.get("day"):
			stage.day.running = false
			stage.day.progress = float(tod)
			stage.day.apply(float(tod))
		for s in shots:
			await _one(cam, stage, g, s, "" if tod == "" else "_t" + tod)
	quit()
func _one(cam: Camera3D, stage: Node3D, g: Callable, s: String, sfx: String) -> void:
		match s:
			"top": await shot(cam, "top" + sfx, Vector3(0, 900, 0.01), Vector3.ZERO, 70.0, 430.0)
			"spawn": await shot(cam, "spawn" + sfx, g.call(0, 122, 1.7), g.call(0, -200, 40.0))
			"marsh": await shot(cam, "marsh" + sfx, g.call(-12, 40, 1.7), g.call(-6, -60, 6.0))
			"ridge": await shot(cam, "ridge" + sfx, g.call(-110, 60, 1.7), g.call(-90, -80, 8.0))
			"village": await shot(cam, "village" + sfx, g.call(70, 50, 1.7), g.call(100, 0, 3.0))
			"bell": await shot(cam, "bell" + sfx, g.call(30, -70, 1.7), g.call(-8, -118, 10.0))
			"aerial": await shot(cam, "aerial" + sfx, Vector3(140, 90, 190), Vector3(0, 0, -40), 60.0)
			"tower": await shot(cam, "tower" + sfx, g.call(0, 122, 1.7), Vector3(0, 900, -1500), 28.0)
			"aqueduct": await shot(cam, "aqueduct" + sfx, g.call(-70, -70, 1.7), g.call(-96, -96, 14.0), 75.0)
			"cliff": await shot(cam, "cliff" + sfx, g.call(-62, -30, 1.7), g.call(-86, -60, 6.0), 75.0)
			"lane": await shot(cam, "lane" + sfx, g.call(96, 40, 1.7), g.call(92, 0, 2.0), 75.0)
			"gate": await shot(cam, "gate" + sfx, g.call(4, 150, 2.0), g.call(0, 118, 5.0), 70.0)
