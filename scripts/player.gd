extends CharacterBody3D
## The player: movement (walk / sprint / momentum / jump / crouch / slide / wall run),
## input, and the glue between its parts. First-person by default; V switches to an
## over-the-shoulder third-person view. Origin is at the feet. Forward is -Z.
##
## Parts (child nodes):
##  - components/camera_fx.gd: view height, FOV, roll, recoil, shake, camera mode
##  - components/health.gd: damage, regen, respawn
##  - player/slide_legs.gd: first-person legs, sound and dust while sliding
##  - Gauntlet + abilities (scripts/abilities/ability.gd subclasses): the character's kit
##  - Viewmodel / Body: first-person arms and third-person body of the character
## Tuning lives in the exports below (one place per character).

signal health_changed(current: float, maximum: float)
signal damaged(amount: float)
signal died

const Sfx = preload("res://scripts/fx/sfx.gd")
const JUMP_SOUND := preload("res://assets/kenney/sounds/jump_a.ogg")
const LAND_SOUND := preload("res://assets/kenney/sounds/land.ogg")

const L = preload("res://scripts/core/layers.gd")
const PHYS_WORLD := L.PHYS_WORLD
const PHYS_PLAYER := L.PHYS_PLAYER
const PHYS_ENEMY := L.PHYS_ENEMY
const RENDER_BODY := L.RENDER_BODY
const RENDER_VIEWMODEL := L.RENDER_VIEWMODEL

## The look of this character's HUD: scripts/ui/themes/<name>_theme.gd ("neon" futuristic,
## "relic" medieval...). Each era's character can have its own.
@export var hud_theme := "neon"

@export_group("Movement")
@export var walk_speed := 5.8
@export var sprint_speed := 9.0
@export var jump_velocity := 9.5
## Gravity in m/s^2 (real life is 9.8; action games usually use 2-3x for a snappier feel).
@export var gravity := 25.0
## Extra pull while falling, so jumps feel weighty instead of floaty.
@export var fall_multiplier := 1.6
@export var ground_accel := 70.0
@export var air_accel := 18.0
## Momentum: when you're faster than your normal top speed (grapple, slide-jump, a
## fall), the extra speed bleeds off slowly instead of snapping back, and you can steer it.
@export var momentum_decay_ground := 8.0   # m/s lost per second on the ground
@export var momentum_decay_air := 1.5      # ... and in the air
@export var momentum_steer := 5.0          # how quickly you can turn while fast
@export var stop_friction := 30.0          # no input on the ground: stop quickly

@export_group("Crouch & slide")
@export var crouch_speed := 3.5
## Height of the collision capsule while crouching or sliding (standing is 1.8 m).
@export var crouch_height := 1.0
@export var stand_head_height := 1.65
@export var crouch_head_height := 0.95
## Pressing crouch while moving at least this fast (on the ground) starts a slide.
@export var slide_min_speed := 8.0
## Speed at the start of a slide (sprint is 11).
@export var slide_boost_speed := 13.0
## How quickly a slide loses speed (m/s per second).
@export var slide_friction := 9.0
@export var slide_max_time := 1.1
## Camera roll while sliding (degrees).
@export var slide_tilt_degrees := 8.0
## Field of view: normal, sprinting, sliding.
@export var base_fov := 85.0
@export var sprint_fov := 92.0
@export var slide_fov := 98.0

@export_group("Walls")
## In the air, touching a wall while moving along it: you stick and run along it for a
## moment (gravity mostly off), then slowly slide down. Jump to kick off the wall.
@export var wall_run_time := 0.9
## Gravity multiplier while wall-running, and while sliding down afterwards.
@export var wall_run_gravity := 0.12
@export var wall_slide_gravity := 0.4
## Fastest you fall during the wall run (m/s).
@export var wall_run_max_fall := 1.5
## Need at least this much speed along the wall (or be pushing into it) to stick.
@export var wall_run_min_speed := 4.0
@export var wall_jump_up := 9.0
@export var wall_jump_out := 8.5
## Wall jumps allowed before touching the ground again.
@export var wall_jumps_max := 3
## Camera roll while on a wall (degrees).
@export var wall_tilt_degrees := 7.0

@export_group("Health")
@export var max_health := 100.0
@export var regen_per_second := 3.0
@export var regen_delay := 3.0
@export var respawn_invulnerability := 2.0

@export_group("Camera")
@export var mouse_sensitivity := 0.0025
@export var third_person_distance := 3.2
@export var third_person_shoulder := 0.7
@export var start_in_third_person := false

@export_group("World")
@export var interact_reach := 3.5
@export var respawn_below_y := -30.0

var third_person := false
var health := 100.0
var spawn_transform: Transform3D
var _was_on_floor := true
var crouching := false
var sliding := false
var _air_t := 0.0  # time since we last touched the floor
var _slide_time := 0.0
var _slide_dir := Vector3.ZERO
var _stand_height := 1.8
var on_wall := false
var _sprint_block := 0.0  # can't sprint while shooting / charging
var wall_normal := Vector3.ZERO
var _wall_time := 0.0
var _wall_coyote := 0.0
var _wall_jumps_left := 3
var _last_jump_normal := Vector3.ZERO
var _same_wall_lock := 0.0

@onready var head: Node3D = $Head
@onready var camera_arm: SpringArm3D = $Head/CameraArm
@onready var camera: Camera3D = $Head/CameraArm/Camera3D
@onready var viewmodel: Node3D = $Head/CameraArm/Camera3D/Viewmodel
@onready var body_model: Node3D = $Body
@onready var gauntlet: Node = $Gauntlet
@onready var interact_ray: RayCast3D = $Head/InteractRay
@onready var prompt_label: Label = $HUD/Root/Prompt
@onready var collision: CollisionShape3D = $Collision
@onready var tether: Node = get_node_or_null("Tether")
var camera_fx: Node
var health_fx: Node


func _ready() -> void:
	add_to_group("player")
	collision_layer = PHYS_PLAYER
	collision_mask = PHYS_WORLD | PHYS_ENEMY
	health = max_health
	spawn_transform = global_transform
	third_person = start_in_third_person
	collision.shape = collision.shape.duplicate()  # resized when crouching
	_stand_height = (collision.shape as CapsuleShape3D).height
	interact_ray.target_position = Vector3(0, 0, -interact_reach)
	interact_ray.add_exception(self)
	camera_arm.add_excluded_object(get_rid())
	camera_arm.collision_mask = PHYS_WORLD
	camera_fx = preload("res://scripts/player/components/camera_fx.gd").new()
	camera_fx.name = "CameraFx"
	add_child(camera_fx)
	health_fx = preload("res://scripts/player/components/health.gd").new()
	health_fx.name = "Health"
	add_child(health_fx)
	var slide_fx := preload("res://scripts/player/slide_legs.gd").new()
	slide_fx.name = "SlideLegs"
	add_child(slide_fx)  # legs, sound and dust while sliding
	var relics := preload("res://scripts/relics/relic_bag.gd").new()
	relics.name = "Relics"
	add_child(relics)  # relics carried this run (see scripts/relics/)
	gauntlet.slots_changed.connect(_on_slots_changed)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	camera_fx.apply_mode()
	call_deferred("emit_signal", "health_changed", health, max_health)


func _unhandled_input(event: InputEvent) -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and captured:
		var motion := event as InputEventMouseMotion
		rotate_y(-motion.relative.x * mouse_sensitivity)
		head.rotate_x(-motion.relative.y * mouse_sensitivity)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-89.0), deg_to_rad(89.0))
		viewmodel.call("add_look_sway", motion.relative)
	elif event is InputEventMouseButton and event.is_pressed() and not captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE  # (the HUD normally takes Esc: pause screen)
	elif event.is_action_pressed("toggle_camera"):
		third_person = not third_person
		camera_fx.apply_mode()
	elif event.is_action_pressed("interact"):
		var target := _find_interactable()
		if target:
			target.call("interact")


func _physics_process(delta: float) -> void:
	if tether and tether.call("is_pulling"):
		# Lodestone Tether is yanking us: it decides the velocity until it lets go.
		velocity = tether.call("pull_velocity", delta)
		sliding = false
		move_and_slide()
		_was_on_floor = is_on_floor()
		camera_fx.update_view(delta)
		health_fx.tick(delta)
		_update_prompt()
		return
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	_update_wall(delta, direction)

	if not is_on_floor():
		var pull := gravity * (fall_multiplier if velocity.y < 0.0 else 1.0)
		if on_wall and velocity.y < 0.5:
			# Only softens the fall - rising next to a wall is normal, so no super-jumps.
			pull *= wall_run_gravity if _wall_time < wall_run_time else wall_slide_gravity
		velocity.y -= pull * delta
		if on_wall and _wall_time < wall_run_time:
			velocity.y = maxf(velocity.y, -wall_run_max_fall)
		if Input.is_action_just_pressed("jump") and (on_wall or _wall_coyote > 0.0) and _wall_jumps_left > 0:
			_wall_jump(direction)
	elif Input.is_action_just_pressed("jump"):
		velocity.y = jump_velocity
		Sfx.play_3d(self, JUMP_SOUND, global_position, -12.0)
		sliding = false  # slide-jump: keeps the slide's speed
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	_update_crouch(delta, direction, horizontal)
	horizontal = Vector3(velocity.x, 0.0, velocity.z)  # a slide may have just boosted it

	if sliding:
		# Momentum carries you; you can steer a little but not accelerate.
		_slide_dir = _slide_dir.slerp(direction, clampf(delta * 1.5, 0.0, 1.0)).normalized() if direction != Vector3.ZERO else _slide_dir
		var slide_speed := maxf(horizontal.length() - slide_friction * delta, 0.0)
		horizontal = _slide_dir * slide_speed
	else:
		var speed := walk_speed
		if crouching:
			speed = crouch_speed
		elif Input.is_action_pressed("sprint") and _sprint_block <= 0.0:
			speed = sprint_speed
		if on_wall:
			# Run along the wall: keep your speed, steer only along it, hug it lightly.
			var along := horizontal - wall_normal * horizontal.dot(wall_normal)
			var steer := direction - wall_normal * direction.dot(wall_normal)
			var run_speed := maxf(along.length(), sprint_speed if steer.length() > 0.3 else 0.0)
			if steer.length() > 0.1:
				along = along.move_toward(steer.normalized() * run_speed, air_accel * delta)
			horizontal = along - wall_normal * 1.0
		else:
			horizontal = _move_horizontal(horizontal, direction, speed, delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	var falling_speed := -velocity.y
	move_and_slide()

	if is_on_floor() and not _was_on_floor and falling_speed > 6.0:
		Sfx.play_3d(self, LAND_SOUND, global_position, -10.0)
		hand("land", falling_speed)
		add_kick(-minf(falling_speed * 0.12, 2.5))
	_was_on_floor = is_on_floor()

	camera_fx.update_view(delta)
	health_fx.tick(delta)
	if global_position.y < respawn_below_y:
		health_fx.respawn()
	_update_prompt()


## Screen shake (explosions). Amount ~0.3 small, ~1.2 huge; fades out quickly.
func add_shake(amount: float) -> void:
	camera_fx.add_shake(amount)


## Camera recoil: tips the view up by `degrees`, then it springs back.
func add_kick(degrees: float) -> void:
	camera_fx.add_kick(degrees)


## Briefly widens the view (speed / power moments).
func fov_punch(degrees: float) -> void:
	camera_fx.fov_punch(degrees)


## Shooting (and throwing) breaks a sprint for a moment: you drop to a walk,
## and the sprint picks back up by itself if you're still holding the key.
func interrupt_sprint(seconds := 0.45) -> void:
	_sprint_block = maxf(_sprint_block, seconds)


func _process(delta: float) -> void:
	_sprint_block = maxf(_sprint_block - delta, 0.0)


## Sprinting right now (holding sprint, moving, not blocked by shooting / crouching).
func is_sprinting() -> bool:
	return Input.is_action_pressed("sprint") and _sprint_block <= 0.0 and not crouching \
		and Vector2(velocity.x, velocity.z).length() > walk_speed + 0.5


# --- Wall run & wall jump --------------------------------------------------------

func _update_wall(delta: float, direction: Vector3) -> void:
	_same_wall_lock = maxf(_same_wall_lock - delta, 0.0)
	if is_on_floor():
		_wall_jumps_left = wall_jumps_max
		_wall_coyote = 0.0
		_set_on_wall(false)
		return
	var n := _find_wall()
	var can_stick := n != Vector3.ZERO and not sliding
	if can_stick and _same_wall_lock > 0.0 and n.dot(_last_jump_normal) > 0.8:
		can_stick = false  # don't re-grab the wall you just kicked off
	if can_stick and not on_wall:
		var horizontal := Vector3(velocity.x, 0.0, velocity.z)
		var along := (horizontal - n * horizontal.dot(n)).length()
		var pushing := direction.dot(-n) > 0.3
		can_stick = along >= wall_run_min_speed or pushing
	if can_stick and direction.dot(n) > 0.5:
		can_stick = false  # steering away lets go
	if can_stick:
		if not on_wall:
			_wall_time = 0.0
			velocity.y = clampf(velocity.y, -wall_run_max_fall, 3.0)  # catch on to the wall
		wall_normal = n
		_wall_time += delta
		_set_on_wall(true)
	else:
		if on_wall:
			_wall_coyote = 0.15  # a moment to still wall-jump after letting go
		_wall_coyote = maxf(_wall_coyote - delta, 0.0)
		_set_on_wall(false)


func _set_on_wall(value: bool) -> void:
	on_wall = value
	if not value:
		_wall_time = 0.0


## Normal of a wall right next to the player (left, right, ahead or behind), or ZERO.
func _find_wall() -> Vector3:
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3(0, 0.9, 0)
	var reach := (collision.shape as CapsuleShape3D).radius + 0.3
	var best := Vector3.ZERO
	var best_dist := INF
	for dir in [transform.basis.x, -transform.basis.x, -transform.basis.z, transform.basis.z]:
		var d := (dir as Vector3)
		d.y = 0.0
		var query := PhysicsRayQueryParameters3D.create(from, from + d.normalized() * reach, PHYS_WORLD, [get_rid()])
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit.normal
		if absf(normal.y) > 0.35:
			continue  # floors, ramps and ceilings aren't walls
		var dist := from.distance_to(hit.position)
		if dist < best_dist:
			best_dist = dist
			best = Vector3(normal.x, 0.0, normal.z).normalized()
	return best


func _wall_jump(direction: Vector3) -> void:
	var n := wall_normal if on_wall else _last_wall_normal()
	if n == Vector3.ZERO:
		return
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var along := horizontal - n * horizontal.dot(n)
	var steer := direction - n * direction.dot(n)
	var out := along + n * wall_jump_out + steer * 2.0
	velocity = Vector3(out.x, wall_jump_up, out.z)
	_wall_jumps_left -= 1
	_last_jump_normal = n
	_same_wall_lock = 0.35
	_wall_coyote = 0.0
	_set_on_wall(false)
	Sfx.play_3d(self, JUMP_SOUND, global_position, -10.0)


func _last_wall_normal() -> Vector3:
	return wall_normal


## Normal acceleration up to `speed`; above it, keep the momentum: bleed it off slowly
## and let the player steer it (pulling back or letting go on the ground still stops you).
func _move_horizontal(horizontal: Vector3, direction: Vector3, speed: float, delta: float) -> Vector3:
	var grounded := is_on_floor()
	var accel := ground_accel if grounded else air_accel
	var current := horizontal.length()
	if current <= speed + 0.05:
		return horizontal.move_toward(direction * speed, accel * delta)
	var heading := horizontal / current
	if direction == Vector3.ZERO:
		if grounded:
			return horizontal.move_toward(Vector3.ZERO, stop_friction * delta)
		return heading * maxf(current - momentum_decay_air * delta, speed)
	if direction.dot(heading) < -0.3:
		return horizontal.move_toward(direction * speed, accel * delta)  # braking
	var decay := momentum_decay_ground if grounded else momentum_decay_air
	heading = heading.slerp(direction, clampf(momentum_steer * delta, 0.0, 1.0)).normalized()
	return heading * maxf(current - decay * delta, speed)


# --- Crouch & slide -----------------------------------------------------------

func _update_crouch(delta: float, direction: Vector3, horizontal: Vector3) -> void:
	var want_crouch := Input.is_action_pressed("crouch")
	# Slide whenever you're fast enough - sprinting or not (grapple, slide-jump, a fall) -
	# by pressing crouch on the ground, or by landing with crouch held.
	var just_landed := is_on_floor() and _air_t > 0.12
	if is_on_floor():
		_air_t = 0.0
	else:
		_air_t += delta
	var start := Input.is_action_just_pressed("crouch") or (just_landed and want_crouch)
	if start and not sliding and is_on_floor() and horizontal.length() >= slide_min_speed:
		sliding = true
		_slide_time = 0.0
		_slide_dir = horizontal.normalized()
		if direction != Vector3.ZERO and direction.dot(_slide_dir) > 0.3:
			_slide_dir = direction
		var boosted := maxf(horizontal.length(), slide_boost_speed)
		velocity.x = _slide_dir.x * boosted
		velocity.z = _slide_dir.z * boosted
	if sliding:
		_slide_time += delta
		var speed := horizontal.length()
		# Lasts as long as you're still fast; the time limit only applies once you've slowed.
		var timed_out := _slide_time > slide_max_time and speed < slide_boost_speed
		if not want_crouch or timed_out or speed < crouch_speed + 0.5 or not is_on_floor():
			sliding = false
	var low := want_crouch or sliding
	if not low and crouching and not _has_headroom():
		low = true  # stay down under low ceilings
	if low != crouching:
		crouching = low
		var capsule := collision.shape as CapsuleShape3D
		capsule.height = crouch_height if crouching else _stand_height
		collision.position.y = capsule.height * 0.5


func _has_headroom() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var probe := CapsuleShape3D.new()  # the standing capsule, slightly slimmer
	probe.radius = (collision.shape as CapsuleShape3D).radius * 0.9
	probe.height = _stand_height - 0.1
	query.shape = probe
	query.transform = Transform3D(Basis(), global_position + Vector3.UP * (_stand_height * 0.5 + 0.05))
	query.collision_mask = PHYS_WORLD
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


# --- Combat -----------------------------------------------------------------

func take_damage(amount: float, from: Vector3, knockback := 0.0) -> void:
	health_fx.take_damage(amount, from, knockback)


func is_invulnerable() -> bool:
	return health_fx.is_invulnerable()


## After a respawn (health component): reset the kit.
func on_respawned() -> void:
	gauntlet.call("reset_all")


# --- Used by the gauntlet ---------------------------------------------------

## Where ball `slot` sits right now: on the first-person hand or the third-person arm.
func get_slot_position(slot: int) -> Vector3:
	if third_person:
		return body_model.call("get_slot_position", slot)
	return viewmodel.call("get_slot_position", slot)


## The world point under the crosshair (what the balls fly toward).
func get_aim_point() -> Vector3:
	var origin := camera.global_position
	var forward := -camera.global_transform.basis.z
	var exclude: Array[RID] = [get_rid()]
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * 200.0, PHYS_WORLD | PHYS_ENEMY, exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return origin + forward * 200.0
	return hit.position


func get_aim_pitch() -> float:
	return head.rotation.x


func on_fired(_slot: int) -> void:
	interrupt_sprint()
	viewmodel.call("kick")
	body_model.call("aim_pulse")
	add_kick(1.2)


## Plays a hand motion on the first-person arm (throw_motion, yank, begin_charge,
## set_charge, release_punch...). Abilities call this.
func hand(action: String, arg = null) -> void:
	if viewmodel == null or not viewmodel.has_method(action):
		return
	if arg == null:
		viewmodel.call(action)
	else:
		viewmodel.call(action, arg)


func _on_slots_changed(loaded: Array) -> void:
	var on_hand: bool = not gauntlet.get("satellites")  # with Satellites they orbit you instead
	for i in loaded.size():
		viewmodel.call("set_slot_loaded", i, loaded[i] and on_hand)
		body_model.call("set_slot_loaded", i, loaded[i] and on_hand)


# --- Camera & interaction ---------------------------------------------------

func _find_interactable() -> Node:
	if not interact_ray.is_colliding():
		return null
	var node := interact_ray.get_collider() as Node
	while node:
		if node.has_method("interact"):
			return node
		node = node.get_parent()
	return null


func _update_prompt() -> void:
	var target := _find_interactable()
	if target and target.has_method("get_prompt"):
		prompt_label.text = target.call("get_prompt")
	else:
		prompt_label.text = ""
