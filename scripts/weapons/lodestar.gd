extends "res://scripts/abilities/ability.gd"
## RETIRED (Dec 2026): Magnetize took over the R ultimate and Magnet Kunai the right click.
## Not on the player any more. Safe to delete.
## Lodestar (R, the ultimate). Hold R to charge a huge magnetic ball (up to 1 s), release
## to launch it. It doesn't use your balls: you can fire it any time it's off cooldown,
## and keep shooting while it flies. It rolls through the air fairly slowly, dragging every
## enemy nearby in and along with it and grinding anything it touches. When it hits
## something, reaches the end of its flight, or you press R again, it detonates in a huge
## explosion. A longer charge = bigger ball and bigger boom. Child of the Player.

signal fired

const Ball = preload("res://scripts/weapons/lodestar_ball.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const CHARGE_SOUND := preload("res://assets/sounds/railgun_charge.wav")
const LAUNCH_SOUND := preload("res://assets/sounds/magnetize_throw.wav")

@export var charge_time := 1.0
## Explosion damage at full charge (0.6x with a quick tap).
@export var base_damage := 360.0
## How big the ball is, in "balls' worth" (size and blast radius scale with it).
@export var size := 3
## Control keystone Convergence: the ball merges into your Magnetize orb.
@export var converge := false

var charge := 0.0  # 0..1 while holding R
var charging := false
var active_ball: Node3D
var _from_key := false
var _charge_player: AudioStreamPlayer

@onready var player: Node3D = get_parent()
@onready var gauntlet: Node = player.get_node("Gauntlet")


func _init() -> void:
	display_name = "LODESTAR"
	key_label = "R"
	hud_order = 2
	cooldown = 20.0


## HUD: charge percent while holding, BOOM while the ball is out (R again detonates).
func hud_state() -> Dictionary:
	if charging:
		return {"text": "%d%%" % int(charge * 100.0), "caption": display_name, "ready": cooldown_left <= 0.0}
	if has_active_ball():
		return {"text": "BOOM", "caption": display_name, "ready": true}
	return super()


func _physics_process(delta: float) -> void:
	cooldown_left = maxf(cooldown_left - delta, 0.0)
	if charging:
		charge = minf(charge + delta / charge_time, 1.0)
		player.call("hand", "set_charge", charge)
		player.call("interrupt_sprint", 0.2)
		if _from_key and not Input.is_action_pressed("ultimate"):
			release()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_just_pressed("ultimate"):
		if has_active_ball():
			active_ball.call("detonate")  # R again: blow it up now
		elif start_charge():
			_from_key = true


func has_active_ball() -> bool:
	return active_ball != null and is_instance_valid(active_ball) and not active_ball.get("exploded")


func is_ready() -> bool:
	return cooldown_left <= 0.0 and not has_active_ball()


func start_charge() -> bool:
	if charging or not is_ready():
		return false
	charging = true
	charge = 0.0
	_from_key = false
	player.call("hand", "begin_charge")
	_charge_player = AudioStreamPlayer.new()
	_charge_player.stream = CHARGE_SOUND
	_charge_player.volume_db = -3.0
	add_child(_charge_player)
	_charge_player.play()
	return true


func cancel() -> void:
	if charging:
		player.call("hand", "end_charge")
	charging = false
	charge = 0.0
	if _charge_player:
		_charge_player.queue_free()
		_charge_player = null


## Launch the ball with whatever charge has built up. Returns it (or null).
func release() -> Node3D:
	if not charging:
		return null
	var power := charge
	cancel()
	cooldown_left = cooldown
	var aim: Vector3 = player.call("get_aim_point")
	var camera: Camera3D = player.get("camera")
	var dir := (aim - camera.global_position).normalized()
	var ball := Ball.new()
	ball.balls = size
	ball.power = power
	ball.damage = base_damage * lerpf(0.6, 1.0, power)
	ball.gauntlet = gauntlet
	ball.player = player
	ball.converge = converge
	player.get_parent().add_child(ball)
	# Start it just in front of you, so it doesn't swallow the camera.
	ball.global_position = camera.global_position + dir * (ball.call("radius") + 1.2)
	ball.launch(dir)
	active_ball = ball
	Sfx.play_3d(player, LAUNCH_SOUND, ball.global_position, 4.0, 0.0)
	player.call("on_fired", 1)
	player.call("hand", "release_punch")
	player.call("add_kick", 4.0 + 3.0 * power)
	player.call("fov_punch", 6.0 + 6.0 * power)
	player.call("add_shake", 0.25)
	fired.emit()
	return ball
