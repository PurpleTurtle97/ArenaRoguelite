extends Node3D
## Magnetize (the R ultimate): a magnetic orb thrown by the player. It flies to where
## you aim and sticks there - or to the enemy it hits, following it around. Then for a
## few seconds it is a BLENDER:
##  - enemies inside are dragged in and spun round the centre, taking damage over time,
##  - blades of magnet energy whirl round the core at speed, shredding whatever they
##    pass (each enemy is hit every blade_hit_gap seconds at most),
##  - enemy bolts that come near are sucked in and swallowed (each one adds to the burst),
##  - magnet balls you shoot into it are magnetized: they curve into the centre, and on
##    arrival hit everything in the field for normal ball damage (a small pulse, which
##    also yanks enemies inward). Then they join the blades, whirling with them.
## R again (recast) to detonate: a big burst that grows with every ball held
## inside and every bolt swallowed, then the balls fly back to you. If you don't recast,
## it bursts the same way on its own when time runs out. Held balls can't be recalled.

const Hit = preload("res://scripts/relics/hit.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Juice = preload("res://scripts/fx/juice.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const HUM_SOUND := preload("res://assets/sounds/magnetize_hum.wav")
const BURST_SOUND := preload("res://assets/sounds/magnetize_burst.wav")
const PULSE_SOUND := preload("res://assets/sounds/magnet_impact.wav")
const PURPLE := Color(0.5, 0.15, 1.0)
const Magnetized = preload("res://scripts/weapons/magnetized.gd")

enum State { FLYING, FIELD, DONE }

const SHELL_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
uniform vec4 color : source_color;
uniform float strength = 1.0;
// A dark bubble with a violet rim: it dims what's inside the field a little.
void fragment() {
	float edge = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(edge, 3.0);
	ALBEDO = mix(vec3(0.015, 0.0, 0.035), color.rgb * 2.5, rim);
	ALPHA = clamp((0.16 + rim * 0.75) * strength, 0.0, 1.0);
}
"""

var speed := 34.0
var max_range := 35.0
var radius := 6.0
var duration := 6.0
var pull_speed := 12.0
var damage_per_second := 18.0
var burst_damage := 120.0
## Extra burst damage per swallowed enemy bolt, and per magnet ball shot through it.
var charge_per_bolt := 15.0
## Extra burst damage for each ball held inside.
var detonate_per_ball := 50.0
## Inward yank when a ball arrives and pulses.
var pulse_knockback := 5.0
# Field tree (set by magnetize.gd when thrown)
var pull_mult := 1.0
var reflect := false
var reflect_damage := 20.0
var kill_refund := 0.0
var singularity := false
var is_echo := false
var ability: Node  # the Magnetize ability that threw this (for cooldown refunds)
var bolts_swallowed := 0
var _inside := {}

# --- Blender -------------------------------------------------------------------------
## Blades of its own (balls you shoot in join them).
var blade_count := 4
## Blades whirl on two rings: an outer one at this share of the field radius...
var blade_ring := 0.45
## ...and an inner one at this share (every other blade).
var blade_ring_inner := 0.13
## Spin speed, radians per second (about two turns a second: a blur, not a carousel).
var spin_speed := 12.0
var blade_damage := 14.0
## How close a blade has to pass to hit, and how often one enemy can be hit.
var blade_reach := 1.6
var blade_hit_gap := 0.18
## Share of the pull that goes sideways, so enemies get spun round the core.
var swirl := 0.7
## Control keystone SHREDDER: +2 blades, and every blade hit adds a Magnetized stack.
var shredder := false
var _blades: Array[Node3D] = []
var _blade_angle := 0.0
var _blade_cd := {}

var state := State.FLYING
var charge := 0.0
var anchor: Node3D  # enemy it stuck to, if any
var _anchor_offset := Vector3.ZERO
var _velocity := Vector3.ZERO
var _travelled := 0.0
var _time := 0.0
var _exclude: Array[RID] = []
var held_balls: Array[Node3D] = []
var _captured := {}
var _core: MeshInstance3D
var _shell: MeshInstance3D
var _shell_mat: ShaderMaterial
var _core_mat: ShaderMaterial
var _light: OmniLight3D
var _swirl: CPUParticles3D
var _hum: AudioStreamPlayer3D


func _ready() -> void:
	add_to_group("magnetize_orbs")
	# A little black hole: dark-matter core, a thin violet halo, space bending round it.
	_core_mat = Vfx.void_mat(PURPLE, 5.0, 1.0)
	_core = MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.35
	core_mesh.height = 0.7
	_core.mesh = core_mesh
	_core.material_override = _core_mat
	_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_core)
	var aura := MeshInstance3D.new()
	var aura_mesh := SphereMesh.new()
	aura_mesh.radius = 0.6
	aura_mesh.height = 1.2
	aura.mesh = aura_mesh
	aura.material_override = Vfx.energy_mat(PURPLE, 1.5, 1.5)
	aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core.add_child(aura)
	var lens := MeshInstance3D.new()
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 1.2
	lens_mesh.height = 2.4
	lens.mesh = lens_mesh
	lens.material_override = Vfx.distortion_mat(0.07)
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core.add_child(lens)
	_light = OmniLight3D.new()
	_light.light_color = PURPLE
	_light.light_energy = 2.0
	_light.omni_range = 5.0
	add_child(_light)


func launch(direction: Vector3, exclude: Array) -> void:
	_velocity = direction.normalized() * speed
	_exclude.assign(exclude)


func _physics_process(delta: float) -> void:
	match state:
		State.FLYING:
			_fly(delta)
		State.FIELD:
			_field(delta)


func _fly(delta: float) -> void:
	var from := global_position
	var step := _velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, from + step, 1 | 4, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var target := hit.collider as Node3D
		if target and target.is_in_group("enemies"):
			anchor = target
			_anchor_offset = Vector3(0, 1.0, 0)
			global_position = target.global_position + _anchor_offset
		else:
			# Stop just off the surface; if it hit the floor, hang a little above it.
			var p: Vector3 = hit.position + (hit.normal as Vector3) * 1.0
			if (hit.normal as Vector3).y > 0.7:
				p.y = hit.position.y + 1.3
			global_position = p
		_open_field()
		return
	global_position = from + step
	_travelled += step.length()
	if _travelled >= max_range:
		_open_field()


func _open_field() -> void:
	state = State.FIELD
	_time = 0.0
	# Translucent sphere showing the field's reach.
	_shell = MeshInstance3D.new()
	var shell_mesh := SphereMesh.new()
	shell_mesh.radius = radius
	shell_mesh.height = radius * 2.0
	shell_mesh.radial_segments = 32
	shell_mesh.rings = 16
	_shell.mesh = shell_mesh
	# Glowing edge, clear middle (so it doesn't tint your whole view when you're inside).
	var shader := Shader.new()
	shader.code = SHELL_SHADER
	_shell_mat = ShaderMaterial.new()
	_shell_mat.shader = shader
	_shell_mat.set_shader_parameter("color", PURPLE)
	_shell_mat.set_shader_parameter("strength", 1.0)
	_shell.material_override = _shell_mat
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shell.scale = Vector3.ONE * 0.1
	add_child(_shell)
	create_tween().tween_property(_shell, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Sparks streaming inward.
	_swirl = CPUParticles3D.new()
	_swirl.amount = 70
	_swirl.lifetime = 0.9
	_swirl.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	_swirl.emission_sphere_radius = radius * 0.9
	_swirl.gravity = Vector3.ZERO
	_swirl.radial_accel_min = -16.0
	_swirl.radial_accel_max = -10.0
	_swirl.tangential_accel_min = 4.0
	_swirl.tangential_accel_max = 8.0
	var spark := SphereMesh.new()
	spark.radius = 0.05
	spark.height = 0.1
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(0.6, 0.3, 1.0)
	spark.material = spark_mat
	_swirl.mesh = spark
	add_child(_swirl)
	# Dark wisps spiralling in with the sparks.
	var wisps := Vfx.dark_trail(1.3, 40, 1.0)
	wisps.local_coords = true
	wisps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	wisps.emission_sphere_radius = radius * 0.85
	wisps.gravity = Vector3.ZERO
	wisps.radial_accel_min = -9.0
	wisps.radial_accel_max = -6.0
	wisps.tangential_accel_min = 5.0
	wisps.tangential_accel_max = 9.0
	add_child(wisps)
	_light.omni_range = radius * 1.3
	_light.light_energy = 3.0
	if shredder:
		blade_count += 2
	for i in blade_count:
		_blades.append(_make_blade())
	_hum = AudioStreamPlayer3D.new()
	_hum.stream = HUM_SOUND
	_hum.unit_size = 10.0
	_hum.volume_db = -4.0
	add_child(_hum)
	_hum.play()


func _field(delta: float) -> void:
	_time += delta
	if anchor:
		if is_instance_valid(anchor):
			global_position = anchor.global_position + _anchor_offset
		else:
			anchor = null
	var center := global_position
	var pulse := 1.0 + sin(_time * 10.0) * 0.06
	_core.scale = Vector3.ONE * (1.0 + charge / 120.0) * pulse
	_spin_blades(delta)
	_core_mat.set_shader_parameter("rim_strength", 5.0 + charge / 10.0)
	_shell.rotation.y += delta * 1.5

	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy):
			continue
		var body_center := enemy.global_position + Vector3(0, 1.0, 0)
		var to_center := center - body_center
		var dist := to_center.length()
		if dist > radius:
			continue
		_inside[enemy.get_instance_id()] = enemy
		if dist > 1.0 and enemy.has_method("apply_pull") and enemy != anchor:
			var strength := pull_speed * pull_mult * (0.5 + 0.5 * dist / radius)
			strength *= 1.0 + Magnetized.orb_pull_per_stack * Magnetized.stacks_of(enemy)
			var flat := Vector3(to_center.x, to_center.y * 0.5, to_center.z)
			var around := Vector3.UP.cross(Vector3(to_center.x, 0.0, to_center.z)).normalized()
			enemy.call("apply_pull", (flat.normalized() + around * swirl).normalized() * strength)
		if enemy.has_method("take_damage"):
			_tick_damage(enemy, delta)

	for node in get_tree().get_nodes_in_group("enemy_bolts"):
		var bolt := node as Node3D
		var d := bolt.global_position.distance_to(center)
		if d < 0.7:
			charge += charge_per_bolt
			bolts_swallowed += 1
			Fx.burst(self, bolt.global_position, PURPLE, 8, 3.0, 0.06, 0.25, false)
			bolt.queue_free()
		elif d < radius + 1.5:
			bolt.call("pull_toward", center, 90.0, delta)

	# Magnetize balls shot into the field (only ones flying out, so balls coming home
	# to you aren't stolen while you stand inside it).
	for node in get_tree().get_nodes_in_group("magnet_balls"):
		var ball := node as Node3D
		var id := ball.get_instance_id()
		if _captured.has(id) or ball.get("state") != 0:
			continue
		if ball.global_position.distance_to(center) < radius:
			_captured[id] = true
			ball.call("capture", self)

	# Kill refund: enemies that were inside and are now gone (killed) cut the cooldown.
	if kill_refund > 0.0 and ability and is_instance_valid(ability):
		for id in _inside.keys():
			var e = _inside[id]
			if not is_instance_valid(e) or (e.has_method("is_dead") and e.call("is_dead")):
				_inside.erase(id)
				ability.set("cooldown_left", maxf(float(ability.get("cooldown_left")) - kill_refund, 0.0))

	if _time >= duration:
		_burst(false)


## A magnetized ball reached the core: hit everything in the field for normal ball
## damage, yank them inward a little, and keep the ball circling the core.
func on_ball_arrived(ball: Node3D) -> void:
	held_balls.append(ball)
	var center := global_position
	var amount: float = ball.get("damage")
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy and is_instance_valid(enemy) and enemy.has_method("take_damage"):
			var pos := enemy.global_position + Vector3(0, 1.0, 0)
			if pos.distance_to(center) <= radius:
				var behind := pos + (pos - center)  # push source on the far side = pulls inward
				Hit.deal(enemy, amount, behind, pulse_knockback, Hit.ULTIMATE)
	Fx.burst(self, center, PURPLE, 26, 7.0, 0.07, 0.35)
	Sfx.play_3d(self, PULSE_SOUND, center, 0.0, 0.05)
	if _shell:
		_shell.scale = Vector3.ONE * 1.12
		create_tween().tween_property(_shell, "scale", Vector3.ONE, 0.25)


func forget_ball(ball: Node3D) -> void:
	held_balls.erase(ball)


## Recast: detonate now, with a bonus for every ball held inside.
func detonate() -> void:
	if state == State.FLYING:
		_open_field()
	if state == State.FIELD:
		_burst(true)


func is_active() -> bool:
	return state != State.DONE


func _release_balls() -> void:
	for ball in held_balls.duplicate():
		if is_instance_valid(ball):
			ball.call("release")
	held_balls.clear()
	for node in get_tree().get_nodes_in_group("magnet_balls"):
		if node.get("orb") == self:
			node.call("release")


func _exit_tree() -> void:
	_release_balls()


## Damage over time, applied in small steps so numbers don't spam every frame.
var _dot_timer := {}
func _tick_damage(enemy: Node3D, delta: float) -> void:
	var id := enemy.get_instance_id()
	_dot_timer[id] = _dot_timer.get(id, 0.0) + delta
	if _dot_timer[id] >= 0.5:
		_dot_timer[id] -= 0.5
		Hit.deal(enemy, damage_per_second * 0.5, global_position, 0.0, Hit.ULTIMATE)


func _burst(recast: bool) -> void:
	state = State.DONE
	var center := global_position
	var held := held_balls.filter(func(b): return is_instance_valid(b)).size()
	var total := burst_damage + charge + detonate_per_ball * held
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy and is_instance_valid(enemy) and enemy.has_method("take_damage"):
			if (enemy.global_position + Vector3(0, 1.0, 0)).distance_to(center) <= radius + 0.5:
				Hit.deal(enemy, total, center, 14.0, Hit.ULTIMATE)
				if enemy.has_method("launch_up"):
					enemy.call("launch_up", 6.0)
	for blade in _blades:
		if is_instance_valid(blade):
			Fx.burst(self, blade.global_position, PURPLE, 8, 8.0, 0.06, 0.3, false)
			blade.queue_free()
	_blades.clear()
	Fx.burst(self, center, PURPLE, 70, 12.0, 0.12, 0.7)
	Fx.burst(self, center, Color(0.8, 0.65, 1.0), 24, 6.0, 0.08, 0.4, false)
	Vfx.dark_puff(self, center, 26, radius * 0.6, 1.3, radius * 0.9)
	Vfx.shockwave(self, center, radius * 1.3, 0.4, 0.05 + 0.01 * held)
	Vfx.glow(self, center, PURPLE, radius * 1.2, 0.3)
	_arc_burst(center, 6 + 2 * held)
	if recast:
		Juice.hitstop(self, 0.04 + 0.015 * held)
		Juice.fringe(self, 0.02 + 0.01 * held, 0.3)
	Sfx.play_3d(self, BURST_SOUND, center, 2.0 + (2.0 * held if recast else 0.0), 0.03)
	_release_balls()
	if reflect and bolts_swallowed > 0:
		_reflect_bolts(center)
	if singularity and not is_echo:
		_spawn_echo(center)
	if _hum:
		_hum.stop()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_shell, "scale", _shell.scale * 1.25, 0.2)
	tw.tween_property(_shell_mat, "shader_parameter/strength", 0.0, 0.2)
	tw.tween_property(_core, "scale", Vector3.ZERO, 0.15)
	tw.tween_property(_light, "light_energy", 0.0, 0.3)
	tw.chain().tween_callback(queue_free)


## Reflection (Field tree): every swallowed bolt is fired back at the nearest enemies.
## Lightning crackling out from the centre to random points of the field.
func _arc_burst(center: Vector3, count: int) -> void:
	for i in count:
		var dir := Vector3(randf_range(-1, 1), randf_range(-0.4, 1), randf_range(-1, 1)).normalized()
		Vfx.arc(self, center, center + dir * radius * randf_range(0.6, 1.0), PURPLE, 0.15, 0.05, radius * 0.08)


func _reflect_bolts(center: Vector3) -> void:
	var targets: Array = []
	for node in get_tree().get_nodes_in_group("enemies"):
		var e := node as Node3D
		if e and is_instance_valid(e) and not (e.has_method("is_dead") and e.call("is_dead")) \
				and e.global_position.distance_to(center) < 25.0:
			targets.append(e)
	if targets.is_empty():
		return
	targets.sort_custom(func(a, b): return a.global_position.distance_to(center) < b.global_position.distance_to(center))
	for i in bolts_swallowed:
		var e: Node3D = targets[i % targets.size()]
		if not is_instance_valid(e):
			continue
		Hit.deal(e, reflect_damage, center, 3.0, Hit.ULTIMATE)
		Fx.burst(self, e.global_position + Vector3(0, 1.0, 0), Color(1.0, 0.75, 0.35), 10, 4.0, 0.06, 0.3)


## Singularity (Field keystone): the burst leaves a smaller orb behind that drags in
## whatever survived, then bursts too.
func _spawn_echo(center: Vector3) -> void:
	var echo = load("res://scripts/weapons/magnetize_orb.gd").new()
	echo.is_echo = true
	echo.radius = radius * 0.6
	echo.duration = 3.0
	echo.burst_damage = burst_damage * 0.6
	echo.pull_speed = pull_speed * 1.2
	echo.pull_mult = pull_mult
	echo.detonate_per_ball = 0.0
	get_parent().add_child(echo)
	echo.global_position = center
	echo.call("_open_field")


## Total blades whirling: its own plus the balls held inside.
func blade_total() -> int:
	return _blades.size() + held_balls.size()


## Where blade number `index` (of `total`) is right now. Blades share one fast spin,
## spaced evenly, alternating between the outer and inner ring and weaving up and down,
## so the field reads as one whirling blender. Held balls use this too.
func blade_point(index: int, total: int) -> Vector3:
	var n := maxi(total, 1)
	var a := _blade_angle + TAU * float(index) / float(n)
	var ring := radius * (blade_ring if index % 2 == 0 else blade_ring_inner)
	var weave := sin(a * 2.0 + float(index)) * 0.25 * ring
	return global_position + Vector3(cos(a) * ring, weave, sin(a) * ring)


func _make_blade() -> Node3D:
	# A long energy edge, turned along its path each frame (so it reads as a blade
	# sweeping round, not a dot).
	var blade := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.14
	mesh.height = 1.1
	blade.mesh = mesh
	blade.material_override = Vfx.void_mat(PURPLE, 5.0, 1.5)
	blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blade.add_child(Vfx.dark_trail(0.6, 40, 0.4))
	var trail := CPUParticles3D.new()
	trail.amount = 48
	trail.lifetime = 0.25
	trail.local_coords = false
	trail.gravity = Vector3.ZERO
	trail.initial_velocity_min = 0.0
	trail.initial_velocity_max = 0.2
	trail.scale_amount_min = 0.6
	trail.scale_amount_max = 1.0
	var dot := SphereMesh.new()
	dot.radius = 0.06
	dot.height = 0.12
	var dot_mat := StandardMaterial3D.new()
	dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_mat.albedo_color = Color(0.6, 0.28, 1.0)
	dot.material = dot_mat
	trail.mesh = dot
	blade.add_child(trail)
	add_child(blade)
	blade.global_position = global_position
	return blade


## Spin the blades and shred what they pass (held balls count as blades too).
func _spin_blades(delta: float) -> void:
	_blade_angle += spin_speed * delta
	var total := blade_total()
	var points: Array[Vector3] = []
	for i in _blades.size():
		var p := blade_point(i, total)
		var ahead := blade_point(i, total) - global_position
		var tangent := Vector3.UP.cross(Vector3(ahead.x, 0.0, ahead.z)).normalized()
		_blades[i].global_position = p
		if tangent.length() > 0.5:
			_blades[i].look_at(p + tangent, Vector3.UP)
			_blades[i].rotate_object_local(Vector3.RIGHT, PI * 0.5)  # capsule's long axis is Y
		points.append(p)
	for b in held_balls:
		if is_instance_valid(b):
			points.append(b.global_position)
	for id in _blade_cd.keys():
		_blade_cd[id] -= delta
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or not enemy.has_method("take_damage"):
			continue
		var id := enemy.get_instance_id()
		if _blade_cd.get(id, 0.0) > 0.0:
			continue
		var body := enemy.global_position + Vector3(0, 1.0, 0)
		for p in points:
			if body.distance_to(p) <= blade_reach:
				Hit.deal(enemy, blade_damage, p, 1.5, Hit.ULTIMATE)
				if shredder:
					Magnetized.add_stack(enemy)
				_blade_cd[id] = blade_hit_gap
				Fx.burst(self, body, PURPLE, 4, 4.0, 0.05, 0.2, false)
				break
