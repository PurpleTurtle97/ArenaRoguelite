extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var stage: Node3D = load("res://scripts/stages/lowlands/lowlands.gd").new()
	root.add_child(stage)
	var cam := Camera3D.new(); cam.far = 6000.0; root.add_child(cam); cam.current = true
	cam.position = Vector3(140, 90, 190); cam.look_at(Vector3(0, 0, -40)); cam.fov = 60
	var mat: ShaderMaterial = stage.get_node("Terrain").get_child(0).material_override
	for mode in [1, 2, 3]:
		mat.set_shader_parameter("debug_mode", mode)
		for i in 6: await process_frame
		root.get_viewport().get_texture().get_image().save_jpg("/home/claude/st1/dbg%d.jpg" % mode, 0.9)
	quit()
