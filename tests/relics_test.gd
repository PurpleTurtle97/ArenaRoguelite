## Relics test: the shared statuses (Bleed, Burn, Daze), the relic hooks and the medieval
## relics, the choice screen, and the relic sites in the Lowlands.
## Run: godot --headless --path . --script res://tests/relics_test.gd
extends SceneTree

const Hit = preload("res://scripts/relics/hit.gd")
const Status = preload("res://scripts/relics/status.gd")
const DB = preload("res://scripts/relics/relic_db.gd")

var main: Node
var player: CharacterBody3D
var bag: Node
var spawner: Node
var failures := 0
var results: Array[String] = []


func check(name: String, ok: bool, detail := "") -> void:
	results.append(("PASS " if ok else "FAIL ") + name + ("  (" + detail + ")" if detail else ""))
	if not ok:
		failures += 1


func wait_physics(n: int) -> void:
	for i in n:
		await physics_frame


func _initialize() -> void:
	load("res://scripts/fx/juice.gd").hitstop_enabled = false
	_run.call_deferred()


func dummy(pos: Vector3, hp := 1000.0) -> Node3D:
	var e: Node3D = spawner.spawn("statue", pos)
	e.set("move_speed", 0.0)
	e.set("slam_damage", 0.0)
	e.max_health = hp
	e.health = hp
	return e


func clear() -> void:
	for e in get_nodes_in_group("enemies"):
		e.free()
	for b in bag._banners:
		if is_instance_valid(b["node"]):
			b["node"].free()
	bag._banners.clear()
	for k in bag.relics.keys():
		bag.remove(k)
	bag.barrier = 0.0
	player.health = player.max_health


func aim_at(p: Vector3) -> void:
	var head: Node3D = player.get_node("Head")
	var d := p - head.global_position
	player.rotation.y = atan2(-d.x, -d.z)
	head.rotation.x = atan2(d.y, Vector2(d.x, d.z).length())


func _run() -> void:
	main = load("res://scenes/training.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	bag = player.get_node("Relics")
	spawner = main.get_node("Enemies")
	await wait_physics(30)
	spawner.enabled = false
	check("the player carries a relic bag", bag != null and bag.is_in_group("relic_bag"))
	check("the training ground turns on the relic key", bag.debug)
	clear()
	player.global_position = Vector3(0, 0.1, 12)
	await wait_physics(5)

	# 1. Statuses
	var e := dummy(Vector3(0, 0.1, 2))
	await wait_physics(5)
	Status.bleed(e, 3)
	var hp0: float = e.health
	await wait_physics(60)
	check("Bleed: 3 stacks hurt over time", hp0 - e.health > 6.0 and hp0 - e.health < 12.0, "%.1f in 1 s" % (hp0 - e.health))
	Status.bleed(e, 20)
	check("Bleed caps at 10 stacks", Status.bleed_of(e) == 10)
	var e2 := dummy(Vector3(4, 0.1, 2))
	await wait_physics(3)
	Status.burn(e2, 2.0)
	hp0 = e2.health
	await wait_physics(60)
	check("Burn hurts over time", hp0 - e2.health > 6.0, "%.1f in 1 s" % (hp0 - e2.health))
	await wait_physics(80)
	check("Burn wears off", not Status.is_burning(e2))
	Status.daze(e2, 0.5)
	check("Daze stops the enemy", e2.speed_mult() == 0.0 and not e2._tick_common(0.016))
	await wait_physics(40)
	check("Daze wears off", e2.speed_mult() > 0.0)
	clear()

	# 2. Hit kinds and the proc rule
	bag.add("whetstone", false)
	e = dummy(Vector3(0, 0.1, 2))
	await wait_physics(3)
	Hit.deal(e, 25.0, player.global_position, 0.0, Hit.PRIMARY)
	check("Whetstone: first hit +50%", is_equal_approx(1000.0 - e.health, 37.5), "%.1f" % (1000.0 - e.health))
	check("Whetstone: first hit Bleeds", Status.bleed_of(e) == 2)
	hp0 = e.health
	Hit.deal(e, 25.0, player.global_position, 0.0, Hit.PRIMARY)
	check("Whetstone: later hits are normal", is_equal_approx(hp0 - e.health, 25.0))
	e2 = dummy(Vector3(4, 0.1, 2))
	await wait_physics(3)
	Hit.deal(e2, 25.0, player.global_position, 0.0, Hit.RELIC)
	check("proc rule: relic damage triggers no relics", Status.bleed_of(e2) == 0)
	bag.add("whetstone", false)
	check("a second copy tempers the relic", bag.tier("whetstone") == 2 and is_equal_approx(bag.t("whetstone"), 1.5))
	clear()

	# 3. Abilities: Bone Dice, Knight's Banner, Bell of the Drowned
	var kunai: Node = player.get_node("Kunai")
	var magnetize: Node = player.get_node("Magnetize")
	kunai.cooldown = 6.0
	bag.add("dice", false)
	var free_uses := 0
	for i in 300:
		kunai.start_cooldown()
		if kunai.cooldown_left == 0.0:
			free_uses += 1
	check("Bone Dice: ~15% of uses skip the cooldown", free_uses > 20 and free_uses < 75, "%d / 300" % free_uses)
	kunai.cooldown_left = 0.0
	bag.remove("dice")
	check("abilities report their cooldown through the relics", kunai.has_method("start_cooldown") and magnetize.is_ultimate)
	bag.add("banner", false)
	magnetize.start_cooldown()
	magnetize.cooldown_left = 0.0
	await wait_physics(2)
	e = dummy(Vector3(0, 0.1, 6))
	await wait_physics(3)
	Hit.deal(e, 20.0, player.global_position, 0.0, Hit.ABILITY)
	check("Knight's Banner: the ultimate plants it, +25% inside", is_equal_approx(1000.0 - e.health, 25.0), "%.1f" % (1000.0 - e.health))
	clear()
	await wait_physics(2)
	bag.add("drowned_bell", false)
	e = dummy(player.global_position + Vector3(0, 0, -5))
	await wait_physics(3)
	kunai.start_cooldown()
	check("Bell of the Drowned: an ability tolls (damage + Daze)", e.health < 1000.0 - 90.0 and Status.is_dazed(e), "%.0f" % (1000.0 - e.health))
	hp0 = e.health
	kunai.start_cooldown()
	check("...then not again for 20 s", is_equal_approx(e.health, hp0))
	magnetize.start_cooldown()
	check("...but the ultimate always tolls", e.health < hp0)
	kunai.cooldown_left = 0.0
	magnetize.cooldown_left = 0.0
	clear()

	# 4. Kills: Handbell, Plague Censer, Mail of the Crusade
	bag.add("handbell", false)
	bag.add("censer", false)
	bag.add("mail", false)
	e = dummy(Vector3(0, 0.1, 2), 30.0)
	e2 = dummy(Vector3(2, 0.1, 2))
	await wait_physics(3)
	Status.bleed(e, 4)
	Hit.deal(e, 50.0, player.global_position, 0.0, Hit.PRIMARY)
	await wait_physics(2)
	check("Handbell: a kill Dazes those nearby", Status.is_dazed(e2))
	check("Plague Censer: the dead enemy's Bleed spreads", Status.bleed_of(e2) >= 4)
	check("Mail of the Crusade: kills give barrier", is_equal_approx(bag.barrier, 5.0))
	check("kills are counted for the era", bag.kills_this_era >= 1)
	var hp_p: float = player.health
	player.take_damage(4.0, player.global_position)
	check("barrier soaks damage first", is_equal_approx(player.health, hp_p) and bag.barrier < 2.0)
	clear()

	# 5. Getting hurt: Crown of Thorns, Martyr's Reliquary, Penitent's Chain
	await wait_physics(130)  # past the respawn invulnerability, if any
	bag.add("crown", false)
	e = dummy(player.global_position + Vector3(0, 0, -2))
	await wait_physics(3)
	player.take_damage(10.0, e.global_position)
	check("Crown of Thorns: the attacker takes damage back and Bleeds", e.health < 1000.0 and Status.bleed_of(e) >= 3)
	clear()
	bag.add("chain", false)
	player.take_damage(20.0, player.global_position)
	e = dummy(Vector3(0, 0.1, 2))
	await wait_physics(3)
	Hit.deal(e, 10.0, player.global_position, 0.0, Hit.ABILITY)
	check("Penitent's Chain: the next ability hit adds the damage taken", 1000.0 - e.health >= 29.5 and 1000.0 - e.health < 34.0, "%.1f" % (1000.0 - e.health))
	clear()
	bag.add("martyr", false)
	player.health = 10.0
	player.take_damage(50.0, player.global_position)
	check("Martyr's Reliquary: survive a killing blow at 50%", is_equal_approx(player.health, player.max_health * 0.5))
	check("...and it shatters", not bag.has("martyr"))
	clear()

	# 6. Cursed
	bag.add("maiden", false)
	check("Iron Maiden: +60% max health", is_equal_approx(player.max_health, 160.0))
	await wait_physics(2)
	check("Iron Maiden: slower", player.walk_speed < 5.8)
	bag.remove("maiden")
	check("removing it restores health and speed", is_equal_approx(player.max_health, 100.0))
	await wait_physics(2)
	check("...and speed", is_equal_approx(player.walk_speed, 5.8))
	bag.add("black_death", false)
	check("Black Death Mask: statuses tick twice as fast, no regen", Status.tick_speed == 2.0 and player.regen_per_second == 0.0)
	bag.remove("black_death")
	bag.add("hood", false)
	e = dummy(Vector3(0, 0.1, 2), 100.0)
	await wait_physics(3)
	e.health = 12.0
	Hit.deal(e, 1.0, player.global_position, 0.0, Hit.PRIMARY)
	await wait_physics(2)
	check("Executioner's Hood: low enemies die outright", not is_instance_valid(e) or e.is_dead())
	clear()

	# 6b. Rosary of the Fallen, Archer's Bracer, Lark's Feather
	bag.add("rosary", false)
	kunai.cooldown = 6.0
	kunai.cooldown_left = 6.0
	magnetize.cooldown = 25.0
	magnetize.cooldown_left = 25.0
	e = dummy(Vector3(0, 0.1, 2), 10.0)
	await wait_physics(3)
	Hit.deal(e, 50.0, player.global_position, 0.0, Hit.PRIMARY)
	check("Rosary: a kill takes 5% of each full cooldown off", kunai.cooldown_left > 5.6 and kunai.cooldown_left < 5.72 and magnetize.cooldown_left > 23.6 and magnetize.cooldown_left < 23.77,
		"%.2f / %.2f" % [kunai.cooldown_left, magnetize.cooldown_left])
	kunai.cooldown_left = 0.0
	magnetize.cooldown_left = 0.0
	clear()
	var g: Node = player.get_node("Gauntlet")
	await wait_physics(2)
	check("base attack speed is 1", is_equal_approx(g.attack_speed, 1.0))
	bag.add("bracer", false)
	await wait_physics(2)
	check("Archer's Bracer: +15% attack speed", is_equal_approx(g.attack_speed, 1.15))
	bag.remove("bracer")
	await wait_physics(2)
	check("...and it goes back", is_equal_approx(g.attack_speed, 1.0))
	bag.add("cockerel", false)
	var day_node := Node.new()
	day_node.set_script(load("res://scripts/stages/day_cycle.gd"))
	main.add_child(day_node)
	day_node.set("progress", 0.1)
	await wait_physics(2)
	check("Lark's Feather: +20% speed in the morning", is_equal_approx(player.walk_speed, 5.8 * 1.2))
	day_node.set("progress", 0.6)
	await wait_physics(2)
	check("...and not after", is_equal_approx(player.walk_speed, 5.8))
	day_node.queue_free()
	clear()

	# 7. Ballista Bolt: every 7th primary hit fires a piercing bolt down the aim
	bag.add("ballista", false)
	e = dummy(Vector3(0, 0.1, 0))
	e2 = dummy(Vector3(0, 0.1, -8))
	await wait_physics(3)
	aim_at(Vector3(0, 1.0, -4))
	await wait_physics(2)
	var hp2: float = e2.health
	for i in 7:
		Hit.deal(e, 1.0, player.global_position, 0.0, Hit.PRIMARY)
	check("Ballista Bolt: the 7th hit's bolt pierces down the line", hp2 - e2.health >= 70.0, "%.0f" % (hp2 - e2.health))
	clear()

	# 7b. HUD: the primary is on the ability bar; Esc pauses; hovering shows what things do.
	var hud: Control = player.get_node("HUD/Root")
	var names := []
	for slot in hud.w["ability_bar"].get_children():
		names.append(String(slot.ability.get("display_name")))
	check("the ability bar shows the primary first", names.size() == 4 and names[0] == "MAGNET SHOT", str(names))
	bag.add("falcon", false)
	await process_frame
	hud.set_paused(true)
	check("Esc pauses the game", paused and hud.is_paused())
	var first: Control = hud.w["ability_bar"].get_child(0)
	check("on the pause screen the slots can be hovered", first.mouse_filter == Control.MOUSE_FILTER_STOP)
	first.mouse_entered.emit()
	check("hovering the primary shows its tooltip", hud._tip.visible and hud._tip_title.text == "MAGNET SHOT" and hud._tip_meta.text.contains("no cooldown") and hud._tip_body.text.length() > 40)
	first.mouse_exited.emit()
	var rs: Control = hud.w["relic_row"].get_child(0)
	rs.mouse_entered.emit()
	check("hovering a relic shows its effect", hud._tip.visible and hud._tip_title.text == "Falconer's Glove")
	check("...with its era and rarity", hud._tip_meta.text.contains("ERA I") and hud._tip_meta.text.contains("MEDIEVAL") and hud._tip_meta.text.contains("GILDED"), hud._tip_meta.text)
	rs.mouse_exited.emit()
	var ult: Control = hud.w["ability_bar"].get_child(3)
	ult.mouse_entered.emit()
	check("the ultimate's tooltip says so", hud._tip_meta.text.contains("ULTIMATE"))
	ult.mouse_exited.emit()
	hud.set_paused(false)
	check("Esc again resumes", not paused and first.mouse_filter == Control.MOUSE_FILTER_IGNORE and not hud._tip.visible)
	clear()

	# 8. The choice screen
	bag.offer(["flask", "candle", "spurs"], "TEST")
	await process_frame
	var screen := get_first_node_in_group("relic_choice")
	check("choosing pauses the game", screen != null and paused)
	screen._pick(1)
	await process_frame
	check("the pick is added and the game resumes", bag.has("candle") and not paused)
	check("random rolls never repeat or include off relics", _roll_ok())
	clear()
	main.queue_free()
	await wait_physics(5)

	# 9. Lowlands: the relic sites and chests
	var run: Node3D = load("res://scenes/lowlands.tscn").instantiate()
	root.add_child(run)
	await wait_physics(10)
	var sites := get_nodes_in_group("relic_sites")
	var kinds := []
	for s in sites:
		kinds.append(s.kind)
	check("the Lowlands has a reliquary, a trial shrine and the sword", kinds.has("reliquary") and kinds.has("trial") and kinds.has("sword"), str(kinds))
	var lbag: Node = run.get_node("Player/Relics")
	var chest = get_first_node_in_group("chests")
	chest.interact()
	await process_frame
	check("a chest gives a Worn relic", lbag.relics.size() == 1 and DB.info(lbag.relics.keys()[0])["rarity"] == DB.WORN)
	for s in sites:
		if s.kind == "reliquary":
			s.interact()
	await process_frame
	var choice := get_first_node_in_group("relic_choice")
	check("the reliquary offers 3 relics", choice != null and choice.ids.size() == 3)
	if choice:
		choice._pick(0)
	await process_frame
	check("...and the pick is kept (or tempers the chest's relic)", lbag.relics.values().reduce(func(acc, v): return acc + v, 0) == 2)
	for s in sites:
		if s.kind == "sword":
			s.interact()
			check("the sword won't move before 100 kills", not lbag.has("sword"))
			lbag.kills_this_era = 100
			s.interact()
			check("...and comes out after", lbag.has("sword"))

	for r in results:
		print(r)
	print("RESULT: %d failures out of %d checks" % [failures, results.size()])
	quit(1 if failures > 0 else 0)


func _roll_ok() -> bool:
	for i in 50:
		var got: Array = DB.roll([DB.WORN, DB.GILDED, DB.HALLOWED, DB.CURSED], 6)
		var seen := {}
		for id in got:
			if seen.has(id) or DB.ALL[id].get("off", false) or DB.ALL[id].get("event", false):
				return false
			seen[id] = true
	return true
