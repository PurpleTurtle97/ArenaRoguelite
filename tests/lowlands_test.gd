extends SceneTree
## Lowlands loop test (headless): builds the stage, checks the player lands at the spawn,
## enemies wake up near the player, the bell starts the hold, the hold ends in the
## climb, and reaching the gate clears the stage. Prints RESULT: PASS / FAIL.

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var run: Node3D = load("res://scenes/lowlands.tscn").instantiate()
	run.set("hold_time", 4.0)
	root.add_child(run)
	print("build ms ", Time.get_ticks_msec() - t0, " ", run.get("stage").get("timing"))
	var player: CharacterBody3D = run.get_node("Player")
	var stage: Node3D = run.get("stage")
	await frames(90)
	var gy: float = stage.call("ground", player.global_position.x, player.global_position.z)
	check(player.is_on_floor() and absf(player.global_position.y - gy) < 3.0, "player stands at the spawn (y %.1f, ground %.1f)" % [player.global_position.y, gy])
	check(get_nodes_in_group("chests").size() >= 6, "chests placed (%d)" % get_nodes_in_group("chests").size())
	# Spawn points are on the ground, within range.
	var ok_pts := 0
	for i in 20:
		var p: Vector3 = stage.call("random_point_near", player.global_position, 20.0, 45.0)
		var d := Vector2(p.x - player.global_position.x, p.z - player.global_position.z).length()
		if d >= 19.0 and d <= 46.0:
			ok_pts += 1
	check(ok_pts >= 16, "director spawn points in range (%d / 20)" % ok_pts)
	await frames(60 * 8)
	check(get_nodes_in_group("enemies").size() > 0, "enemies woke up (%d)" % get_nodes_in_group("enemies").size())
	# Every updraft vent throws the player up.
	var vents := []
	for n in stage.get_children():
		if n.get_script() == preload("res://scripts/stages/vent.gd"):
			vents.append(n)
	check(vents.size() == 4, "4 vents")
	if vents.size() > 0:
		player.global_position = vents[0].global_position + Vector3(0, 3.5, 0)
		player.velocity = Vector3.ZERO
		var top := -INF
		for i in 90:
			await physics_frame
			top = maxf(top, player.global_position.y)
		check(top > vents[0].global_position.y + 14.0, "vent lifts the player (%.1f m)" % (top - vents[0].global_position.y))
	var day: Node = stage.get("day")
	check(day != null and float(day.get("progress")) < 0.05 and day.call("phase_name") == "Dawn", "you arrive at dawn")
	var sun: DirectionalLight3D = stage.get("sun")
	var dawn_elev := -sun.rotation_degrees.x
	day.set("progress", 0.5)
	await frames(2)
	check(-sun.rotation_degrees.x > dawn_elev + 30.0, "the sun climbs to midday (%.0f deg -> %.0f deg)" % [dawn_elev, -sun.rotation_degrees.x])
	day.set("progress", 0.3)
	# Ring the bell.
	var pull: Node = null
	for n in stage.get_children():
		if n.has_method("interact") and n.has_signal("rung"):
			pull = n
	check(pull != null, "bell pull exists")
	if pull:
		player.global_position = pull.global_position + Vector3(0, 1.0, 3.0)
		player.velocity = Vector3.ZERO
		pull.call("interact")
		await frames(5)
		check(int(run.get("state")) == 1, "bell starts the hold")
		check(float(day.get("_rush")) > 0.0, "ringing early makes the sun race to dusk")
		await frames(60 * 6)
		check(int(run.get("state")) == 2, "hold ends in the climb")
		await frames(150)
		var choice := get_first_node_in_group("relic_choice")
		var cursed := choice != null
		if choice:
			for id in choice.ids:
				cursed = cursed and String(load("res://scripts/relics/relic_db.gd").info(id)["rarity"]) == "cursed"
			choice._pick(0)
		check(cursed, "after the hold the Keeper offers Cursed relics")
		await frames(2)
		var area: Area3D = run.get("_exit_area")
		check(area != null, "exit gate built")
		if area:
			player.global_position = area.global_position
			player.velocity = Vector3.ZERO
			await frames(10)
			check(int(run.get("state")) == 3, "reaching the gate clears the stage")
	# A second run: never ring it - at dusk the bell tolls by itself.
	run.queue_free()
	await frames(5)
	var run2: Node3D = load("res://scenes/lowlands.tscn").instantiate()
	run2.set("hold_time", 4.0)
	root.add_child(run2)
	await frames(10)
	var day2: Node = run2.get("stage").get("day")
	check(int(run2.get("state")) == 0, "second run starts exploring")
	day2.set("progress", 0.999)
	await frames(30)
	check(int(run2.get("state")) == 1, "at dusk the bell tolls by itself (state %d)" % int(run2.get("state")))
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit()
