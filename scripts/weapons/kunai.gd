extends Node3D
## One Magnet Kunai (thrown by magnet_kunai.gd). It flies fast and sticks into what it
## hits: an enemy (damage + a Magnetized stack, then it rides along with the enemy) or a
## wall/floor. When the ability recasts, every stuck kunai is called to a meeting point:
## kunai in walls fly there on their own, kunai in enemies drag their enemy there with
## them. Afterwards (or when it times out) the kunai flies home and is gone.

const Hit = preload("res://scripts/relics/hit.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Magnetized = preload("res://scripts/weapons/magnetized.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const STICK_SOUND := preload("res://assets/sounds/kunai_stick.wav")
const PURPLE := Color(0.5, 0.15, 1.0)

enum State { FLYING, STUCK, CONVERGING, RETURNING, DONE }

var speed := 70.0
var max_range := 45.0
var damage := 30.0
## How fast a converging kunai (and the enemy it drags) travels to the meeting point.
var pull_speed := 26.0

var state := State.FLYING
var stuck_enemy: Node3D
var meet_point := Vector3.ZERO
var home: Node3D  # the player, to fly back to
var _offset := Vector3.ZERO
var _velocity := Vector3.ZERO
var _travelled := 0.0
var _exclude: Array[RID] = []
var _mesh: MeshInstance3D
var _trail: CPUParticles3D


func _ready() -> void:
	add_to_group("kunai")
	# A big flat double-edged blade, pointing along -Z: black "dark matter" body with a
	# violet edge (darksaber look), a wrapped grip and a ring pommel.
	_mesh = MeshInstance3D.new()
	var blade := CylinderMesh.new()
	blade.top_radius = 0.0
	blade.bottom_radius = 0.17
	blade.height = 1.05
	blade.radial_segments = 4
	_mesh.mesh = blade
	_mesh.rotation.x = -PI * 0.5
	_mesh.scale = Vector3(1.0, 1.0, 0.4)  # flatten the diamond into a blade
	_mesh.material_override = Vfx.void_mat(PURPLE, 4.0, 1.2)
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	var grip := MeshInstance3D.new()
	var grip_mesh := CylinderMesh.new()
	grip_mesh.top_radius = 0.045
	grip_mesh.bottom_radius = 0.05
	grip_mesh.height = 0.36
	grip.mesh = grip_mesh
	grip.position = Vector3(0, 0, 0.7)
	grip.rotation.x = -PI * 0.5
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.04, 0.06)
	dark.metallic = 0.7
	dark.roughness = 0.45
	grip.material_override = dark
	add_child(grip)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.06
	torus.outer_radius = 0.12
	ring.mesh = torus
	ring.position = Vector3(0, 0, 0.94)
	ring.rotation.x = PI * 0.5
	ring.material_override = Vfx.energy_mat(PURPLE, 2.5, 1.0)
	add_child(ring)
	var light := OmniLight3D.new()
	light.light_color = PURPLE
	light.light_energy = 1.2
	light.omni_range = 3.0
	add_child(light)
	# A soft violet halo so a stuck kunai is easy to spot across the arena.
	var halo := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9)
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hm.albedo_texture = Vfx.tex("glow")
	hm.albedo_color = Color(0.55, 0.2, 1.0, 0.8)
	hm.disable_receive_shadows = true
	quad.material = hm
	halo.mesh = quad
	halo.position = Vector3(0, 0, 0.1)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)
	# Trail: dark wisps, with a thin violet streak through them.
	_trail = Vfx.dark_trail(0.45, 28, 0.4)
	_trail.emitting = false  # starts a couple of metres out, not in your face
	add_child(_trail)
	var streak := CPUParticles3D.new()
	streak.amount = 24
	streak.lifetime = 0.18
	streak.local_coords = false
	streak.gravity = Vector3.ZERO
	streak.initial_velocity_max = 0.2
	var dot := SphereMesh.new()
	dot.radius = 0.035
	dot.height = 0.07
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.62, 0.3, 1.0)
	dot.material = m
	streak.mesh = dot
	_trail.add_child(streak)


func throw(direction: Vector3, exclude: Array, owner_node: Node3D) -> void:
	_velocity = direction.normalized() * speed
	_exclude.assign(exclude)
	home = owner_node
	_face(_velocity)


func is_stuck() -> bool:
	return state == State.STUCK


func is_out() -> bool:
	return state == State.FLYING or state == State.STUCK or state == State.CONVERGING


func _face(dir: Vector3) -> void:
	if dir.length() > 0.01:
		look_at(global_position + dir, Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.RIGHT)


func _physics_process(delta: float) -> void:
	match state:
		State.FLYING:
			_fly(delta)
		State.STUCK:
			_ride()
		State.CONVERGING:
			_converge(delta)
		State.RETURNING:
			_return(delta)


func _fly(delta: float) -> void:
	var from := global_position
	var step := _velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, from + step, 1 | 4, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var target := hit.collider as Node3D
		# Only the tip goes in: the blade and handle stick out where you can see them.
		global_position = hit.position - _velocity.normalized() * 0.42
		if target and target.is_in_group("enemies"):
			stuck_enemy = target
			_offset = global_position - target.global_position
			if target.has_method("take_damage"):
				Hit.deal(target, damage, from, 1.0, Hit.ABILITY)
			Magnetized.add_stack(target)
		state = State.STUCK
		_trail.emitting = false
		Fx.burst(self, global_position, PURPLE, 10, 4.0, 0.05, 0.25, false)
		Vfx.dark_puff(self, global_position, 5, 0.9, 0.6, 1.5)
		Sfx.play_3d(self, STICK_SOUND, global_position, -2.0, 0.08)
		return
	global_position = from + step
	_travelled += step.length()
	if not _trail.emitting and _travelled > 2.5:
		_trail.emitting = true
	if _travelled >= max_range:
		start_return()


## Stuck in an enemy: ride along with it. If it dies, drop to the ground and stay.
func _ride() -> void:
	if stuck_enemy:
		if is_instance_valid(stuck_enemy) and not (stuck_enemy.has_method("is_dead") and stuck_enemy.call("is_dead")):
			global_position = stuck_enemy.global_position + _offset
		else:
			stuck_enemy = null


## Recast: head for the meeting point. A kunai in an enemy drags the enemy there.
func converge(point: Vector3) -> void:
	if state != State.STUCK:
		return
	meet_point = point
	state = State.CONVERGING
	_trail.emitting = true


func _converge(delta: float) -> void:
	if stuck_enemy and is_instance_valid(stuck_enemy) and not (stuck_enemy.has_method("is_dead") and stuck_enemy.call("is_dead")):
		var body := stuck_enemy.global_position + _offset
		var to := meet_point - body
		if stuck_enemy.has_method("apply_pull"):
			stuck_enemy.call("apply_pull", to.normalized() * pull_speed * clampf(to.length() / 1.5, 0.3, 1.0))
		global_position = body
		_face(to)
	else:
		stuck_enemy = null
		var to := meet_point - global_position
		var step := minf(to.length(), pull_speed * 1.6 * delta)
		if to.length() > 0.01:
			global_position += to.normalized() * step
			_face(to)


func distance_to_meet() -> float:
	return global_position.distance_to(meet_point)


func start_return() -> void:
	stuck_enemy = null
	state = State.RETURNING
	_trail.emitting = true


func _return(delta: float) -> void:
	if home == null or not is_instance_valid(home):
		queue_free()
		return
	var target := home.global_position + Vector3(0, 1.3, 0)
	var to := target - global_position
	if to.length() < 1.0:
		state = State.DONE
		queue_free()
		return
	_velocity = _velocity.move_toward(to.normalized() * 45.0, 160.0 * delta)
	global_position += _velocity * delta
	_face(_velocity)
