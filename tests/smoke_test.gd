## Smoke test: plays the game automatically and prints PASS/FAIL per check.
## Run: godot --headless --path . --script res://tests/smoke_test.gd
extends SceneTree

var main: Node
var player: CharacterBody3D
var results: Array[String] = []
var failures := 0


func check(name: String, ok: bool, detail := "") -> void:
	results.append(("PASS " if ok else "FAIL ") + name + ("  (" + detail + ")" if detail else ""))
	if not ok:
		failures += 1


func wait_physics(n: int) -> void:
	for i in n:
		await physics_frame


func _initialize() -> void:
	var juice_script = load("res://scripts/fx/juice.gd")
	juice_script.hitstop_enabled = false  # no slow-motion in tests
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	main.get_node("Spawner").enabled = false  # tests spawn their own enemies
	await wait_physics(90)

	# 1. Spawn / floor
	check("player lands on floor", player.is_on_floor() and absf(player.global_position.y) < 0.1,
		"pos=%s" % player.global_position)
	# Every skinned character mesh must be linked to its skeleton, or it silently
	# doesn't draw (Godot 4.8's importer leaves the link empty).
	var unlinked := []
	var skinned := 0
	for mi in player.find_children("*", "MeshInstance3D", true, false):
		if mi.skin != null:
			skinned += 1
			if not (mi.get_node_or_null(mi.skeleton) is Skeleton3D):
				unlinked.append(mi.name)
	check("skinned character meshes linked to a skeleton", skinned > 0 and unlinked.is_empty(),
		"skinned=%d unlinked=%s" % [skinned, unlinked])
	# Shared clip library (tools/bake_ual.gd) is on the model and drives its clips.
	var lib: AnimationLibrary = load("res://assets/animations/ual_sentinel.res")
	check("clip library has the clips the game uses", lib != null and lib.has_animation("Sprint")
		and lib.has_animation("Slide") and lib.has_animation("Jog_Fwd") and lib.has_animation("NinjaJump_Idle"),
		"lib=%s" % lib)
	var body_anim: AnimationPlayer = player.find_child("Body", true, false).find_child("AnimationPlayer", true, false) if player.find_child("Body", true, false) else null
	check("third-person body has the clip library", body_anim != null and body_anim.has_animation("ual/Sprint"),
		"anim=%s" % body_anim)

	# 2. Arena generation
	var gen := main.get_node("Arena/Generated")
	var sides_ok := gen.has_node("North") and gen.has_node("East") and gen.has_node("South") and gen.has_node("West")
	check("4 sides generated", sides_ok, "children=%d" % gen.get_child_count())
	var expected := {"North": Vector3(0, 0, -40.5), "East": Vector3(40.5, 0, 0),
		"South": Vector3(0, 0, 40.5), "West": Vector3(-40.5, 0, 0)}
	for side in expected:
		var door: Node3D = gen.get_node(side + "/Door")
		check("door %s position" % side, door.global_position.distance_to(expected[side]) < 0.01,
			"%s name=%s" % [door.global_position, door.get("door_name")])

	# 3. Walking north
	var z0 := player.global_position.z
	Input.action_press("move_forward")
	await wait_physics(120)
	Input.action_release("move_forward")
	var walked := z0 - player.global_position.z
	check("walk forward ~5.8 m/s for 2 s", walked > 9.8 and walked < 12.2, "moved %.2f m" % walked)

	# 4. Sprint
	await wait_physics(30)
	z0 = player.global_position.z
	Input.action_press("move_forward")
	Input.action_press("sprint")
	await wait_physics(60)
	Input.action_release("move_forward")
	Input.action_release("sprint")
	walked = z0 - player.global_position.z
	check("sprint ~9 m/s for 1 s", walked > 7.6 and walked < 9.6, "moved %.2f m" % walked)

	# 4b. Mouse side buttons, crouch and slide
	var sprint_btn := false
	for e in InputMap.action_get_events("sprint"):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_XBUTTON2:
			sprint_btn = true
	var crouch_btn := false
	for e in InputMap.action_get_events("crouch"):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_XBUTTON1:
			crouch_btn = true
	check("sprint on front mouse side button", sprint_btn)
	check("crouch on back mouse side button", crouch_btn)

	await wait_physics(30)
	var head: Node3D = player.get_node("Head")
	Input.action_press("crouch")
	await wait_physics(40)
	var crouch_v := Vector2(player.velocity.x, player.velocity.z).length()
	check("crouching lowers the view", head.position.y < 1.1 and player.crouching, "head y=%.2f" % head.position.y)
	Input.action_press("move_forward")
	await wait_physics(40)
	crouch_v = Vector2(player.velocity.x, player.velocity.z).length()
	check("crouch-walk is slow", crouch_v > 3.0 and crouch_v < 4.0, "%.1f m/s" % crouch_v)
	Input.action_release("move_forward")
	Input.action_release("crouch")
	await wait_physics(40)
	check("stands back up", not player.crouching and head.position.y > 1.6, "head y=%.2f" % head.position.y)

	Input.action_press("move_forward")
	Input.action_press("sprint")
	await wait_physics(30)
	Input.action_press("crouch")
	await wait_physics(3)
	var slide_v := Vector2(player.velocity.x, player.velocity.z).length()
	check("sprint + crouch starts a fast slide", player.sliding and slide_v > 11.5, "%.1f m/s" % slide_v)
	await wait_physics(12)
	var slide_fx = player.get_node("SlideLegs")
	check("slide shows the first-person legs", slide_fx._w > 0.5 and slide_fx._meshes.size() > 0 and slide_fx._meshes[0].visible, "w=%.2f" % slide_fx._w)
	check("slide plays the friction loop", slide_fx._loop.playing and slide_fx._loop.volume_db > -30.0, "%.1f dB" % slide_fx._loop.volume_db)
	await wait_physics(78)
	check("slide slows down and ends", not player.sliding and player.crouching, "sliding=%s" % player.sliding)
	await wait_physics(30)
	check("legs tuck away after the slide", not slide_fx._meshes[0].visible, "w=%.2f" % slide_fx._w)
	Input.action_release("crouch")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await wait_physics(40)

	# 4b2. Momentum: going fast without sprint (e.g. off a grapple) keeps speed and can slide
	player.global_transform = player.spawn_transform
	player.velocity = Vector3.ZERO
	await wait_physics(10)
	var fwd := -player.global_transform.basis.z
	print("momentum test from ", player.global_position, " on floor ", player.is_on_floor())
	Input.action_press("move_forward")
	player.velocity = fwd * 20.0
	await wait_physics(30)  # half a second on the ground, no sprint
	var kept := Vector2(player.velocity.x, player.velocity.z).length()
	check("speed above sprint carries on (bleeds off slowly)", kept > 14.0 and kept < 20.0, "%.1f m/s after 0.5 s" % kept)
	player.velocity = fwd * 16.0
	Input.action_press("crouch")
	await wait_physics(3)
	check("slide from momentum without sprinting", player.sliding, "sliding=%s" % player.sliding)
	Input.action_release("crouch")
	await wait_physics(20)
	player.global_position += Vector3.UP * 1.5
	player.velocity = fwd * 15.0
	Input.action_press("crouch")
	await wait_physics(45)
	check("landing fast with crouch held drops into a slide", player.sliding, "sliding=%s" % player.sliding)
	Input.action_release("crouch")
	Input.action_release("move_forward")
	await wait_physics(40)

	# 4c. Bindings: Kunai on right click, Magnetize (ultimate) on R
	var rmb_ability := false
	for e in InputMap.action_get_events("ability"):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT:
			rmb_ability = true
	var r_rail := false
	for e in InputMap.action_get_events("ultimate"):
		if e is InputEventKey and e.physical_keycode == KEY_R:
			r_rail = true
	check("right click is the secondary, R is the ultimate", rmb_ability and r_rail and not InputMap.has_action("recall")
		and player.get_node("Kunai").key_label == "RMB" and player.get_node("Magnetize").key_label == "R")

	# 4d. Wall run and wall jump (against the arena's east wall)
	var saved_pos := player.global_position
	var space := player.get_world_3d().direct_space_state
	var wq := PhysicsRayQueryParameters3D.create(Vector3(0, 3, 0), Vector3(60, 3, 0), 1)
	var whit := space.intersect_ray(wq)
	var wall_x: float = whit.position.x if not whit.is_empty() else 40.0
	player.rotation.y = 0.0  # facing -Z, wall on the right
	player.global_position = Vector3(wall_x - 0.5, 3.0, 10.0)
	player.velocity = Vector3(0, 1.0, -10.0)
	Input.action_press("move_forward")
	await wait_physics(30)
	var y_half := player.global_position.y
	check("touching a wall in the air sticks to it", player.on_wall, "on_wall=%s" % player.on_wall)
	check("wall-running barely falls", y_half > 2.0, "y=%.2f after 0.5 s (free fall would be ~0.5)" % y_half)
	check("wall-running keeps your speed", absf(player.velocity.z) > 8.0, "%.1f m/s" % absf(player.velocity.z))
	Input.action_press("jump")
	await wait_physics(2)
	Input.action_release("jump")
	check("wall jump kicks up and away", player.velocity.y > 6.0 and player.velocity.x < -5.0,
		"v=%s" % player.velocity)
	check("wall jump uses one of the jumps", player._wall_jumps_left == player.wall_jumps_max - 1)
	Input.action_release("move_forward")
	await wait_physics(80)
	check("landing restores wall jumps", player.is_on_floor() and player._wall_jumps_left == player.wall_jumps_max)
	player.global_position = saved_pos
	player.velocity = Vector3.ZERO
	await wait_physics(20)

	# 5. Jump
	await wait_physics(30)
	Input.action_press("jump")
	await wait_physics(2)
	Input.action_release("jump")
	var peak := 0.0
	for i in 60:
		await physics_frame
		peak = maxf(peak, player.global_position.y)
	check("jump height ~1.8 m", peak > 1.5 and peak < 2.1, "peak %.2f m" % peak)
	check("lands again", player.is_on_floor())

	# 6. Closed north door blocks
	player.global_position = Vector3(0, 0.05, -34)
	player.velocity = Vector3.ZERO
	await wait_physics(10)
	Input.action_press("move_forward")
	await wait_physics(90)
	Input.action_release("move_forward")
	check("closed door blocks", player.global_position.z > -40.0, "z=%.2f" % player.global_position.z)

	# 7. Prompt + open door
	await wait_physics(5)
	var prompt: Label = player.get_node("HUD/Root/Prompt")
	check("door prompt shows", prompt.text.contains("Open North door"), "text='%s'" % prompt.text)
	var ev := InputEventAction.new()
	ev.action = "interact"
	ev.pressed = true
	root.push_input(ev)
	await wait_physics(60)
	var panel: Node3D = gen.get_node("North/Door/Panel")
	check("door slid open", absf(panel.position.x - 4.2) < 0.01, "panel x=%.2f" % panel.position.x)
	check("prompt says Close", prompt.text.contains("Close"), "text='%s'" % prompt.text)

	# 8. Walk through into corridor and hit the end wall
	Input.action_press("move_forward")
	await wait_physics(180)
	Input.action_release("move_forward")
	var z := player.global_position.z
	check("walked into corridor, stopped at end wall", z < -50.0 and z > -55.5, "z=%.2f" % z)

	# 9. Camera toggle
	var toggle := InputEventAction.new()
	toggle.action = "toggle_camera"
	toggle.pressed = true
	root.push_input(toggle)
	await wait_physics(2)
	var arm: SpringArm3D = player.get_node("Head/CameraArm")
	var cam: Camera3D = player.get_node("Head/CameraArm/Camera3D")
	check("third person on", arm.spring_length > 3.0 and cam.get_cull_mask_value(2) and not cam.get_cull_mask_value(3))

	# 10. Fall respawn
	player.global_position = Vector3(0, -40, 0)
	await wait_physics(3)
	check("respawn after falling", player.global_position.z > 14.0, "pos=%s" % player.global_position)

	# 11. Combat: magnet balls vs a drone (first person)
	player.global_position = Vector3(0, 0.05, 15)
	player.rotation = Vector3.ZERO
	player.get_node("Head").rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	root.push_input(toggle)  # back to first person
	await wait_physics(10)
	check("first person again", not player.third_person and cam.get_cull_mask_value(3))
	var gauntlet: Node = player.get_node("Gauntlet")
	var spawner: Node = main.get_node("Spawner")
	var drone := _spawn_test_drone(spawner, Vector3(0, 1.0, 4))
	await wait_physics(5)
	check("3 balls loaded", gauntlet.loaded_count() == 3)
	gauntlet.fire()
	check("firing uses a ball", gauntlet.loaded_count() == 2)
	await wait_physics(15)
	check("ball hits drone", drone.health < drone.max_health, "drone hp=%.0f" % drone.health)
	await wait_physics(60)
	check("ball returns to its slot", gauntlet.loaded_count() == 3, "loaded=%d" % gauntlet.loaded_count())

	for i in 4:
		gauntlet.fire()
		await wait_physics(3)
	check("all 3 balls out", gauntlet.loaded_count() == 0)
	check("can't fire with no balls", gauntlet.fire() == false)
	await wait_physics(20)
	check("drone destroyed", not is_instance_valid(drone) and get_nodes_in_group("enemies").is_empty())
	await wait_physics(90)
	check("all balls back", gauntlet.loaded_count() == 3, "loaded=%d" % gauntlet.loaded_count())

	# 13. Third person: balls fire from the arm gauntlet and still hit
	root.push_input(toggle)
	await wait_physics(5)
	# The 3rd-person camera sits over the right shoulder, so put the drone on the crosshair line.
	var drone2 := _spawn_test_drone(spawner, Vector3(0.7, 1.2, 4))
	player.get_node("Body").aim_pulse()  # arm comes up as when shooting
	await wait_physics(12)
	var from_arm: Vector3 = player.get_slot_position(0)
	var arm_local: Vector3 = player.to_local(from_arm)
	check("3rd-person slot is on the body's right arm", arm_local.x > 0.05 and arm_local.y > 0.7 and arm_local.y < 1.9, "local=%s" % arm_local)
	gauntlet.fire()
	await wait_physics(15)
	check("3rd-person ball hits drone", drone2.health < drone2.max_health, "hp=%.0f" % drone2.health)
	drone2.queue_free()
	root.push_input(toggle)
	await wait_physics(60)

	# 14. Enemy bolts hurt the player; health regenerates
	await wait_physics(130)  # let respawn invulnerability run out
	var hp_before: float = player.health
	var bolt = load("res://scripts/enemies/enemy_bolt.gd").new()
	main.add_child(bolt)
	bolt.global_position = player.global_position + Vector3(0, 1.2, -4)
	bolt.launch(Vector3(0, 0, 1), [])
	await wait_physics(30)
	check("enemy bolt damages player", player.health < hp_before, "%.0f -> %.0f" % [hp_before, player.health])
	var hp_hit: float = player.health
	await wait_physics(300)
	check("health regenerates", player.health > hp_hit, "%.1f -> %.1f" % [hp_hit, player.health])

	# 15. Drones close the distance and hover
	var drone3 := _spawn_test_drone(spawner, Vector3(0, 3, -25))
	drone3.move_speed = 6.0
	var d0 := Vector2(drone3.global_position.x - player.global_position.x, drone3.global_position.z - player.global_position.z).length()
	await wait_physics(150)
	var d1 := Vector2(drone3.global_position.x - player.global_position.x, drone3.global_position.z - player.global_position.z).length()
	check("drone approaches player", d1 < d0 - 5.0, "%.1f -> %.1f m" % [d0, d1])
	check("drone hovers", drone3.global_position.y > 1.5 and drone3.global_position.y < 4.5, "y=%.1f" % drone3.global_position.y)
	drone3.queue_free()

	# 16. Spawner keeps the arena populated
	spawner.enabled = true
	spawner.first_spawn_delay = 0.0
	spawner._timer = 0.0
	await wait_physics(30)
	check("spawner spawns drones", get_nodes_in_group("enemies").size() >= 1)

	for r in results:
		print(r)
	print("RESULT: %d failures out of %d checks" % [failures, results.size()])
	quit(failures)


func _spawn_test_drone(spawner: Node, pos: Vector3) -> Node3D:
	var d: Node3D = spawner.spawn_at(pos)
	d.can_shoot = false
	d.move_speed = 0.0
	d.hover_height = pos.y
	return d
