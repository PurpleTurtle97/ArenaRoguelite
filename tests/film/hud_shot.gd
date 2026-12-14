## Stills of the HUD: relics, damage trail, barrier, a cooldown, and the Tab list.
## OUT=/dir xvfb-run godot --path . --resolution 1600x900 --script res://tests/film/hud_shot.gd
extends SceneTree

var out := OS.get_environment("OUT")


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	_run.call_deferred()


func shot(name: String) -> void:
	await frames(2)
	root.get_viewport().get_texture().get_image().save_jpg(out + "/" + name + ".jpg", 0.92)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var main: Node = load("res://scenes/training.tscn").instantiate()
	root.add_child(main)
	await frames(30)
	var player: Node = main.get_node("Player")
	main.get_node("Enemies").set("enabled", false)
	var bag: Node = player.get_node("Relics")
	for id in ["whetstone", "candle", "candle", "falcon", "mail", "drowned_bell", "crown", "sword", "black_death"]:
		bag.call("add", id, false)
	await frames(60)
	player.get_node("Health").set("_invulnerable", 0.0)
	player.call("take_damage", 38.0, player.global_position)
	bag.set("barrier", 18.0)
	player.get_node("Kunai").set("cooldown", 6.0)
	player.get_node("Kunai").call("start_cooldown")
	player.get_node("Tether").set("cooldown", 5.0)
	await frames(8)
	await shot("hud")
	Input.action_press("show_build")
	await frames(4)
	await shot("hud_tab")
	Input.action_release("show_build")
	player.call("take_damage", 45.0, player.global_position)
	await frames(10)
	await shot("hud_low")
	var hud: Control = player.get_node("HUD/Root")
	hud.set_paused(true)
	var slot: Control = hud.w["ability_bar"].get_child(2)
	Input.warp_mouse(slot.get_global_rect().get_center())
	slot.mouse_entered.emit()
	await frames(6)
	await shot("hud_pause")
	quit()
