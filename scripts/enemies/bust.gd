extends "res://scripts/enemies/exhibit_enemy.gd"
## Haunted Bust: a marble head on a little plinth that floats off its pedestal. Keeps
## its distance, drifts side to side, and spits slow golden bolts when it can see you
## (its mouth glows just before). Follows you through the rooms when it can't.

const EnemyBolt = preload("res://scripts/enemies/enemy_bolt.gd")
const SPIT_SOUND := preload("res://assets/sounds/bust_spit.wav")

var move_speed := 5.5
var preferred_range := 11.0
var hover_above_player := 2.6
var fire_interval := 2.2
var charge_time := 0.4
var bolt_damage := 7.0
var bolt_speed := 15.0
var sight_range := 26.0
## Busts were too small to hit comfortably; everything is scaled up by this.
const SIZE := 1.6

var _t := 0.0
var _fire_timer := 0.0
var _charging := 0.0
var _strafe := 1.0
var _strafe_timer := 0.0
var _move := Vector3.ZERO
var _mouth_material: StandardMaterial3D
var _head: Node3D


func _init() -> void:
	base_health = 55.0
	xp_value = 9.0
	knockback_scale = 1.0


func _ready() -> void:
	super._ready()
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.42 * SIZE
	shape.shape = sphere
	shape.position.y = 0.42 * SIZE
	add_child(shape)
	_t = randf() * 10.0
	_fire_timer = randf_range(1.0, fire_interval)


func _top_height() -> float:
	return 1.1 * SIZE


func _build_visual() -> void:
	visual.scale = Vector3.ONE * SIZE
	var marble := Style.mat("marble")
	# Small square plinth it floats on
	add_box(visual, Vector3(0.42, 0.22, 0.42), Vector3(0, 0.0, 0), Style.mat("dark_marble"))
	add_box(visual, Vector3(0.46, 0.04, 0.46), Vector3(0, 0.12, 0), Style.mat("gold"))
	_head = add_pivot(visual, Vector3(0, 0.15, 0))
	add_box(_head, Vector3(0.44, 0.16, 0.26), Vector3(0, 0.08, 0), marble)  # shoulders
	add_cylinder(_head, 0.09, 0.11, 0.18, Vector3(0, 0.22, 0), marble)  # neck
	add_sphere(_head, 0.2, Vector3(0, 0.48, 0), marble, Vector3(0.9, 1.15, 1.0))
	add_box(_head, Vector3(0.05, 0.1, 0.07), Vector3(0, 0.46, -0.2), marble)  # nose
	add_box(_head, Vector3(0.24, 0.04, 0.05), Vector3(0, 0.55, -0.17), marble)  # brow
	add_sphere(_head, 0.03, Vector3(-0.07, 0.51, -0.17), eye_material)
	add_sphere(_head, 0.03, Vector3(0.07, 0.51, -0.17), eye_material)
	_mouth_material = StandardMaterial3D.new()
	_mouth_material.albedo_color = Color(0.05, 0.04, 0.03)
	_mouth_material.emission_enabled = true
	_mouth_material.emission = Style.GOLD
	_mouth_material.emission_energy_multiplier = 0.0
	add_box(_head, Vector3(0.1, 0.035, 0.04), Vector3(0, 0.38, -0.18), _mouth_material)
	# Golden laurel wreath
	var wreath := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.17
	torus.outer_radius = 0.22
	wreath.mesh = torus
	wreath.material_override = Style.mat("gold")
	wreath.position = Vector3(0, 0.6, 0)
	wreath.rotation.x = 0.15
	_head.add_child(wreath)
	# Gold dust falling from it
	var dust := CPUParticles3D.new()
	dust.amount = 10
	dust.lifetime = 1.0
	dust.direction = Vector3.DOWN
	dust.spread = 20.0
	dust.initial_velocity_min = 0.3
	dust.initial_velocity_max = 0.8
	dust.gravity = Vector3(0, -1.5, 0)
	dust.scale_amount_min = 0.5
	var dmesh := SphereMesh.new()
	dmesh.radius = 0.02
	dmesh.height = 0.04
	dmesh.material = Style.mat("gold_glow")
	dust.mesh = dmesh
	dust.position.y = -0.1
	visual.add_child(dust)


func _physics_process(delta: float) -> void:
	if not _tick_common(delta):
		return
	_t += delta
	var aim := player.global_position + Vector3(0, 1.3, 0)
	var eye := global_position + Vector3(0, 0.6 * SIZE, 0)
	var to_player := aim - eye
	var flat := Vector3(to_player.x, 0, to_player.z)
	var dist := flat.length()
	var sees := dist < sight_range and has_line_of_sight(eye, aim)

	var desired := Vector3.ZERO
	if sees:
		var dir := flat / maxf(dist, 0.01)
		if dist > preferred_range + 2.0:
			desired += dir * move_speed
		elif dist < preferred_range - 3.0:
			desired -= dir * move_speed
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe = -1.0 if randf() < 0.5 else 1.0
			_strafe_timer = randf_range(1.5, 3.0)
		desired += dir.cross(Vector3.UP) * _strafe * move_speed * 0.5
	else:
		var target := route_to(player.global_position)
		var dir := Vector3(target.x - global_position.x, 0, target.z - global_position.z)
		if dir.length() > 0.1:
			desired = dir.normalized() * move_speed
	# Height: above the player, but below the ceiling of wherever it is.
	var ceiling := 5.0
	if nav and is_instance_valid(nav):
		ceiling = nav.call("room_ceiling", global_position)
	var want_y := minf(player.global_position.y + hover_above_player + sin(_t * 2.0) * 0.3, ceiling - 2.0)
	desired.y = (want_y - global_position.y) * 2.5

	var slow := speed_mult()
	desired.x *= slow
	desired.z *= slow
	_move = _move.lerp(desired, clampf(3.0 * delta, 0.0, 1.0))
	if _launch_y > 0.0:
		_move.y += _launch_y
		_launch_y = 0.0
	velocity = _move + _knockback + _consume_pull()
	move_and_slide()
	face_toward(to_player if sees else desired, delta, 6.0)
	_head.rotation.x = lerpf(_head.rotation.x, clampf(-to_player.y / maxf(dist, 1.0), -0.6, 0.6) if sees else 0.0, delta * 5.0)

	# Shooting: charge (mouth glows), then spit.
	if _charging > 0.0:
		_charging -= delta
		_mouth_material.emission_energy_multiplier = (1.0 - _charging / charge_time) * 8.0
		if _charging <= 0.0:
			_mouth_material.emission_energy_multiplier = 0.0
			if sees:
				_spit(aim)
	else:
		_fire_timer -= delta
		if _fire_timer <= 0.0 and sees:
			_fire_timer = fire_interval * randf_range(0.8, 1.25)
			_charging = charge_time


func _spit(target: Vector3) -> void:
	var mouth := global_position + Vector3(0, 0.55 * SIZE, 0) + forward() * 0.3 * SIZE
	var bolt := EnemyBolt.new()
	bolt.damage = bolt_damage * damage_mult
	bolt.speed = bolt_speed
	bolt.color = Style.GOLD
	get_parent().add_child(bolt)
	bolt.global_position = mouth
	bolt.launch(target - mouth, [get_rid()])
	Sfx.play_3d(self, SPIT_SOUND, mouth, -4.0)
