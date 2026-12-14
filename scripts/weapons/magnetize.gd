extends "res://scripts/abilities/ability.gd"
## Magnetize, the magneto-ninja's ULTIMATE (R): throw a Magnetize orb (see
## magnetize_orb.gd) toward the crosshair. It opens into a field that drags enemies in
## while blades of magnet energy - and any balls you shoot into it - whirl round the core
## like a blender, shredding everything they pass. Press R again to detonate it.
## The cooldown starts at the throw; the HUD shows it. (Was right click before Dec 2026;
## it took over the ultimate slot from the Lodestar, which is retired.)

signal cast

const Orb = preload("res://scripts/weapons/magnetize_orb.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const THROW_SOUND := preload("res://assets/sounds/magnetize_throw.wav")

# Field tree
@export var radius := 8.0
@export var duration := 7.0
@export var pull_mult := 1.0
@export var detonate_per_ball := 50.0
@export var reflect := false
@export var kill_refund := 0.0
@export var singularity := false
## Control keystone SHREDDER: +2 blades, and blade hits Magnetize.
@export var shredder := false

var active_orb: Node3D

@onready var player: Node3D = get_parent()


func _init() -> void:
	display_name = "MAGNETIZE"
	description = "Your ultimate. Throw an orb that opens into a magnetic field: it drags enemies in while blades of magnet energy - and any balls you shoot into it - whirl round the core like a blender. Press again to detonate; every ball held inside adds to the blast."
	key_label = "R"
	hud_order = 2
	cooldown = 25.0
	is_ultimate = true


func _physics_process(delta: float) -> void:
	cooldown_left = maxf(cooldown_left - delta, 0.0)
	if Input.is_action_just_pressed("ultimate") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		use()


func has_active_orb() -> bool:
	return active_orb != null and is_instance_valid(active_orb) and active_orb.call("is_active")


func held_count() -> int:
	return (active_orb.get("held_balls") as Array).size() if has_active_orb() else 0


## R: detonate the orb that's out, otherwise throw a new one.
func use() -> void:
	if has_active_orb():
		active_orb.call("detonate")
	else:
		throw()


func throw() -> Node3D:
	if not is_ready():
		return null
	start_cooldown()
	var origin: Vector3 = player.call("get_slot_position", 1)
	var target: Vector3 = player.call("get_aim_point")
	player.call("hand", "throw_motion")
	var orb := Orb.new()
	orb.radius = radius
	orb.duration = duration
	orb.pull_mult = pull_mult
	orb.detonate_per_ball = detonate_per_ball
	orb.reflect = reflect
	orb.kill_refund = kill_refund
	orb.singularity = singularity
	orb.shredder = shredder
	orb.ability = self
	player.get_parent().add_child(orb)
	orb.global_position = origin
	orb.launch(target - origin, [player.get_rid()])
	Sfx.play_3d(player, THROW_SOUND, origin, -2.0, 0.03)
	player.call("on_fired", 1)
	active_orb = orb
	cast.emit()
	return orb


## HUD: while the orb is out the box shows how many balls are inside (press again to
## detonate).
func hud_state() -> Dictionary:
	if has_active_orb():
		return {"text": "x%d" % held_count(), "caption": "DETONATE", "ready": true}
	return super()
