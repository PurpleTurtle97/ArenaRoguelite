extends Node3D
## One run through the Collector's Labyrinth: 5 floors. Each floor is freshly generated;
## find the keys to unseal the vault, open chests for items, and step through the vault
## to the next floor. Dying starts a new run from floor 1 (items are lost).

const Generator = preload("res://scripts/dungeon/gallery_generator.gd")
const Items = preload("res://scripts/dungeon/items.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const UNSEAL_SOUND := preload("res://assets/sounds/vault_unlock.wav")

const FLOOR_NAMES := ["The Marble Hall", "The Sculpture Court", "The Hall of Heroes", "The Rotunda", "The Inner Vault"]

@export var floors := 5
@export var keys_per_floor := 2
@export var chests_per_floor := 2
## 0 = a new random layout every time; any other number always gives the same layouts.
@export var run_seed := 0

var floor_number := 1
var keys_found := 0
var items: Array[Dictionary] = []
var level: Node3D
var finished := false
var _base_stats := {}
var _seed_rng := RandomNumberGenerator.new()

@onready var player: CharacterBody3D = $Player
@onready var gauntlet: Node = $Player/Gauntlet
@onready var director: Node = $Director
@onready var hud: Control = $RunHUD/Root


func _ready() -> void:
	for stat in ["walk_speed", "sprint_speed", "crouch_speed", "max_health", "regen_per_second"]:
		_base_stats["player:" + stat] = player.get(stat)
	for stat in ["ball_damage", "return_damage", "ball_speed"]:
		_base_stats["gauntlet:" + stat] = gauntlet.get(stat)
	player.died.connect(_on_player_died)
	start_run()


func _unhandled_input(event: InputEvent) -> void:
	if finished and event.is_action_pressed("interact"):
		start_run()


func start_run() -> void:
	finished = false
	if run_seed != 0:
		_seed_rng.seed = run_seed
	else:
		_seed_rng.randomize()
	for key in _base_stats:
		var parts: PackedStringArray = (key as String).split(":")
		var target: Node = player if parts[0] == "player" else gauntlet
		target.set(parts[1], _base_stats[key])
	player.set("health", player.get("max_health"))
	player.emit_signal("health_changed", player.get("health"), player.get("max_health"))
	items.clear()
	hud.call("set_items", items)
	player.get_node("Progression").call("reset")
	floor_number = 1
	director.set("run_time", 0.0)
	director.set("enabled", true)
	start_floor()


func start_floor() -> void:
	if level:
		level.queue_free()
	level = Generator.new()
	level.name = "Floor%d" % floor_number
	add_child(level)
	level.call("generate", _seed_rng.randi(), 9 + floor_number, keys_per_floor, chests_per_floor)
	keys_found = 0
	for key in level.get("keys"):
		key.collected.connect(_on_key_collected)
	for chest in level.get("chests"):
		chest.opened.connect(_on_chest_opened)
	var vault: Node = level.get("vault")
	vault.call("set_key_count", 0, keys_per_floor)
	vault.entered.connect(_on_vault_entered)

	var start: Transform3D = level.call("start_transform")
	player.global_transform = start
	player.set("spawn_transform", start)
	player.velocity = Vector3.ZERO
	player.get_node("Head").rotation.x = 0.0
	for orb in get_tree().get_nodes_in_group("magnetize_orbs"):
		orb.queue_free()
	gauntlet.call("reset_all")
	director.call("start_floor", level, floor_number)
	hud.call("set_floor", floor_number, floors)
	hud.call("set_keys", 0, keys_per_floor)
	hud.call("banner", "FLOOR %d" % floor_number, FLOOR_NAMES[(floor_number - 1) % FLOOR_NAMES.size()])


func _on_key_collected(_key: Node3D) -> void:
	keys_found += 1
	level.get("vault").call("set_key_count", keys_found, keys_per_floor)
	hud.call("set_keys", keys_found, keys_per_floor)
	if keys_found >= keys_per_floor:
		Sfx.play_3d(player, UNSEAL_SOUND, player.global_position + Vector3.UP, 0.0, 0.0)
		hud.call("toast", "The vault is unsealed", "Find the Curator's Vault")
	else:
		hud.call("toast", "Curator's Key  %d / %d" % [keys_found, keys_per_floor], "")


func _on_chest_opened(_chest: Node3D) -> void:
	var item := Items.random_item()
	Items.apply(item, player, gauntlet)
	items.append(item)
	hud.call("set_items", items)
	hud.call("toast", item["name"], item["desc"], item["color"])


func _on_vault_entered() -> void:
	if finished:
		return
	if floor_number >= floors:
		_win()
		return
	floor_number += 1
	call_deferred("start_floor")


func _win() -> void:
	finished = true
	director.set("enabled", false)
	for e in get_tree().get_nodes_in_group("enemies"):
		e.queue_free()
	var t: float = director.get("run_time")
	hud.call("banner", "THE COLLECTION IS YOURS", "All %d floors cleared in %d:%02d   -   press F for a new run" % [floors, int(t) / 60, int(t) % 60], 9999.0)


func _on_player_died() -> void:
	call_deferred("_restart_after_death")


func _restart_after_death() -> void:
	start_run()
	hud.call("banner", "ADDED TO THE COLLECTION", "A new run begins", 3.0)
