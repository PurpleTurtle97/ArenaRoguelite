extends Node3D
## RETIRED (Dec 2026): Magnetize took over the R ultimate and Magnet Kunai the right click.
## Not on the player any more. Safe to delete.
const L = preload("res://scripts/core/layers.gd")
## The Lodestar's ball: every fused magnet ball in one huge, slow sphere. While it flies
## it drags enemies within reach in toward it and along with it, grinding the ones it
## touches (and Magnetizing them). On impact - or at the end of its flight, or when you
## press R again - it detonates: a huge blast with a shockwave, a flash and screen shake,
## hurling everything nearby away.

const Fx = preload("res://scripts/fx/fx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Juice = preload("res://scripts/fx/juice.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const Magnetized = preload("res://scripts/weapons/magnetized.gd")
const MagnetBall = preload("res://scripts/weapons/magnet_ball.gd")
const BOOM_SOUND := preload("res://assets/sounds/lodestar_boom.wav")
const HUM_SOUND := preload("res://assets/sounds/magnetize_hum.wav")
const PURPLE := Color(0.62, 0.28, 1.0)

var balls := 3
var power := 1.0  # 0..1 charge
var damage := 360.0
var speed := 16.0
var max_flight := 2.8  # seconds before it detonates on its own
var pull_reach := 10.0
var pull_speed := 20.0
var contact_damage := 20.0
var blast_radius := 9.0
var blast_knockback := 22.0
var gauntlet: Node
var player: Node3D
var slots: Array[int] = []
var exploded := false
## Convergence (Control keystone): merge into a Magnetize orb on contact.
var converge := false
var absorbed := false

var _velocity := Vector3.ZERO
var _time := 0.0
var _touch_timers := {}
var _core: MeshInstance3D
var _shell: MeshInstance3D
var _light: OmniLight3D
var _hum: AudioStreamPlayer3D


func radius() -> float:
	return 1.2 + 0.3 * balls + 0.5 * power


func _ready() -> void:
	add_to_group("lodestar_balls")
	var r := radius()
	blast_radius = 8.0 + 1.5 * balls + 2.0 * power
	_core = MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = r * 0.7
	core_mesh.height = r * 1.4
	_core.mesh = core_mesh
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.08, 0.02, 0.15)
	core_mat.emission_enabled = true
	core_mat.emission = PURPLE
	core_mat.emission_energy_multiplier = 4.0
	_core.material_override = core_mat
	add_child(_core)
	_shell = MeshInstance3D.new()
	var shell_mesh := SphereMesh.new()
	shell_mesh.radius = r
	shell_mesh.height = r * 2.0
	_shell.mesh = shell_mesh
	_shell.material_override = Vfx.energy_mat(PURPLE, 2.0, 0.9)
	# Heat haze around it: the air bends as it passes.
	var haze := MeshInstance3D.new()
	var haze_mesh := SphereMesh.new()
	haze_mesh.radius = r * 1.6
	haze_mesh.height = r * 3.2
	haze.mesh = haze_mesh
	haze.material_override = Vfx.distortion_mat(0.03)
	haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shell.add_child(haze)
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shell)
	# Sparks being sucked in from all around.
	var swirl := CPUParticles3D.new()
	swirl.amount = 90
	swirl.lifetime = 0.6
	swirl.local_coords = true
	swirl.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	swirl.emission_sphere_radius = pull_reach * 0.6
	swirl.gravity = Vector3.ZERO
	swirl.radial_accel_min = -40.0
	swirl.radial_accel_max = -25.0
	swirl.tangential_accel_min = 10.0
	swirl.tangential_accel_max = 18.0
	swirl.mesh = Vfx._quad("spark", true, 0.35)
	swirl.color = Color(0.85, 0.6, 1.0)
	add_child(swirl)
	_light = OmniLight3D.new()
	_light.light_color = PURPLE
	_light.light_energy = 4.0
	_light.omni_range = pull_reach * 1.5
	add_child(_light)
	_hum = AudioStreamPlayer3D.new()
	_hum.stream = HUM_SOUND
	_hum.volume_db = 2.0
	_hum.unit_size = 14.0
	_hum.pitch_scale = 0.7
	add_child(_hum)
	_hum.play()


func launch(direction: Vector3) -> void:
	_velocity = direction.normalized() * speed


func _physics_process(delta: float) -> void:
	if exploded or absorbed:
		return
	if converge and _try_merge():
		return
	_time += delta
	_core.rotation += Vector3(1.3, 2.1, 0.7) * delta
	var pulse := 1.0 + sin(_time * 14.0) * 0.05
	_shell.scale = Vector3.ONE * pulse

	# Drag enemies in toward the ball and along with it; grind the ones touching it.
	var center := global_position
	var r := radius()
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy):
			continue
		var body := enemy.global_position + Vector3(0, 1.0, 0)
		var to := center - body
		var d := to.length()
		if d > pull_reach:
			continue
		if enemy.has_method("apply_pull"):
			var inward := to.normalized() * pull_speed * (0.4 + 0.6 * (1.0 - d / pull_reach))
			# Once caught right next to the ball they get carried along with it.
			var carry := _velocity * 0.9 if d < r + 2.5 else Vector3.ZERO
			enemy.call("apply_pull", inward + carry)
		if d < r + 1.0 and enemy.has_method("take_damage"):
			var id := enemy.get_instance_id()
			_touch_timers[id] = _touch_timers.get(id, 0.0) - delta
			if _touch_timers[id] <= 0.0:
				_touch_timers[id] = 0.35
				enemy.call("take_damage", contact_damage, center, 0.0)
				Magnetized.add_stack(enemy)

	# Move; blow up on hitting the world.
	var step := _velocity * delta
	if _hits_world(center, step, r * 0.8):
		detonate()
		return
	global_position = center + step
	if _time >= max_flight:
		detonate()


func _hits_world(from: Vector3, motion: Vector3, r: float) -> bool:
	var params := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = r
	params.shape = sphere
	params.transform = Transform3D(Basis(), from)
	params.motion = motion
	params.collision_mask = L.PHYS_WORLD
	var res := get_world_3d().direct_space_state.cast_motion(params)
	return res.size() >= 2 and res[1] < 1.0


## Convergence: fly into one of your Magnetize orbs and merge with it.
func _try_merge() -> bool:
	for node in get_tree().get_nodes_in_group("magnetize_orbs"):
		var orb := node as Node3D
		if orb == null or not is_instance_valid(orb) or orb.get("state") != 1 or orb.get("empowered") or orb.get("is_echo"):
			continue
		var reach: float = float(orb.get("radius")) * 0.5 + radius()
		if global_position.distance_to(orb.global_position) <= reach:
			absorbed = true
			_core.visible = false
			_shell.visible = false
			_light.visible = false
			if _hum:
				_hum.stop()
			for c in get_children():
				if c is CPUParticles3D:
					(c as CPUParticles3D).emitting = false
			global_position = orb.global_position
			orb.call("empower", self)
			# R now detonates the merged orb.
			if player and is_instance_valid(player):
				player.get_node("Lodestar").set("active_ball", orb)
				player.call("add_shake", 0.4)
			return true
	return false


## Called by an empowered orb when it bursts: the big explosion (visuals, sound,
## shake) at the orb's size, then the balls fly home. The orb deals the damage.
func mega_pop(center: Vector3, size: float) -> void:
	exploded = true
	global_position = center
	blast_radius = size
	Sfx.play_3d(self, BOOM_SOUND, center, 10.0, 0.0)
	_light.visible = true
	_explosion_visuals(center)
	if player and is_instance_valid(player):
		player.call("add_shake", clampf(1.5 - player.global_position.distance_to(center) / 40.0, 0.4, 1.5))
	_send_balls_home(center)
	get_tree().create_timer(1.6).timeout.connect(queue_free)


## The big one.
func detonate() -> void:
	if exploded:
		return
	exploded = true
	var center := global_position
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or not enemy.has_method("take_damage"):
			continue
		var d := (enemy.global_position + Vector3(0, 1.0, 0)).distance_to(center)
		if d <= blast_radius:
			var falloff := 1.0 - 0.5 * clampf(d / blast_radius, 0.0, 1.0)  # full damage at the centre, half at the edge
			enemy.call("take_damage", damage * falloff, center, blast_knockback * falloff)
			if enemy.has_method("launch_up"):
				enemy.call("launch_up", 11.0 * falloff)  # thrown into the air
			Magnetized.add_stack(enemy)
	if _hum:
		_hum.stop()
	_core.visible = false
	_shell.visible = false
	for c in get_children():
		if c is CPUParticles3D:
			(c as CPUParticles3D).emitting = false
	Sfx.play_3d(self, BOOM_SOUND, center, 8.0, 0.0)
	_explosion_visuals(center)
	if player and is_instance_valid(player):
		var dist := player.global_position.distance_to(center)
		player.call("add_shake", clampf(1.2 - dist / 40.0, 0.3, 1.2))
	_send_balls_home(center)
	get_tree().create_timer(1.6).timeout.connect(queue_free)


func _explosion_visuals(center: Vector3) -> void:
	# Expanding glowing blast sphere.
	var blast := MeshInstance3D.new()
	var bmesh := SphereMesh.new()
	bmesh.radius = 1.0
	bmesh.height = 2.0
	blast.mesh = bmesh
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bmat.albedo_color = Color(0.75, 0.45, 1.0, 0.6)
	blast.material_override = bmat
	blast.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blast.scale = Vector3.ONE * radius()
	add_child(blast)
	var tw := blast.create_tween().set_parallel(true)
	tw.tween_property(blast, "scale", Vector3.ONE * blast_radius, 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(bmat, "albedo_color:a", 0.0, 0.9).set_delay(0.2)
	# Shockwave ring along the ground.
	var ring := MeshInstance3D.new()
	var tmesh := TorusMesh.new()
	tmesh.inner_radius = 0.85
	tmesh.outer_radius = 1.0
	tmesh.rings = 48
	ring.mesh = tmesh
	var rmat := bmat.duplicate() as StandardMaterial3D
	rmat.albedo_color = Color(0.95, 0.8, 1.0, 0.9)
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	var ground := PhysicsRayQueryParameters3D.create(center, center + Vector3.DOWN * 12.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ground)
	ring.global_position = (hit.position as Vector3) + Vector3(0, 0.15, 0) if not hit.is_empty() else center
	ring.scale = Vector3(1, 0.3, 1)
	var tw2 := ring.create_tween().set_parallel(true)
	tw2.tween_property(ring, "scale", Vector3(blast_radius * 1.8, 0.3, blast_radius * 1.8), 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw2.tween_property(rmat, "albedo_color:a", 0.0, 0.9)
	# A flash of light that lights up the whole area.
	_light.light_energy = 20.0
	_light.omni_range = blast_radius * 3.0
	_light.create_tween().tween_property(_light, "light_energy", 0.0, 1.2)
	# Lots of sparks and dust.
	Fx.burst(self, center, PURPLE, 220, 28.0, 0.2, 1.3)
	Fx.burst(self, center, Color(0.95, 0.85, 1.0), 90, 18.0, 0.12, 0.8)
	Fx.burst(self, center + Vector3.DOWN, Color(0.6, 0.58, 0.6), 80, 12.0, 0.3, 1.6, false)
	# Stylized-realism layers: air shock, a scorched crater, rubble, rolling smoke, lightning.
	Vfx.shockwave(self, center, blast_radius * 1.4, 0.55, 0.09)
	if not hit.is_empty():
		Vfx.scorch(self, hit.position, blast_radius * 0.7)
		Vfx.debris(self, hit.position + Vector3.UP * 0.3, Color(0.55, 0.52, 0.55), 26, 14.0, 0.3, 1.6)
	Vfx.smoke(self, center, Color(0.35, 0.3, 0.4), 16, blast_radius * 0.5, 2.2, 5.0)
	for i in 10:
		var d := Vector3(randf_range(-1, 1), randf_range(-0.2, 1), randf_range(-1, 1)).normalized()
		Vfx.arc(self, center, center + d * blast_radius * randf_range(0.5, 1.0), PURPLE, 0.22, 0.09, blast_radius * 0.06)
	Juice.hitstop(self, 0.09)
	Juice.flash(self, Color(0.85, 0.7, 1.0), 0.35, 0.3)
	Juice.fringe(self, 0.045, 0.5)


func _send_balls_home(center: Vector3) -> void:
	if not is_instance_valid(gauntlet):
		return
	for i in slots.size():
		var ball := MagnetBall.new()
		ball.return_max_speed = 80.0
		get_parent().add_child(ball)
		var a := i * TAU / maxf(slots.size(), 1.0)
		ball.global_position = center + Vector3(cos(a), 0.5, sin(a)) * 0.8
		ball.launch(gauntlet, slots[i], Vector3(cos(a), 1.0, sin(a)), [])
		ball.call("_start_return")
		gauntlet.get("balls")[slots[i]] = ball
