## Training test: the Magnetized passive, levels and level-up cards, and every skill
## tree (Barrage, Field, Control and their keystones) in the Training Ground.
## Run: godot --headless --path . --script res://tests/training_test.gd
extends SceneTree

const Magnetized = preload("res://scripts/weapons/magnetized.gd")
const Upgrades = preload("res://scripts/progression/magneto_upgrades.gd")

var main: Node
var player: CharacterBody3D
var gauntlet: Node
var mag: Node
var prog: Node
var spawner: Node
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


func clear_enemies() -> void:
	for e in get_nodes_in_group("enemies"):
		e.free()
	for b in get_nodes_in_group("magnet_balls"):
		b.free()
	gauntlet.reset_all()


## An enemy at `pos` that doesn't move or attack (but can be pulled).
func dummy(kind: String, pos: Vector3, hp := 1000.0) -> Node3D:
	var e: Node3D = spawner.spawn(kind, pos)
	e.set("move_speed", 0.0)
	e.set("slam_damage", 0.0)
	e.set("fire_interval", 9999.0)
	e.max_health = hp
	e.health = hp
	return e


func aim_at(p: Vector3) -> void:
	var head: Node3D = player.get_node("Head")
	var d := p - head.global_position
	player.rotation.y = atan2(-d.x, -d.z)
	head.rotation.x = atan2(d.y, Vector2(d.x, d.z).length())


func shoot_at(e: Node3D, frames := 25) -> void:
	aim_at(e.global_position + Vector3(0, 1.0, 0))
	await wait_physics(2)
	gauntlet.fire()
	await wait_physics(frames)


func _run() -> void:
	main = load("res://scenes/training.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	gauntlet = player.get_node("Gauntlet")
	mag = player.get_node("Magnetize")
	prog = player.get_node("Progression")
	prog.enabled = true  # levels are off in the game for now; the trees are still tested
	spawner = main.get_node("Enemies")
	await wait_physics(40)

	# 1. Training ground
	check("player stands on the training floor", player.is_on_floor())
	await wait_physics(240)
	check("enemies spawn around you", spawner.alive() >= 8, "%d alive" % spawner.alive())
	var far_ok := true
	for i in 20:
		var spot: Vector3 = spawner._find_spot(player.global_position)
		if spot != Vector3.INF and Vector2(spot.x - player.global_position.x, spot.z - player.global_position.z).length() < 17.9:
			far_ok = false
	check("they spawn at a distance", far_ok)
	check("no ability cooldowns in the training ground", player.get_node("Magnetize").cooldown == 0.0
		and player.get_node("Tether").cooldown == 0.0 and player.get_node("Kunai").cooldown == 0.0)
	# The rest of this test checks cooldown behaviour, so put normal cooldowns back.
	player.get_node("Magnetize").cooldown = 12.0
	player.get_node("Tether").cooldown = 5.0
	player.get_node("Kunai").cooldown = 6.0
	spawner.time = 200.0
	check("the crowd and enemy level grow over time", spawner.target_alive() > 10 and spawner.enemy_level() > 1,
		"target %d, level %d" % [spawner.target_alive(), spawner.enemy_level()])
	spawner.time = 0.0
	spawner.enabled = false
	prog.auto_offer = false
	clear_enemies()
	await wait_physics(5)
	player.global_position = Vector3(0, 0.1, 12)
	player.health = player.max_health
	await wait_physics(10)

	# 2. Magnetized passive
	var a := dummy("statue", Vector3(0, 0.1, 2))
	await shoot_at(a)
	check("a ball hit puts a Magnetized stack on", Magnetized.stacks_of(a) == 1)
	await shoot_at(a)
	await shoot_at(a)
	await shoot_at(a)
	check("stacks cap at 3", Magnetized.stacks_of(a) == 3)
	var orbs_shown := 0
	for c in a.get_node("Magnetized").get_children():
		if c.visible:
			orbs_shown += 1
	check("one little orb per stack is shown", orbs_shown == 3)
	Magnetized.stack_duration = 0.5
	await shoot_at(a, 10)
	await wait_physics(50)
	check("stacks fade without hits", Magnetized.stacks_of(a) == 0)
	Magnetized.reset_defaults()

	# 3. XP and level-up cards
	var lvl0: int = prog.level
	var hp_before: float = a.health
	a.health = 1.0
	await shoot_at(a)
	check("killing an enemy gives XP", prog.xp > 0.0 or prog.level > lvl0, "xp %.0f" % prog.xp)
	prog.add_xp(prog.xp_needed())
	check("enough XP levels you up", prog.level == lvl0 + 1 and prog.pending == 1)
	var first: Array = prog.available()
	var only_tier1 := true
	for u in first:
		if u["tier"] != 1:
			only_tier1 = false
	check("at first only small upgrades are offered", only_tier1, "%d options" % first.size())
	prog.open_choice()
	check("level-up pauses and shows 3 cards", paused and prog.is_choosing() and prog.offered.size() == 3)
	var picked_id: String = prog.offered[0]["id"]
	prog.choose(0)
	check("choosing a card applies it and resumes", not paused and not prog.is_choosing() and prog.rank_of(picked_id) == 1)
	prog.reset()
	prog.take("rapid")
	prog.take("heavy")
	var mid := false
	for u in prog.available():
		if u["id"] == "pierce":
			mid = true
	check("2 Barrage picks unlock its mid tier", mid)
	check("keystone needs 4 picks", not prog.available().any(func(u): return u["id"] == "satellites"))
	prog.take("rapid")
	prog.take("snapback")
	check("4 picks unlock the keystone", prog.available().any(func(u): return u["id"] == "satellites"))
	var fi: float = gauntlet.fire_interval
	check("Rapid Fire x2 makes firing faster", fi < 0.26 * 0.8, "%.3f" % fi)
	prog.reset()
	check("reset puts everything back", is_equal_approx(gauntlet.fire_interval, 0.26) and prog.level == 1 and prog.picks.is_empty())
	# Every upgrade can be taken without errors.
	for u in Upgrades.ALL:
		for r in u["max"]:
			prog.take(u["id"])
	check("every upgrade applies", gauntlet.satellites and mag.singularity and Magnetized.vortex_enabled and gauntlet.slot_count == 4)
	prog.reset()
	check("reset after a full build", not gauntlet.satellites and gauntlet.slot_count == 3 and not Magnetized.vortex_enabled)
	clear_enemies()
	await wait_physics(10)

	# 4. Barrage: Pierce and Ricochet
	prog.take("pierce")
	var p1 := dummy("statue", Vector3(0, 0.1, 6))
	var p2 := dummy("statue", Vector3(0, 0.1, 0))
	await shoot_at(p1, 30)
	check("Pierce: ball goes through the first enemy into the second", p1.health < 1000.0 and p2.health < 1000.0,
		"%.0f / %.0f" % [p1.health, p2.health])
	prog.reset()
	clear_enemies()
	prog.take("ricochet")
	var r1 := dummy("statue", Vector3(0, 0.1, 4))
	var r2 := dummy("statue", Vector3(6, 0.1, 2))
	await shoot_at(r1, 30)
	check("Ricochet: ball bounces on to a second enemy", r1.health < 1000.0 and r2.health < 1000.0,
		"%.0f / %.0f" % [r1.health, r2.health])
	prog.reset()
	clear_enemies()
	await wait_physics(10)
	prog.take("fourth")
	var fired := 0
	for i in 5:
		if gauntlet.fire():
			fired += 1
		await wait_physics(12)
	check("Spare Sphere: 4 balls", gauntlet.slot_count == 4 and fired == 4, "fired %d" % fired)
	prog.reset()
	clear_enemies()
	await wait_physics(10)
	# Satellites
	gauntlet.enable_satellites()
	await wait_physics(5)
	var sat_pos: Vector3 = gauntlet.get_slot_position(0)
	check("Satellites: balls orbit you", absf(Vector2(sat_pos.x - player.global_position.x, sat_pos.z - player.global_position.z).length() - 1.5) < 0.3)
	var s1 := dummy("bust", player.global_position + Vector3(1.3, 0.0, 0))
	s1.set_physics_process(false)
	s1.global_position = player.global_position + Vector3(1.2, 0.2, 0.0)
	await wait_physics(90)
	check("Satellites hurt enemies they touch", s1.health < 1000.0, "%.0f" % s1.health)
	prog.reset()
	clear_enemies()
	await wait_physics(10)

	# 5. Field
	prog.take("wide")
	prog.take("reflect")
	prog.take("refund")
	prog.take("singularity")
	var field_target := dummy("statue", Vector3(0, 0.1, 2))
	aim_at(field_target.global_position + Vector3(0, 0.5, 0))
	await wait_physics(2)
	var orb: Node3D = mag.throw()
	check("Wide Field makes the orb bigger", is_equal_approx(orb.radius, 8.0 * 1.2))
	await wait_physics(30)
	var Bolt = load("res://scripts/enemies/enemy_bolt.gd")
	var bolt: Node3D = Bolt.new()
	main.add_child(bolt)
	bolt.global_position = orb.global_position + Vector3(4, 0, 0)
	bolt.launch(Vector3(0, 0, 1), [])
	var victim := dummy("bust", orb.global_position + Vector3(-3, -1.5, 0), 5.0)
	victim.set_physics_process(false)
	await wait_physics(40)
	check("Feedback: a kill inside the field cuts the cooldown", mag.cooldown_left < mag.cooldown - 1.5 - 0.6,
		"%.1f s left" % mag.cooldown_left)
	var ft_hp: float = field_target.health
	mag.use()  # detonate
	await wait_physics(3)
	check("Reflection: swallowed bolts are fired back on burst", orb.bolts_swallowed >= 1 and field_target.health < ft_hp - orb.burst_damage - 10.0,
		"bolts %d, hp %.0f -> %.0f" % [orb.bolts_swallowed, ft_hp, field_target.health])
	var echoes := get_nodes_in_group("magnetize_orbs").filter(func(o): return is_instance_valid(o) and o.is_echo)
	check("Singularity leaves a second orb behind", echoes.size() == 1)
	await wait_physics(200)
	prog.reset()
	clear_enemies()
	mag.cooldown_left = 0.0
	await wait_physics(10)

	# 6. Control
	prog.take("drag")
	prog.take("drag")
	var c1 := dummy("statue", Vector3(0, 0.1, 3))
	for i in 3:
		await shoot_at(c1)
	check("Drag: Magnetized enemies are slowed", c1.speed_mult() < 0.6, "x%.2f" % c1.speed_mult())
	prog.reset()
	clear_enemies()
	prog.take("lock")
	var c2 := dummy("statue", Vector3(0, 0.1, 3))
	for i in 3:
		await shoot_at(c2, 12)
	check("Lodestone Lock: max stacks roots the enemy", c2.speed_mult() == 0.0)
	prog.reset()
	clear_enemies()
	prog.take("deep")
	var c3 := dummy("statue", Vector3(0, 0.1, 3))
	for i in 5:
		await shoot_at(c3, 15)
	check("Deep Charge: 4 stacks", Magnetized.stacks_of(c3) == 4)
	prog.reset()
	clear_enemies()
	prog.take("attraction")
	var c4 := dummy("bust", Vector3(-3, 0.1, 0))
	var c5 := dummy("bust", Vector3(3, 0.1, 0))
	c4.set("move_speed", 0.0)
	c5.set("move_speed", 0.0)
	await shoot_at(c4, 15)
	await shoot_at(c5, 15)
	var gap0: float = c4.global_position.distance_to(c5.global_position)
	await wait_physics(90)
	var gap1: float = c4.global_position.distance_to(c5.global_position)
	check("Attraction: Magnetized enemies drift together", gap1 < gap0 - 1.0, "%.1f -> %.1f m" % [gap0, gap1])
	prog.reset()
	clear_enemies()
	await wait_physics(5)
	# Vortex
	prog.take("vortex")
	var core := dummy("statue", Vector3(0, 0.1, 2))
	var side := dummy("statue", Vector3(7, 0.1, 2))
	await shoot_at(side, 20)  # magnetize the bystander
	gauntlet.reset_all()
	for i in 3:
		await shoot_at(core, 12)
	gauntlet.reset_all()
	check("core enemy is at max stacks", Magnetized.stacks_of(core) == 3)
	var side_d0: float = side.global_position.distance_to(core.global_position)
	var side_hp: float = side.health
	await shoot_at(core, 14)
	check("Vortex: hitting a max-stack enemy sets it off", get_nodes_in_group("enemies").size() >= 2 and Magnetized.stacks_of(core) == 0)
	await wait_physics(60)
	var side_d1: float = side.global_position.distance_to(core.global_position)
	check("Vortex sucks in other Magnetized enemies", side_d1 < side_d0 - 2.5, "%.1f -> %.1f m" % [side_d0, side_d1])
	check("Vortex pops and hurts them", side.health < side_hp - 20.0, "%.0f -> %.0f" % [side_hp, side.health])
	prog.reset()
	clear_enemies()

	# 6b. Lodestone Tether (E) and the F interact key
	var e_tether := InputMap.action_get_events("tether").any(func(e): return e is InputEventKey and e.physical_keycode == KEY_E)
	var f_use := InputMap.action_get_events("interact").any(func(e): return e is InputEventKey and e.physical_keycode == KEY_F)
	check("E is Tether, F is use", e_tether and f_use)
	var teth: Node = player.get_node("Tether")
	clear_enemies()
	player.global_position = Vector3(0, 0.1, 12)
	player.velocity = Vector3.ZERO
	await wait_physics(20)
	# To a wall: aim at one of the ring walls.
	var wall_angle := 3.0 * PI / 8.0  # centre of one of the ring walls
	var wall_point := Vector3(cos(wall_angle), 0, sin(wall_angle)) * 33.4 + Vector3(0, 3.0, 0)
	aim_at(wall_point)
	await wait_physics(2)
	var start_pos := player.global_position
	check("Tether fires at a wall", teth.fire() and teth.is_pulling())
	await wait_physics(10)
	check("Tether yanks you toward it fast", player.global_position.distance_to(start_pos) > 3.5 and player.velocity.length() > 20.0,
		"moved %.1f m, %.0f m/s" % [player.global_position.distance_to(start_pos), player.velocity.length()])
	check("Tether has a cooldown", not teth.is_ready() and not teth.fire())
	await wait_physics(80)
	check("Tether lets go at the end", not teth.is_pulling())
	teth.cooldown_left = 0.0
	player.global_position = Vector3(0, 0.1, 12)
	player.velocity = Vector3.ZERO
	await wait_physics(20)
	# To an enemy: pulled up to it, it gets a stack.
	var te := dummy("statue", Vector3(0, 0.1, -6))
	aim_at(te.global_position + Vector3(0, 1.2, 0))
	await wait_physics(2)
	teth.fire()
	await wait_physics(50)
	var gap: float = Vector2(player.global_position.x - te.global_position.x, player.global_position.z - te.global_position.z).length()
	check("Tether pulls you up to an enemy (and stops)", not teth.is_pulling() and gap < 4.0 and gap > 1.0, "%.1f m away" % gap)
	check("Tethered enemy gets Magnetized", Magnetized.stacks_of(te) >= 1)
	clear_enemies()
	teth.cooldown_left = 0.0
	# Through your own orb: slung through it.
	player.global_position = Vector3(0, 0.1, 12)
	player.velocity = Vector3.ZERO
	await wait_physics(20)
	var Orb = load("res://scripts/weapons/magnetize_orb.gd")
	var sling_orb: Node3D = Orb.new()
	sling_orb.duration = 3.0
	main.add_child(sling_orb)
	sling_orb.global_position = Vector3(0, 1.5, 2)
	sling_orb._open_field()
	aim_at(sling_orb.global_position)
	await wait_physics(2)
	teth.fire()
	check("Tether at your orb slings you through it", teth.through_orb)
	await wait_physics(30)
	check("you come out the far side with speed", player.global_position.z < 2.0 and player.velocity.length() > 15.0,
		"z %.1f, %.0f m/s" % [player.global_position.z, player.velocity.length()])
	sling_orb.queue_free()
	await wait_physics(60)
	teth.cooldown_left = 0.0
	# Jump lets go early.
	player.global_position = Vector3(0, 0.1, 12)
	player.velocity = Vector3.ZERO
	await wait_physics(20)
	aim_at(wall_point)
	await wait_physics(2)
	teth.fire()
	await wait_physics(5)
	Input.action_press("jump")
	await wait_physics(2)
	Input.action_release("jump")
	check("jump lets go of the tether early", not teth.is_pulling())
	await wait_physics(90)
	player.global_position = Vector3(0, 0.1, 12)

	# 6c. Magnetize is the R ultimate: a blender of whirling blades
	clear_enemies()
	prog.reset()
	player.global_position = Vector3(0, 0.1, 12)
	player.velocity = Vector3.ZERO
	await wait_physics(20)
	var mz: Node = player.get_node("Magnetize")
	var r_ult := false
	for e in InputMap.action_get_events("ultimate"):
		if e is InputEventKey and e.physical_keycode == KEY_R:
			r_ult = true
	check("Magnetize is on R now", r_ult and mz.key_label == "R")
	mz.cooldown_left = 0.0
	var blend_target := dummy("statue", Vector3(0, 0.1, -2), 3000.0)
	blend_target.set_physics_process(false)
	await wait_physics(3)
	aim_at(blend_target.global_position + Vector3(0, 1.0, 0))
	await wait_physics(2)
	var bl_orb: Node3D = mz.throw()
	await wait_physics(30)
	check("the field has whirling blades", bl_orb.blade_total() >= 4, "%d blades" % bl_orb.blade_total())
	var bp0: Vector3 = bl_orb.blade_point(0, bl_orb.blade_total())
	await wait_physics(6)
	var bp1: Vector3 = bl_orb.blade_point(0, bl_orb.blade_total())
	check("the blades spin fast", bp0.distance_to(bp1) > 1.0, "%.2f m in 0.1 s" % bp0.distance_to(bp1))
	var hp_b: float = blend_target.health
	await wait_physics(60)
	check("the blades shred what they pass", hp_b - blend_target.health > 40.0, "took %.0f in 1 s" % (hp_b - blend_target.health))
	mz.use()
	await wait_physics(3)
	check("R again detonates it", not bl_orb.is_active())
	await wait_physics(120)
	clear_enemies()
	# Shredder keystone: more blades, and blade hits Magnetize.
	prog.take("shredder")
	check("Shredder is a Control keystone", Upgrades.by_id("shredder")["branch"] == "control" and Upgrades.by_id("shredder")["tier"] == 3)
	mz.cooldown_left = 0.0
	var sh_target := dummy("statue", Vector3(0, 0.1, -2), 3000.0)
	sh_target.set_physics_process(false)
	await wait_physics(3)
	aim_at(sh_target.global_position + Vector3(0, 1.0, 0))
	await wait_physics(2)
	var sh_orb: Node3D = mz.throw()
	await wait_physics(50)
	check("Shredder adds 2 blades", sh_orb.blade_total() >= 6, "%d blades" % sh_orb.blade_total())
	check("Shredder blade hits Magnetize", Magnetized.stacks_of(sh_target) >= 1)
	mz.use()
	await wait_physics(120)
	prog.reset()
	check("reset removes Shredder", not mz.shredder)
	clear_enemies()

	# 6d. Magnet Kunai (right click): 3 blades that stick, then pull together and crash
	var ku: Node = player.get_node("Kunai")
	ku.cooldown_left = 0.0
	player.global_position = Vector3(0, 0.1, 12)
	player.velocity = Vector3.ZERO
	await wait_physics(10)
	var ka := dummy("statue", Vector3(-5, 0.1, -2), 3000.0)
	var kb := dummy("statue", Vector3(5, 0.1, -2), 3000.0)
	await wait_physics(3)
	check("3 kunai charges", ku.charges_left() == 3)
	var hp_ka: float = ka.health
	aim_at(ka.global_position + Vector3(0, 1.0, 0))
	await wait_physics(2)
	ku.use()
	aim_at(kb.global_position + Vector3(0, 1.0, 0))
	await wait_physics(2)
	ku.use()
	aim_at(Vector3(0, 0.0, -12))  # the third into the floor
	await wait_physics(2)
	ku.use()
	await wait_physics(40)
	var stuck_n := 0
	for k in ku.thrown:
		if is_instance_valid(k) and k.is_stuck():
			stuck_n += 1
	check("thrown kunai stick (enemies and floor)", stuck_n == 3, "%d stuck" % stuck_n)
	check("a kunai hit hurts and Magnetizes", ka.health < hp_ka and Magnetized.stacks_of(ka) >= 1)
	check("with all 3 out, no charges left", ku.charges_left() == 0 and ku.hud_state()["caption"] == "COLLIDE")
	var kugap0: float = ka.global_position.distance_to(kb.global_position)
	var hp_a2: float = ka.health
	ku.use()  # pull them together
	await wait_physics(30)
	var kugap1: float = ka.global_position.distance_to(kb.global_position) if is_instance_valid(ka) and is_instance_valid(kb) else 0.0
	check("recast drags the stuck enemies together", kugap1 < kugap0 - 3.0, "%.1f -> %.1f m" % [kugap0, kugap1])
	await wait_physics(40)
	check("they crash for a collision blast", hp_a2 - ka.health >= ku.crash_damage + ku.crash_per_enemy, "took %.0f" % (hp_a2 - ka.health))
	check("then the charges are on cooldown", ku.cooldown_left > 0.0 and ku.charges_left() == 0)
	ku.cooldown_left = 0.0
	await wait_physics(60)
	check("and come back", ku.charges_left() == 3)
	clear_enemies()

	# 7. Training keys
	var made: int = spawner.spawn_wave(10)
	check("K spawns a wave", made >= 8, "%d" % made)
	prog.debug_levels = true
	var lv: int = prog.level
	prog.add_xp(prog.xp_needed() - prog.xp)
	check("L-style free level works", prog.level == lv + 1)

	for r in results:
		print(r)
	print("RESULT: %d failures out of %d checks" % [failures, results.size()])
	quit(1 if failures > 0 else 0)
