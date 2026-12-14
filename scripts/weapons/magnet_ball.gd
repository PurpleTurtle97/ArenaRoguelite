extends Node3D
## One magnet ball in flight. It flies out fast, and when it hits something (or reaches
## max range, or is recalled) it curves back to its slot on the gauntlet, damaging
## enemies it passes through on the way back. Created by gauntlet.gd.

const Hit = preload("res://scripts/relics/hit.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Juice = preload("res://scripts/fx/juice.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Parts = preload("res://scripts/player/parts.gd")
const IMPACT_SOUND := preload("res://assets/sounds/magnet_impact.wav")
const Magnetized = preload("res://scripts/weapons/magnetized.gd")

## CAPTURED: being dragged into a Magnetize orb. HELD: circling inside the orb.
enum State { OUTGOING, RETURNING, CAPTURED, HELD }

const MASK_WORLD_AND_ENEMIES := 1 | 4
const MASK_ENEMIES := 4
const RADIUS := 0.13
## How close a ball has to pass to an enemy to count as a hit (more forgiving than the
## visible ball, so near-misses on small or moving targets still connect).
const HIT_RADIUS := 0.35

# Tuned by the gauntlet when it fires.
var speed := 55.0
var max_range := 22.5
var damage := 25.0
var return_damage := 12.0
var knockback := 6.0
var return_accel := 140.0
var return_max_speed := 70.0
var steer := 110.0
## Barrage tree: enemies a ball passes straight through, and extra enemies it bounces to.
var pierce := 0
var ricochet := 0

var state := State.OUTGOING
var slot := 0
var gauntlet: Node
var velocity := Vector3.ZERO
var _travelled := 0.0
var _return_time := 0.0
var _exclude: Array[RID] = []
var _already_hit: Array[RID] = []
var orb: Node3D  # the Magnetize orb holding this ball, if any
var _orbit_angle := 0.0
# Visuals hide while the ball is right next to the camera (leaving the hand, arriving
# back), so it doesn't fill the screen and cover the arm.
const NEAR_CAMERA := 1.3
var _visuals: Array[Node3D] = []
var _trail: CPUParticles3D
var _light: OmniLight3D


func _ready() -> void:
	add_to_group("magnet_balls")
	var mesh := Parts.sphere(self, RADIUS * 0.7, Vector3.ZERO, Parts.ball())
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visuals.append(mesh)
	var shell := MeshInstance3D.new()
	var shell_mesh := SphereMesh.new()
	shell_mesh.radius = RADIUS * 1.25
	shell_mesh.height = RADIUS * 2.5
	shell.mesh = shell_mesh
	shell.material_override = Vfx.energy_mat(Parts.PURPLE, 1.8, 1.2)
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shell)
	_visuals.append(shell)

	var light := OmniLight3D.new()
	light.light_color = Parts.PURPLE
	light.light_energy = 1.5
	light.omni_range = 3.0
	add_child(light)
	_light = light

	var trail := CPUParticles3D.new()
	trail.amount = 40
	trail.lifetime = 0.3
	trail.local_coords = false
	trail.gravity = Vector3.ZERO
	trail.spread = 180.0
	trail.initial_velocity_max = 0.3
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(1, 0))
	trail.scale_amount_curve = shrink
	# Soft glowing smear behind the ball (textured billboards, fading purple).
	trail.mesh = Vfx._quad("glow", true, RADIUS * 3.2)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.65, 0.35, 1.0, 0.8))
	ramp.set_color(1, Color(0.3, 0.05, 0.7, 0.0))
	trail.color_ramp = ramp
	add_child(trail)
	trail.add_child(Vfx.dark_trail(RADIUS * 3.0, 24, 0.35))
	_trail = trail
	_update_near_camera()


## Call after the ball has been added to the scene and positioned.
func launch(owner_gauntlet: Node, slot_index: int, direction: Vector3, exclude: Array) -> void:
	gauntlet = owner_gauntlet
	slot = slot_index
	velocity = direction.normalized() * speed
	_exclude.assign(exclude)


## Pull the ball back early (R). Balls held by a Magnetize orb stay put: only
## detonating the orb (or it bursting) lets them go.
func recall() -> void:
	if state == State.OUTGOING:
		_start_return()


## A Magnetize orb grabs this ball: it curves into the orb's centre.
func capture(by_orb: Node3D) -> void:
	orb = by_orb
	state = State.CAPTURED


## Let go of the ball (orb detonated, ended, or recall pressed): it flies home.
func release() -> void:
	if orb and is_instance_valid(orb):
		orb.call("forget_ball", self)
	orb = null
	_return_time = 0.0
	velocity = velocity.limit_length(10.0)
	state = State.RETURNING


func _start_return() -> void:
	state = State.RETURNING
	velocity = velocity.limit_length(15.0)


func _process(_delta: float) -> void:
	_update_near_camera()


func _update_near_camera() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var near := cam != null and cam.global_position.distance_to(global_position) < NEAR_CAMERA
	for v in _visuals:
		v.visible = not near
	if _trail:
		_trail.emitting = not near
	if _light:
		_light.light_energy = 0.4 if near else 1.5


func _physics_process(delta: float) -> void:
	match state:
		State.OUTGOING:
			_fly_out(delta)
		State.RETURNING:
			_fly_back(delta)
		State.CAPTURED:
			_fly_to_orb(delta)
		State.HELD:
			_circle_orb(delta)


func _fly_to_orb(delta: float) -> void:
	if not is_instance_valid(orb):
		release()
		return
	var center: Vector3 = orb.global_position
	var to_center := center - global_position
	var dist := to_center.length()
	var wanted := to_center.normalized() * maxf(velocity.length(), 30.0)
	velocity = velocity.move_toward(wanted, 220.0 * delta)
	var step := velocity * delta
	if dist <= step.length() + 0.3:
		global_position = center
		state = State.HELD
		_orbit_angle = randf() * TAU
		orb.call("on_ball_arrived", self)
		return
	global_position += step


func _circle_orb(delta: float) -> void:
	if not is_instance_valid(orb):
		release()
		return
	# Held balls whirl with the orb's blades (the Magnetize blender).
	var target: Vector3
	if orb.has_method("blade_point"):
		var own: int = (orb.get("_blades") as Array).size()
		var index: int = own + (orb.get("held_balls") as Array).find(self)
		target = orb.call("blade_point", index, int(orb.call("blade_total")))
	else:
		_orbit_angle += delta * 7.0
		var tilt := float(slot) * 1.1
		target = orb.global_position + Vector3(cos(_orbit_angle), sin(_orbit_angle + tilt) * 0.5, sin(_orbit_angle)) * 0.75
	velocity = (target - global_position) / maxf(delta, 0.001)
	global_position = target


func _fly_out(delta: float) -> void:
	var from := global_position
	var step := velocity * delta
	var hit := _ray(from, from + step, 1, _exclude)
	var enemy_hit := _sweep(from, step, MASK_ENEMIES, _exclude)
	if not enemy_hit.is_empty() and (hit.is_empty() or from.distance_to(enemy_hit.position) <= from.distance_to(hit.position)):
		hit = enemy_hit
	if not hit.is_empty():
		global_position = hit.position - velocity.normalized() * RADIUS
		var target: Object = hit.collider
		var hit_enemy := false
		if target and target.has_method("take_damage"):
			hit_enemy = true
			Hit.deal(target, damage, from, knockback, Hit.PRIMARY)
			Magnetized.add_stack(target as Node)
			_already_hit.append(hit.rid)
			_exclude.append(hit.rid)
			if gauntlet:
				gauntlet.call("notify_hit")
		Fx.burst(self, hit.position, Color(0.7, 0.35, 1.0), 12, 5.0, 0.06, 0.3, false)
		if target and target.is_in_group("enemies"):
			Vfx.sparks(self, hit.position, Color(0.85, 0.6, 1.0), 10, 9.0, 0.08, 0.25, hit.normal)
		Sfx.play_3d(self, IMPACT_SOUND, hit.position, -6.0)
		if hit_enemy and pierce > 0:
			pierce -= 1  # Pierce: keep flying straight through
			global_position = from + step
			return
		if hit_enemy and ricochet > 0:
			var next := _ricochet_target(target as Node3D)
			if next:
				ricochet -= 1  # Ricochet: bounce on to the next enemy
				velocity = (next.global_position + Vector3(0, 1.0, 0) - global_position).normalized() * speed
				_travelled = 0.0
				return
		velocity = (hit.normal as Vector3) * 8.0
		state = State.RETURNING
		return
	global_position = from + step
	_travelled += step.length()
	if _travelled >= max_range:
		_start_return()


func _fly_back(delta: float) -> void:
	_return_time += delta
	if not is_instance_valid(gauntlet):
		queue_free()
		return
	var target: Vector3 = gauntlet.call("get_slot_position", slot)
	var to_target := target - global_position
	var dist := to_target.length()
	var wanted_speed := minf(velocity.length() + return_accel * delta, return_max_speed)
	# Steering gets stronger the longer it's been returning, so it can never orbit forever.
	var steering := steer * (1.0 + _return_time * 6.0)
	velocity = velocity.move_toward(to_target.normalized() * maxf(wanted_speed, 20.0), steering * delta)
	var step := velocity * delta

	if dist <= maxf(0.3, step.length()) or _return_time > 4.0:
		gauntlet.call("on_ball_returned", slot)
		queue_free()
		return

	# Damage each enemy the ball passes through on the way home (once each).
	var ignore: Array[RID] = []
	ignore.append_array(_exclude)
	ignore.append_array(_already_hit)
	for i in 4:
		var hit := _sweep(global_position, step, MASK_ENEMIES, ignore)
		if hit.is_empty():
			break
		var enemy: Object = hit.collider
		if enemy and enemy.has_method("take_damage"):
			var bonus := 1.0 + Magnetized.return_bonus_per_stack * Magnetized.stacks_of(enemy as Node)
			Hit.deal(enemy, return_damage * bonus, global_position, knockback * 0.5, Hit.PRIMARY)
			Magnetized.add_stack(enemy as Node)
			gauntlet.call("notify_hit")
		_already_hit.append(hit.rid)
		ignore.append(hit.rid)
	global_position += step


func _ray(from: Vector3, to: Vector3, mask: int, exclude: Array[RID]) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, mask, exclude)
	return get_world_3d().direct_space_state.intersect_ray(query)


## Like a ray, but for a sphere of HIT_RADIUS moving along `motion`. Returns the same
## keys as a ray hit (position, normal, collider, rid), or {} if nothing is touched.
func _sweep(from: Vector3, motion: Vector3, mask: int, exclude: Array[RID]) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var params := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = HIT_RADIUS
	params.shape = sphere
	params.transform = Transform3D(Basis(), from)
	params.motion = motion
	params.collision_mask = mask
	params.exclude = exclude
	var fractions := space.cast_motion(params)
	if fractions.size() < 2 or fractions[1] >= 1.0:
		return {}
	params.transform = Transform3D(Basis(), from + motion * fractions[1])
	params.motion = Vector3.ZERO
	var info := space.get_rest_info(params)
	if info.is_empty():
		return {}
	return {
		"position": info["point"],
		"normal": info["normal"] if (info["normal"] as Vector3).length() > 0.1 else -motion.normalized(),
		"collider": instance_from_id(info["collider_id"]),
		"rid": info["rid"],
	}


## Nearest other enemy within 14 m that the ball can see, for Ricochet.
func _ricochet_target(from_enemy: Node3D) -> Node3D:
	var best: Node3D = null
	var best_d := 14.0
	for node in get_tree().get_nodes_in_group("enemies"):
		var e := node as Node3D
		if e == null or e == from_enemy or (e.has_method("is_dead") and e.call("is_dead")):
			continue
		var p := e.global_position + Vector3(0, 1.0, 0)
		var d := p.distance_to(global_position)
		if d < best_d and _ray(global_position, p, 1, _exclude).is_empty():
			best_d = d
			best = e
	return best
