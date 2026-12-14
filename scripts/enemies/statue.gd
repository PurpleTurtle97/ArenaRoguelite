extends "res://scripts/enemies/exhibit_enemy.gd"
## Living Statue: a marble hoplite that stepped off its plinth. Slow and tough, it
## hunts you through the rooms. Up close it raises its sword (eyes and cracks flare,
## a gold circle marks where it will land) and slams down - move out of the circle.

const WINDUP_SOUND := preload("res://assets/sounds/statue_windup.wav")
const SLAM_SOUND := preload("res://assets/sounds/statue_slam.wav")

enum State { CHASE, WINDUP, RECOVER }

var move_speed := 4.2
var gravity := 25.0
var attack_range := 2.6
var windup_time := 0.8
var recover_time := 0.9
var slam_reach := 1.7
var slam_radius := 2.4
var slam_damage := 22.0

var state := State.CHASE
var _state_time := 0.0
var _walk := 0.0
var _stuck_time := 0.0
var _sidestep := Vector3.ZERO
var _sidestep_time := 0.0
var _slam_center := Vector3.ZERO
var _body: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _arm_sword: Node3D
var _arm_shield: Node3D
var _telegraph: MeshInstance3D
var _telegraph_mat: StandardMaterial3D


func _init() -> void:
	base_health = 140.0
	xp_value = 14.0
	knockback_scale = 0.25
	pull_scale = 0.6


func _ready() -> void:
	super._ready()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 2.4
	shape.shape = capsule
	shape.position.y = 1.2
	add_child(shape)
	move_speed *= 1.0 + 0.04 * (level - 1)
	_walk = randf() * TAU


func _top_height() -> float:
	return 2.6


func _build_visual() -> void:
	var marble := Style.mat("marble")
	var gold := Style.mat("gold")
	_body = add_pivot(visual, Vector3(0, 1.15, 0))
	# Legs
	_leg_l = add_pivot(_body, Vector3(-0.17, 0, 0))
	_leg_r = add_pivot(_body, Vector3(0.17, 0, 0))
	for leg in [_leg_l, _leg_r]:
		add_cylinder(leg, 0.13, 0.09, 1.05, Vector3(0, -0.52, 0), marble)
		add_box(leg, Vector3(0.18, 0.1, 0.34), Vector3(0, -1.1, -0.06), marble)
		add_box(leg, Vector3(0.2, 0.3, 0.05), Vector3(0, -0.75, -0.1), gold)  # greave
	# Kilt, torso, chest plate, gold cracks
	add_cylinder(_body, 0.3, 0.38, 0.36, Vector3(0, 0.0, 0), marble)
	add_box(_body, Vector3(0.62, 0.75, 0.36), Vector3(0, 0.5, 0), marble)
	add_box(_body, Vector3(0.68, 0.36, 0.42), Vector3(0, 0.72, 0), marble)
	add_box(_body, Vector3(0.03, 0.5, 0.02), Vector3(0.1, 0.55, -0.22), eye_material).rotation.z = 0.4
	add_box(_body, Vector3(0.03, 0.3, 0.02), Vector3(-0.15, 0.35, -0.2), eye_material).rotation.z = -0.6
	# Head with a crested helmet and a glowing eye slit
	add_cylinder(_body, 0.09, 0.11, 0.2, Vector3(0, 0.98, 0), marble)
	add_sphere(_body, 0.21, Vector3(0, 1.17, 0), marble, Vector3(1.0, 1.1, 1.05))
	add_box(_body, Vector3(0.07, 0.28, 0.55), Vector3(0, 1.42, 0.02), gold)
	add_box(_body, Vector3(0.24, 0.045, 0.03), Vector3(0, 1.17, -0.215), eye_material)
	# Sword arm (right, +X) and shield arm (left)
	_arm_sword = add_pivot(_body, Vector3(0.42, 0.85, 0))
	add_sphere(_arm_sword, 0.14, Vector3.ZERO, marble)
	add_cylinder(_arm_sword, 0.09, 0.075, 0.9, Vector3(0, -0.45, 0), marble)
	add_sphere(_arm_sword, 0.09, Vector3(0, -0.92, 0), marble)
	add_box(_arm_sword, Vector3(0.3, 0.05, 0.08), Vector3(0, -1.0, 0), gold)  # cross-guard
	add_box(_arm_sword, Vector3(0.11, 1.1, 0.03), Vector3(0, -1.58, 0), marble)  # blade
	_arm_shield = add_pivot(_body, Vector3(-0.42, 0.85, 0))
	add_sphere(_arm_shield, 0.14, Vector3.ZERO, marble)
	add_cylinder(_arm_shield, 0.09, 0.075, 0.85, Vector3(0, -0.42, 0), marble)
	var shield := add_cylinder(_arm_shield, 0.45, 0.45, 0.07, Vector3(-0.05, -0.55, -0.2), marble)
	shield.rotation.x = PI * 0.5
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.48
	rim.mesh = torus
	rim.material_override = gold
	rim.rotation.x = PI * 0.5
	rim.position = Vector3(-0.05, -0.55, -0.24)
	_arm_shield.add_child(rim)
	_arm_shield.rotation.x = 0.9
	# Where the slam will land
	_telegraph = MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = slam_radius
	disc.bottom_radius = slam_radius
	disc.height = 0.02
	_telegraph.mesh = disc
	_telegraph_mat = StandardMaterial3D.new()
	_telegraph_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_mat.albedo_color = Color(1.0, 0.75, 0.3, 0.0)
	_telegraph.material_override = _telegraph_mat
	_telegraph.top_level = true
	_telegraph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph.visible = false
	add_child(_telegraph)


func _physics_process(delta: float) -> void:
	if not _tick_common(delta):
		return
	if _launch_y > 0.0:
		velocity.y = _launch_y * 0.7  # heavy: doesn't fly as high
		_launch_y = 0.0
	elif not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = -1.0
	_state_time += delta
	var to_player := player.global_position - global_position
	var flat := Vector3(to_player.x, 0, to_player.z)
	var horizontal := Vector3.ZERO

	match state:
		State.CHASE:
			var target := route_to(player.global_position)
			var dir := Vector3(target.x - global_position.x, 0, target.z - global_position.z)
			if dir.length() > 0.1:
				dir = dir.normalized()
			if _sidestep_time > 0.0:
				_sidestep_time -= delta
				dir = (dir + _sidestep).normalized()
			horizontal = dir * move_speed * speed_mult()
			face_toward(dir, delta, 6.0)
			_animate_walk(delta, 1.0)
			if flat.length() < attack_range and absf(to_player.y) < 2.0:
				_start_windup()
		State.WINDUP:
			face_toward(flat, delta, 3.0)
			var k := clampf(_state_time / windup_time, 0.0, 1.0)
			_arm_sword.rotation.x = lerpf(0.35, 2.8, ease(k, 0.5))
			_body.rotation.x = lerpf(0.0, -0.18, k)
			eye_material.emission_energy_multiplier = lerpf(2.5, 9.0, k)
			_slam_center = global_position + forward() * slam_reach
			_telegraph.global_position = Vector3(_slam_center.x, global_position.y + 0.05, _slam_center.z)
			_telegraph_mat.albedo_color.a = 0.15 + 0.35 * k
			_animate_walk(delta, 0.0)
			if _state_time >= windup_time:
				_slam()
		State.RECOVER:
			var k := clampf(_state_time / 0.12, 0.0, 1.0)
			_arm_sword.rotation.x = lerpf(2.8, 0.9, k)
			_body.rotation.x = lerpf(-0.18, 0.2, k) if _state_time < 0.3 else lerpf(_body.rotation.x, 0.0, delta * 5.0)
			eye_material.emission_energy_multiplier = lerpf(eye_material.emission_energy_multiplier, 2.5, delta * 4.0)
			_telegraph_mat.albedo_color.a = maxf(_telegraph_mat.albedo_color.a - delta * 3.0, 0.0)
			if _state_time >= recover_time:
				_telegraph.visible = false
				state = State.CHASE
				_state_time = 0.0

	var pulled := _consume_pull()
	velocity.x = horizontal.x + _knockback.x + pulled.x
	velocity.z = horizontal.z + _knockback.z + pulled.z
	var before := global_position
	move_and_slide()
	# Unstick: if trying to walk but barely moving, sidestep for a moment.
	if state == State.CHASE and horizontal.length() > 1.0:
		var moved := Vector2(global_position.x - before.x, global_position.z - before.z).length() / maxf(delta, 0.001)
		_stuck_time = _stuck_time + delta if moved < 0.6 else 0.0
		if _stuck_time > 0.6:
			_stuck_time = 0.0
			_sidestep = horizontal.normalized().cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
			_sidestep_time = 0.8


func _animate_walk(delta: float, amount: float) -> void:
	_walk += delta * move_speed * 1.7 * amount
	var swing := sin(_walk) * 0.55 * amount
	_leg_l.rotation.x = lerpf(_leg_l.rotation.x, swing, clampf(delta * 10.0, 0.0, 1.0))
	_leg_r.rotation.x = lerpf(_leg_r.rotation.x, -swing, clampf(delta * 10.0, 0.0, 1.0))
	if state == State.CHASE:
		_arm_sword.rotation.x = lerpf(_arm_sword.rotation.x, 0.35 + swing * 0.3, clampf(delta * 8.0, 0.0, 1.0))
	visual.position.y = absf(cos(_walk)) * 0.06 * amount


func _start_windup() -> void:
	state = State.WINDUP
	_state_time = 0.0
	_telegraph.visible = true
	Sfx.play_3d(self, WINDUP_SOUND, global_position, -2.0)


func _slam() -> void:
	state = State.RECOVER
	_state_time = 0.0
	_telegraph_mat.albedo_color.a = 0.7
	Sfx.play_3d(self, SLAM_SOUND, _slam_center, 2.0)
	Fx.burst(self, _slam_center + Vector3(0, 0.2, 0), Color(0.8, 0.78, 0.74), 30, 7.0, 0.16, 0.6, false)
	Fx.burst(self, _slam_center + Vector3(0, 0.2, 0), Style.GOLD, 20, 5.0, 0.08, 0.4)
	var p := player.global_position
	var flat_dist := Vector2(p.x - _slam_center.x, p.z - _slam_center.z).length()
	if flat_dist < slam_radius + 0.3 and absf(p.y - global_position.y) < 1.6 and player.has_method("take_damage"):
		player.call("take_damage", slam_damage * damage_mult, _slam_center, 10.0)
