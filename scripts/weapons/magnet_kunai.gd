extends "res://scripts/abilities/ability.gd"
## Magnet Kunai, the magneto-ninja's secondary (right click / Q).
##  - Right click throws a magnet blade at the crosshair (3 charges). It sticks into the
##    enemy it hits (damage + a Magnetized stack) or into a wall or floor.
##  - With all 3 out, right click again: the blades rip toward their meeting point,
##    dragging the enemies they're stuck in along. When they meet there's a collision
##    blast that grows with every enemy slammed into it.
##  - Then the blades fly home and the charges come back after `cooldown`. Blades left
##    out too long (`linger`) come home on their own.
## Child of the Player.

const Hit = preload("res://scripts/relics/hit.gd")
const Kunai = preload("res://scripts/weapons/kunai.gd")
const Magnetized = preload("res://scripts/weapons/magnetized.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Juice = preload("res://scripts/fx/juice.gd")
const THROW_SOUND := preload("res://assets/sounds/kunai_throw.wav")
const PULL_SOUND := preload("res://assets/sounds/kunai_pull.wav")
const CRASH_SOUND := preload("res://assets/sounds/kunai_crash.wav")
const PURPLE := Color(0.5, 0.15, 1.0)

@export var charges := 3
@export var throw_damage := 30.0
## Collision blast: base damage, plus this for every enemy slammed into the meeting.
@export var crash_damage := 60.0
@export var crash_per_enemy := 45.0
@export var crash_radius := 4.0
## Blades come home by themselves after this long out.
@export var linger := 10.0
## Max time the pull-together lasts before it crashes anyway.
@export var converge_time := 0.9

var thrown: Array[Node3D] = []
var _converging := false
var _converge_t := 0.0
var _linger_t := 0.0

@onready var player: Node3D = get_parent()


func _init() -> void:
	display_name = "KUNAI"
	description = "Throw a magnet blade that sticks into enemies or walls (3 charges). With all three out, press again: the blades rip toward each other, dragging what they're stuck in, and crash together in a blast that grows with every enemy caught."
	key_label = "RMB"
	hud_order = 0
	cooldown = 6.0


func charges_left() -> int:
	return charges - _alive().size() if cooldown_left <= 0.0 else 0


func _alive() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for k in thrown:
		if is_instance_valid(k) and k.call("is_out"):
			out.append(k)
	return out


func _physics_process(delta: float) -> void:
	cooldown_left = maxf(cooldown_left - delta, 0.0)
	if Input.is_action_just_pressed("ability") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		use()
	var alive := _alive()
	if _converging:
		_converge_t += delta
		var stuck := alive.filter(func(k): return k.get("state") == Kunai.State.CONVERGING)
		var met := true
		for k in stuck:
			if k.call("distance_to_meet") > 1.6:
				met = false
		if met or _converge_t >= converge_time or stuck.is_empty():
			_crash(stuck)
	elif not alive.is_empty():
		_linger_t += delta
		if _linger_t >= linger:
			_recall_all()


## Right click: throw while charges remain; with all of them out, pull them together.
func use() -> void:
	if _converging:
		return
	if charges_left() > 0:
		throw()
	elif _alive().size() > 0:
		pull_together()


func throw() -> Node3D:
	if charges_left() <= 0:
		return null
	var origin: Vector3 = player.call("get_slot_position", 1)
	var target: Vector3 = player.call("get_aim_point")
	var k := Kunai.new()
	k.damage = throw_damage
	player.get_parent().add_child(k)
	k.global_position = origin
	k.throw(target - origin, [player.get_rid()], player)
	thrown.append(k)
	_linger_t = 0.0
	player.call("hand", "throw_motion")
	player.call("on_fired", 1)
	Sfx.play_3d(player, THROW_SOUND, origin, -3.0, 0.08)
	return k


## Every stuck blade heads for the meeting point (the middle of all of them).
func pull_together() -> void:
	var stuck := _alive().filter(func(k): return k.call("is_stuck"))
	if stuck.is_empty():
		_recall_all()
		return
	var mid := Vector3.ZERO
	for k in stuck:
		mid += (k as Node3D).global_position
	mid /= float(stuck.size())
	for k in stuck:
		k.call("converge", mid)
		Vfx.arc(player.get_parent(), (k as Node3D).global_position, mid, PURPLE, 0.25, 0.04, 0.3)
	# Blades still in the air are called home.
	for k in _alive():
		if not stuck.has(k) and k.get("state") == Kunai.State.FLYING:
			k.call("start_return")
	_converging = true
	_converge_t = 0.0
	Sfx.play_3d(player, PULL_SOUND, mid, 0.0, 0.05)


func _crash(stuck: Array) -> void:
	_converging = false
	var point := Vector3.ZERO
	for k in stuck:
		point += (k as Node3D).global_position
	point = point / float(stuck.size()) if not stuck.is_empty() else player.global_position
	var slammed := 0
	for k in stuck:
		if k.get("stuck_enemy") != null:
			slammed += 1
	var total := crash_damage + crash_per_enemy * slammed
	for node in get_tree().get_nodes_in_group("enemies"):
		var e := node as Node3D
		if e and is_instance_valid(e) and e.has_method("take_damage"):
			if (e.global_position + Vector3(0, 1.0, 0)).distance_to(point) <= crash_radius:
				Hit.deal(e, total, point, 9.0, Hit.ABILITY)
				Magnetized.add_stack(e)
				if e.has_method("launch_up"):
					e.call("launch_up", 5.0)
	var world := player.get_parent()
	Fx.burst(world, point, PURPLE, 40 + 15 * slammed, 10.0, 0.1, 0.5)
	Fx.burst(world, point, Color(0.85, 0.7, 1.0), 12, 6.0, 0.07, 0.3, false)
	Vfx.dark_puff(world, point, 14 + 4 * slammed, 2.2, 1.0, 5.0)
	Vfx.shockwave(world, point, crash_radius * 1.4, 0.35, 0.04 + 0.01 * slammed)
	Juice.hitstop(player, 0.03 + 0.015 * slammed)
	if player.has_method("add_shake"):
		player.call("add_shake", 0.15 + 0.08 * slammed)
	Sfx.play_3d(player, CRASH_SOUND, point, 1.0 + 1.5 * slammed, 0.05)
	_recall_all()


func _recall_all() -> void:
	for k in thrown:
		if is_instance_valid(k) and k.call("is_out"):
			k.call("start_return")
	thrown.clear()
	_converging = false
	_linger_t = 0.0
	start_cooldown()


## HUD: charges left; with all out, "COLLIDE" (right click pulls them together).
func hud_state() -> Dictionary:
	if cooldown_left > 0.0:
		return super()
	var left := charges_left()
	if left <= 0 and _alive().size() > 0:
		return {"text": "x%d" % _alive().size(), "caption": "COLLIDE", "ready": true}
	return {"text": str(left), "caption": display_name, "ready": left > 0}
