extends Node
## Player component: everything the camera does on its own - view height (stand /
## crouch), field of view (base / sprint / slide + punches), roll (wall run, slide),
## recoil kick, screen shake, and first / third-person mode. Reads the player's state
## and tuning values (exports on the player). The player forwards add_shake / add_kick /
## fov_punch here, so abilities and effects keep calling the player.

var _shake := 0.0
var _kick := 0.0      # pitch kick (radians), springs back
var _kick_vel := 0.0
var _fov_punch := 0.0

@onready var p: CharacterBody3D = get_parent()


func add_shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func add_kick(degrees: float) -> void:
	_kick_vel += deg_to_rad(degrees) * 22.0


func fov_punch(degrees: float) -> void:
	_fov_punch = maxf(_fov_punch, degrees)


func apply_mode() -> void:
	var third: bool = p.third_person
	p.camera_arm.spring_length = p.third_person_distance if third else 0.0
	p.camera_arm.position.x = p.third_person_shoulder if third else 0.0
	p.camera.set_cull_mask_value(p.RENDER_BODY, third)
	p.camera.set_cull_mask_value(p.RENDER_VIEWMODEL, not third)


func _process(delta: float) -> void:
	# Kick spring (stiff, slightly underdamped). Small fixed steps: stable on slow frames.
	var left := minf(delta, 0.1)
	while left > 0.0:
		var h := minf(left, 1.0 / 120.0)
		left -= h
		_kick_vel += (-_kick * 260.0 - _kick_vel * 22.0) * h
		_kick += _kick_vel * h
	p.camera.rotation.x = _kick
	_fov_punch = move_toward(_fov_punch, 0.0, delta * 30.0)
	if _shake > 0.0:
		_shake = move_toward(_shake, 0.0, delta * 2.2)
		p.camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.18
		p.camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.18
	elif p.camera.h_offset != 0.0 or p.camera.v_offset != 0.0:
		p.camera.h_offset = 0.0
		p.camera.v_offset = 0.0


## Called from the player's physics step (after moving).
func update_view(delta: float) -> void:
	var target: float = p.crouch_head_height if p.crouching else p.stand_head_height
	p.head.position.y = move_toward(p.head.position.y, target, delta * 6.0)
	var fov: float = p.base_fov
	if p.sliding:
		fov = p.slide_fov
	elif p.is_sprinting():
		fov = p.sprint_fov
	p.camera.fov = lerpf(p.camera.fov, fov + _fov_punch, clampf(delta * (16.0 if _fov_punch > 0.0 else 8.0), 0.0, 1.0))
	# Roll: lean away from a wall you're running on; lean into a slide.
	var side: float = p.transform.basis.x.dot(p.wall_normal) if p.on_wall else 0.0
	var roll := deg_to_rad(p.wall_tilt_degrees) * side
	if p.sliding:
		roll = deg_to_rad(p.slide_tilt_degrees)
	p.head.rotation.z = lerpf(p.head.rotation.z, roll, clampf(delta * 10.0, 0.0, 1.0))
