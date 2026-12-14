## Gallery test: plays the Collector's Labyrinth automatically (generation, keys, vault,
## chests, enemies, director, floors, win and death) and prints PASS/FAIL per check.
## Run: godot --headless --path . --script res://tests/gallery_test.gd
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
	main = load("res://scenes/gallery.tscn").instantiate()
	main.run_seed = 4242
	root.add_child(main)
	player = main.player
	main.director.enabled = false  # tests spawn their own enemies
	player.get_node("Progression").auto_offer = false  # no level-up card screens mid-test
	await wait_physics(30)
	var lvl: Node = main.level

	# 1. Generation
	var rooms: Dictionary = lvl.rooms
	check("floor 1 has 10 rooms", rooms.size() == 10, "%d" % rooms.size())
	var reach: Dictionary = lvl.graph_distances(lvl.start_cell)
	check("every room reachable from the start", reach.size() == rooms.size())
	check("exit is not the start", lvl.exit_cell != lvl.start_cell)
	check("2 keys in different rooms", lvl.keys.size() == 2 and lvl.key_cells[0] != lvl.key_cells[1]
		and not lvl.key_cells.has(lvl.start_cell) and not lvl.key_cells.has(lvl.exit_cell), "%s" % [lvl.key_cells])
	check("2 chests", lvl.chests.size() == 2)
	check("vault is on a wall without a doorway", not rooms[lvl.exit_cell]["links"].has(lvl.exit_cell + lvl.vault_wall))
	var other = load("res://scripts/dungeon/gallery_generator.gd").new()
	root.add_child(other)
	other.generate(4242 + 1, 10)
	var same := true
	for c in rooms:
		if not other.rooms.has(c):
			same = false
	check("different seeds give different layouts", not same)
	other.queue_free()

	# 2. Player starts on the floor
	check("player starts on the floor", player.is_on_floor() and absf(player.global_position.y) < 0.2,
		"pos=%s" % player.global_position)

	# 3. Route-finding: following waypoints from the start reaches the exit room
	var p: Vector3 = rooms[lvl.start_cell]["center"]
	var goal: Vector3 = rooms[lvl.exit_cell]["center"]
	var steps := 0
	while lvl.cell_of(p) != lvl.exit_cell and steps < 2000:
		var wp: Vector3 = lvl.next_waypoint(p, goal)
		var d := Vector3(wp.x - p.x, 0, wp.z - p.z)
		p += d.normalized() * minf(0.5, d.length()) if d.length() > 0.01 else Vector3.ZERO
		steps += 1
	check("waypoints lead from start to exit", lvl.cell_of(p) == lvl.exit_cell, "%d steps" % steps)

	# 4. Vault is sealed until both keys are found
	var vault: Node3D = lvl.vault
	vault.interact()
	check("vault stays shut without keys", not vault.is_open and vault.get_prompt().contains("sealed"))
	# Walk into the first key
	player.global_position = lvl.keys[0].global_position + Vector3(0, 0.1, 2.0)
	await wait_physics(5)
	player.global_position = lvl.keys[0].global_position + Vector3(0, 0.1, 0)
	await wait_physics(5)
	check("walking into a key picks it up", main.keys_found == 1, "keys=%d" % main.keys_found)
	lvl.keys[1].collect()
	await wait_physics(2)
	check("both keys unseal the vault", vault.is_unlocked() and vault.get_prompt().contains("Open"))

	# 5. Chest gives an item
	var dmg_before: float = main.gauntlet.ball_damage
	var hp_before: float = player.max_health
	var speed_before: float = player.walk_speed
	lvl.chests[0].interact()
	await wait_physics(2)
	check("chest gives an item", main.items.size() == 1, "%s" % main.items.map(func(i): return i["name"]))
	check("item changes a stat", main.gauntlet.ball_damage != dmg_before or player.max_health != hp_before
		or player.walk_speed != speed_before or main.items[0]["id"] in ["lodestone", "ivy"])
	lvl.chests[0].interact()
	await wait_physics(2)
	check("a chest only opens once", main.items.size() == 1)

	# 6. Enemies: statue chases and slams, bust shoots
	var start_room: Dictionary = rooms[lvl.start_cell]
	var sc: Vector3 = start_room["center"]
	player.global_position = sc + Vector3(0, 0.1, 0)
	player.health = player.max_health
	await wait_physics(10)
	var statue: Node3D = main.director.spawn("statue", sc + Vector3(0, 0, 4.5))
	await wait_physics(240)
	check("statue reaches and slams the player", player.health < player.max_health, "hp=%.0f" % player.health)
	statue.queue_free()
	player.health = player.max_health
	await wait_physics(5)
	# A statue two rooms away finds its way over.
	var far_cell: Vector2i = lvl.start_cell
	var dists: Dictionary = lvl.graph_distances(lvl.start_cell)
	for c in dists:
		if dists[c] == 2:
			far_cell = c
			break
	if far_cell != lvl.start_cell:
		var walker: Node3D = main.director.spawn("statue", rooms[far_cell]["center"])
		walker.set("slam_damage", 0.0)
		var d0: float = walker.global_position.distance_to(player.global_position)
		var trail := PackedStringArray()
		for k in 10:
			await wait_physics(120)
			if is_instance_valid(walker):
				trail.append("%.0f" % walker.global_position.distance_to(player.global_position))
		var d1: float = walker.global_position.distance_to(player.global_position) if is_instance_valid(walker) else 0.0
		check("statue walks through rooms to the player", d1 < 6.0, "%.1f m, then %s" % [d0, " ".join(trail)])
		if is_instance_valid(walker):
			walker.queue_free()
	player.health = player.max_health
	var bust: Node3D = main.director.spawn("bust", sc + Vector3(0, 0, 7.0))
	await wait_physics(300)
	check("bust shoots the player", player.health < player.max_health, "hp=%.0f" % player.health)
	check("bust hovers", is_instance_valid(bust) and bust.global_position.y > 1.5, "y=%.1f" % bust.global_position.y)
	# Kill it with magnet balls
	player.health = player.max_health
	if is_instance_valid(bust):
		bust.set_physics_process(false)
		bust.global_position = player.global_position + Vector3(0, 1.4, -6.0)
		player.rotation.y = 0.0
		player.get_node("Head").rotation.x = 0.0
		await wait_physics(3)
		# A near miss (aimed just past the edge of the bust) still counts.
		bust.global_position = player.global_position + Vector3(0.75, 1.0, -8.0)
		await wait_physics(2)
		var hp0: float = bust.health
		main.gauntlet.fire()
		await wait_physics(12)
		check("a near miss on a bust still hits", bust.health < hp0, "hp %.0f -> %.0f" % [hp0, bust.health])
		bust.global_position = player.global_position + Vector3(0, 1.4, -6.0)
		await wait_physics(40)
		for i in 6:
			if is_instance_valid(bust):
				main.gauntlet.fire()
			await wait_physics(20)
		check("magnet balls destroy a bust", not is_instance_valid(bust))

	# 6b. Magnetize (R): pulls enemies, swallows bolts, charged by balls, bursts
	for e in get_nodes_in_group("enemies"):
		e.queue_free()
	player.global_position = sc + Vector3(0, 0.1, 0)
	player.rotation.y = 0.0
	player.get_node("Head").rotation.x = 0.0
	player.health = player.max_health
	await wait_physics(30)
	var mag: Node = player.get_node("Magnetize")
	var thrown: Node3D = mag.throw()
	check("R throws a Magnetize orb", thrown != null and not mag.is_ready())
	check("Magnetize has a cooldown", mag.throw() == null, "%.1fs left" % mag.cooldown_left)
	await wait_physics(90)
	check("the orb opens a field where it lands", is_instance_valid(thrown) and thrown.state == 1)
	if is_instance_valid(thrown):
		thrown.queue_free()
	var Orb = load("res://scripts/weapons/magnetize_orb.gd")
	var orb: Node3D = Orb.new()
	orb.duration = 3.0
	main.add_child(orb)
	orb.global_position = sc + Vector3(0, 1.3, -5.0)
	orb._open_field()
	var b2: Node3D = main.director.spawn("bust", orb.global_position + Vector3(4.0, 0, 0))
	b2.set("fire_interval", 999.0)
	b2.set("move_speed", 0.0)
	var s2: Node3D = main.director.spawn("statue", orb.global_position + Vector3(-4.5, -1.3, 0))
	s2.set("move_speed", 0.0)
	s2.set("slam_damage", 0.0)
	await wait_physics(5)
	var bd0: float = b2.global_position.distance_to(orb.global_position)
	var sd0: float = Vector2(s2.global_position.x - orb.global_position.x, s2.global_position.z - orb.global_position.z).length()
	var bhp0: float = b2.health
	var Bolt = load("res://scripts/enemies/enemy_bolt.gd")
	var bolt: Node3D = Bolt.new()
	main.add_child(bolt)
	bolt.global_position = orb.global_position + Vector3(0, 0, 5.5)
	bolt.launch(Vector3(1, 0, 0), [])
	await wait_physics(60)
	var bd1: float = b2.global_position.distance_to(orb.global_position) if is_instance_valid(b2) else 0.0
	var sd1: float = Vector2(s2.global_position.x - orb.global_position.x, s2.global_position.z - orb.global_position.z).length() if is_instance_valid(s2) else 0.0
	check("Magnetize pulls a bust in", bd1 < bd0 - 1.5, "%.1f -> %.1f m" % [bd0, bd1])
	check("Magnetize pulls a statue in", sd1 < sd0 - 1.0, "%.1f -> %.1f m" % [sd0, sd1])
	check("Magnetize swallows enemy bolts", not is_instance_valid(bolt) and orb.charge >= orb.charge_per_bolt, "charge %.0f" % orb.charge)
	check("Magnetize damages enemies inside", not is_instance_valid(b2) or b2.health < bhp0)
	# Shoot balls into the orb: they get magnetized, pulse on arrival, and circle the core.
	var to_orb: Vector3 = orb.global_position - player.get_node("Head").global_position
	player.rotation.y = atan2(-to_orb.x, -to_orb.z)
	player.get_node("Head").rotation.x = atan2(to_orb.y, Vector2(to_orb.x, to_orb.z).length())
	await wait_physics(2)
	var shp0: float = s2.health if is_instance_valid(s2) else 0.0
	main.gauntlet.fire()
	await wait_physics(30)
	check("a ball shot into the orb is held inside", orb.held_balls.size() == 1 and main.gauntlet.loaded_count() == 2,
		"held=%d loaded=%d" % [orb.held_balls.size(), main.gauntlet.loaded_count()])
	check("its arrival pulses damage through the field", not is_instance_valid(s2) or s2.health <= shp0 - 20.0,
		"statue hp %.0f -> %.0f" % [shp0, s2.health if is_instance_valid(s2) else 0.0])
	main.gauntlet.fire()
	await wait_physics(30)
	check("a second ball is held too", orb.held_balls.size() == 2)
	main.gauntlet.recall_all()
	await wait_physics(10)
	check("held balls stay in the orb until it bursts", orb.held_balls.size() == 2)
	# Recast (right click again) detonates with a bonus per held ball, then balls come home.
	var mag2: Node = player.get_node("Magnetize")
	mag2.active_orb = orb
	var shp: float = s2.health if is_instance_valid(s2) else 0.0
	mag2.use()
	await wait_physics(2)
	check("recast detonates the orb", not orb.is_active())
	check("detonation hits hard (bonus per held ball)", not is_instance_valid(s2) or s2.health <= shp - (orb.burst_damage + 2 * orb.detonate_per_ball) + 1.0,
		"statue hp %.0f -> %.0f" % [shp, s2.health if is_instance_valid(s2) else 0.0])
	await wait_physics(90)
	check("the balls fly back to you after", main.gauntlet.loaded_count() == 3, "loaded=%d" % main.gauntlet.loaded_count())
	# An orb left alone bursts by itself and lets its balls go.
	main.gauntlet.reset_all()
	var orb2: Node3D = Orb.new()
	orb2.duration = 1.0
	main.add_child(orb2)
	orb2.global_position = player.get_node("Head").global_position + Vector3(0, 0, -6).rotated(Vector3.UP, player.rotation.y)
	orb2._open_field()
	var s3: Node3D = main.director.spawn("statue", orb2.global_position + Vector3(0, -1.3, 0))
	s3.set("move_speed", 0.0)
	s3.set("slam_damage", 0.0)
	s3.set("base_health", 1000.0)
	await wait_physics(2)
	s3.max_health = 1000.0
	s3.health = 1000.0
	main.gauntlet.fire()
	await wait_physics(20)
	var s3_before: float = s3.health
	await wait_physics(80)
	check("an orb left alone bursts and releases its balls", not is_instance_valid(orb2) and main.gauntlet.loaded_count() == 3,
		"loaded=%d" % main.gauntlet.loaded_count())
	check("the automatic burst counts held balls too", s3_before - s3.health >= 40.0 + 35.0 - 1.0,
		"took %.0f" % (s3_before - s3.health))
	s3.queue_free()
	for e in get_nodes_in_group("enemies"):
		e.queue_free()
	player.health = player.max_health
	await wait_physics(5)

	# 7. Director spawns, and gets harder per floor
	main.director.enabled = true
	main.director.credits = 40.0
	var n: int = main.director.spawn_wave()
	check("director spawns a wave", n > 0, "%d enemies" % n)
	var d_floor1: float = main.director.difficulty()
	for e in get_nodes_in_group("enemies"):
		e.queue_free()
	main.director.enabled = false

	# 8. Through the vault to floor 2
	vault.interact()
	check("vault opens", vault.is_open)
	await wait_physics(10)
	player.global_position = vault.global_position - vault.global_transform.basis.z * 0.8 + Vector3(0, 0.1, 0)
	await wait_physics(10)
	check("stepping into the vault goes to floor 2", main.floor_number == 2 and main.level != lvl, "floor=%d" % main.floor_number)
	await wait_physics(5)
	check("floor 2 is bigger", main.level.rooms.size() == 11, "%d rooms" % main.level.rooms.size())
	check("keys reset on a new floor", main.keys_found == 0)
	check("items carry over", main.items.size() == 1)
	check("difficulty rises per floor", main.director.difficulty() > d_floor1 * 1.2,
		"%.2f -> %.2f" % [d_floor1, main.director.difficulty()])
	check("player on the floor of floor 2", player.is_on_floor() or absf(player.global_position.y) < 0.3)

	# 9. Clearing floor 5 wins the run
	main.floor_number = 5
	main._on_vault_entered()
	await wait_physics(2)
	check("clearing floor 5 wins", main.finished)
	main.start_run()
	await wait_physics(5)
	check("new run starts on floor 1 with no items", main.floor_number == 1 and main.items.is_empty() and not main.finished)

	# 10. Dying restarts the run
	main.floor_number = 3
	main.items.append({"id": "heart", "name": "Marble Heart"})
	player.take_damage(9999.0, player.global_position + Vector3.FORWARD)
	await wait_physics(5)
	check("dying restarts on floor 1", main.floor_number == 1 and main.items.is_empty(), "floor=%d" % main.floor_number)
	check("stats reset after death", is_equal_approx(player.max_health, 100.0) and is_equal_approx(main.gauntlet.ball_damage, 25.0))

	for r in results:
		print(r)
	print("RESULT: %d failures out of %d checks" % [failures, results.size()])
	quit(1 if failures > 0 else 0)
