extends "res://scripts/abilities/ability.gd"
## Lodestone Tether (E): the magneto-ninja's movement ability. Fires a magnetic line at
## whatever is under the crosshair and yanks you to it:
##  - a wall, floor or ceiling: you're pulled to the point, then keep your momentum
##    (great for chaining into wall runs);
##  - an enemy: you're pulled up to it and it gets a Magnetized stack;
##  - your own Magnetize orb: you're slung straight through it with extra speed.
## Jump (or E again) lets go early and keeps your speed. Child of the Player.

signal used

const Sfx = preload("res://scripts/fx/sfx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Juice = preload("res://scripts/fx/juice.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Magnetized = preload("res://scripts/weapons/magnetized.gd")
const ZAP_SOUND := preload("res://assets/sounds/magnetize_throw.wav")
const PURPLE := Color(0.62, 0.28, 1.0)

@export var max_range := 40.0
@export var pull_speed := 30.0
## Extra speed when slinging through your own Magnetize orb.
@export var orb_sling_speed := 40.0
@export var max_pull_time := 1.2

var anchor := Vector3.ZERO
var anchor_enemy: Node3D
var through_orb := false
var _pulling := false
var _pull_time := 0.0
var _last_dist := INF
var _stuck := 0
var _line: MeshInstance3D
var _line_mat: StandardMaterial3D

@onready var player: CharacterBody3D = get_parent()



func _init() -> void:
	display_name = "TETHER"
	description = "Fire a magnetic line and get yanked to whatever you hit. Walls and floors keep your momentum for wall runs; enemies pull you in and get Magnetized; your own Magnetize orb slings you through it. Jump or press again to let go early."
	key_label = "E"
	hud_order = 1
	cooldown = 5.0

func _ready() -> void:
	_line = MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.025
	mesh.bottom_radius = 0.025
	mesh.height = 1.0
	mesh.radial_segments = 6
	_line.mesh = mesh
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.albedo_color = Color(0.8, 0.55, 1.0)
	_line.material_override = _line_mat
	_line.top_level = true
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_line.visible = false
	add_child(_line)


func _physics_process(delta: float) -> void:
	cooldown_left = maxf(cooldown_left - delta, 0.0)
	if _pulling and Input.is_action_just_pressed("jump"):
		release()
		player.velocity.y = maxf(player.velocity.y, 7.0)  # hop off the end of the line
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if Input.is_action_just_pressed("tether"):
		if _pulling:
			release()
		else:
			fire()


func is_ready() -> bool:
	return cooldown_left <= 0.0


func is_pulling() -> bool:
	return _pulling


## Shoot the line toward the crosshair. Returns true if it caught something.
func fire() -> bool:
	if not is_ready() or _pulling:
		return false
	var camera: Camera3D = player.get("camera")
	var from := camera.global_position
	var dir := -camera.global_transform.basis.z
	var to := from + dir * max_range
	through_orb = false
	anchor_enemy = null
	# Your own Magnetize orb near the line? Sling through it.
	for orb in player.get_tree().get_nodes_in_group("magnetize_orbs"):
		var o := orb as Node3D
		if o == null or not o.call("is_active"):
			continue
		var t := clampf((o.global_position - from).dot(dir), 0.0, max_range)
		if (from + dir * t).distance_to(o.global_position) < 1.8:
			through_orb = true
			anchor = o.global_position
			break
	if not through_orb:
		var exclude: Array[RID] = [player.get_rid()]
		var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 4, exclude)
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			cooldown_left = minf(0.4, cooldown)  # missed: tiny cooldown so it can't be spammed
			return false
		anchor = hit.position
		var target := hit.collider as Node3D
		if target and target.is_in_group("enemies"):
			anchor_enemy = target
			Magnetized.add_stack(target)
	start_cooldown()
	_pulling = true
	_pull_time = 0.0
	_last_dist = INF
	_stuck = 0
	_line.visible = true
	Sfx.play_3d(player, ZAP_SOUND, player.global_position + Vector3.UP, -2.0, 0.08)
	Fx.burst(player, anchor, PURPLE, 14, 4.0, 0.06, 0.3)
	player.call("on_fired", 1)
	player.call("hand", "yank")
	player.call("fov_punch", 9.0)
	Vfx.arc(player, from + dir * 0.8 + Vector3.DOWN * 0.3, anchor, PURPLE, 0.18, 0.06, 0.4)
	used.emit()
	return true


func release() -> void:
	_pulling = false
	_line.visible = false


## Called by the player each physics frame while pulling: the velocity to move with.
func pull_velocity(delta: float) -> Vector3:
	_pull_time += delta
	if anchor_enemy and is_instance_valid(anchor_enemy):
		anchor = anchor_enemy.global_position + Vector3(0, 1.0, 0)
	var body_center := player.global_position + Vector3(0, 0.9, 0)
	var to := anchor - body_center
	var dist := to.length()
	var stop_at := 2.2 if anchor_enemy else 1.0
	var speed := orb_sling_speed if through_orb else pull_speed
	# Finished: reached it (or passed through the orb), took too long, or got stuck.
	var done := _pull_time > max_pull_time or (dist < stop_at and not through_orb) or (through_orb and dist < 0.8)
	if dist > _last_dist - 0.05:
		_stuck += 1
	else:
		_stuck = 0
	if _stuck > 4:
		done = true
	_last_dist = dist
	var v := to.normalized() * speed
	if done:
		release()
		if anchor_enemy:
			v *= 0.1  # arrive next to the enemy, don't crash into it
		return v
	_update_line(body_center)
	return v


func _update_line(from: Vector3) -> void:
	var hand: Vector3 = player.call("get_slot_position", 1) if player.has_method("get_slot_position") else from
	var mid := (hand + anchor) * 0.5
	var length := hand.distance_to(anchor)
	if length < 0.05:
		return
	_line.global_position = mid
	var up := (anchor - hand).normalized()
	var side := up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
	var fwd := side.cross(up).normalized()
	_line.global_transform.basis = Basis(side, up * length, fwd)
