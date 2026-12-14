extends SceneTree
## The Lowlands in the real game loop: first-person stills along the route, then the
## third-person body close up (to judge the worn cloth), then sprint/slide in first person.
## env OUT. Run with --fixed-fps 60.
var out := OS.get_environment("OUT")
var player: CharacterBody3D
var stage: Node3D
func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	load("res://scripts/fx/juice.gd").hitstop_enabled = false
	_run.call_deferred()
func snap(name: String, settle := 6) -> void:
	for i in settle:
		await process_frame
	root.get_viewport().get_texture().get_image().save_jpg(out + "/" + name + ".jpg", 0.9)
func put(x: float, z: float, yaw_deg: float, pitch_deg := 0.0) -> void:
	player.global_position = Vector3(x, stage.call("ground", x, z) + 0.2, z)
	player.velocity = Vector3.ZERO
	player.rotation.y = deg_to_rad(yaw_deg)
	player.get_node("Head").rotation.x = deg_to_rad(pitch_deg)
func _run() -> void:
	var run = load("res://scenes/lowlands.tscn").instantiate()
	root.add_child(run)
	player = run.get_node("Player")
	stage = run.get("stage")
	run.get_node("Director").set("enabled", false)
	for i in 30: await process_frame
	await snap("fp_spawn", 30)
	put(-20, 56, 10.0); await snap("fp_boardwalk", 20)
	put(-96, 40, 0.0); player.global_position.y = 23.8; await snap("fp_aqueduct", 20)
	put(80, 30, 20.0); await snap("fp_village", 20)
	put(10, -100, 40.0, 8.0); await snap("fp_bell", 20)
	# Third person close: body in the grass by the gatehouse.
	put(2, 110, 180.0)
	player.set("third_person", true)
	player.get("camera_fx").call("apply_mode")
	await snap("tp_back", 30)
	player.rotation.y = deg_to_rad(0.0)
	await snap("tp_front", 20)
	Input.action_press("move_forward"); Input.action_press("sprint")
	await snap("tp_sprint", 40)
	Input.action_release("move_forward"); Input.action_release("sprint")
	player.set("third_person", false)
	player.get("camera_fx").call("apply_mode")
	put(0, 100, 0.0, -10.0)
	Input.action_press("move_forward"); Input.action_press("sprint")
	await snap("fp_sprint", 40)
	Input.action_press("crouch")
	await snap("fp_slide", 18)
	Input.action_release("crouch"); Input.action_release("move_forward"); Input.action_release("sprint")
	quit()
