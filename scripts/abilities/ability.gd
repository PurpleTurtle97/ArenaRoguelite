extends Node
## Base class for a character ability (Magnetize, Tether, Kunai...).
## Start cooldowns with start_cooldown() so relics see every use.
##
## Add an ability to a character by giving it a node with a script that extends this
## (extends "res://scripts/abilities/ability.gd"). The HUD finds every ability on the
## player (group "abilities") and draws a box for it, ordered by hud_order, so a new
## ability or a new character's kit needs no HUD changes.
##
## Subclasses: set display_name / key_label / cooldown in _init() (or in the scene),
## tick cooldown_left in their own process, and override hud_state() for special
## states (charging, "detonate", ...).

## Shown under the HUD box.
@export var display_name := "ABILITY"
## Shown in the HUD box when ready (the key / button).
@export var key_label := ""
## Left-to-right position in the ability bar.
@export var hud_order := 0
## What it does, shown when you hover it on the pause screen.
@export_multiline var description := ""
## HUD icon (optional; else the HUD looks for assets/ui/icons/ability_<display_name>.png).
@export var icon: Texture2D
## Seconds between uses. (The training ground sets this to 0.)
@export var cooldown := 5.0

## The character's ultimate (R). Relics such as Knight's Banner react to it.
@export var is_ultimate := false

var cooldown_left := 0.0


func _enter_tree() -> void:
	add_to_group("abilities")


## Call when the ability has been used: starts the cooldown and tells the relics (any
## character's abilities should start their cooldown through this, so relics work for all).
func start_cooldown(seconds := -1.0) -> void:
	var cd := cooldown if seconds < 0.0 else seconds
	var bag := get_tree().get_first_node_in_group("relic_bag") if is_inside_tree() else null
	if bag:
		cd *= float(bag.call("on_ability_used", self))
	cooldown_left = cd


func is_ready() -> bool:
	return cooldown_left <= 0.0


## What the HUD box shows: {"text", "caption", "ready"}.
func hud_state() -> Dictionary:
	var ready := cooldown_left <= 0.0
	return {"text": key_label if ready else str(ceili(cooldown_left)), "caption": display_name, "ready": ready}
