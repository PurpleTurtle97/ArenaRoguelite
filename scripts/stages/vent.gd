extends Node3D
## Updraft vent: a cracked stone ring with a warm current rising out of it (time leaking
## out of the ground near the Keeper's tower). Step in and you're thrown up - the way any
## character, grapple or not, gets onto high ground. Optional `push` carries you toward a
## ledge. Place at ground level.

@export var power := 21.0              # upward speed given (m/s)
@export var push := Vector3.ZERO       # extra horizontal velocity (world) toward a ledge
@export var radius := 1.7
@export var stone: Material

var _cooldown := 0.0


func _ready() -> void:
	# Ring of stones.
	for k in 10:
		var a := TAU * k / 10.0
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.9, 0.45 + (k % 3) * 0.12, 0.55)
		mi.mesh = bm
		mi.position = Vector3(cos(a) * (radius + 0.3), 0.15, sin(a) * (radius + 0.3))
		mi.rotation = Vector3(0, -a, 0.08 * ((k % 2) * 2 - 1))
		if stone:
			mi.material_override = stone
			mi.set_instance_shader_parameter("ground_y", global_position.y - 0.2)
		add_child(mi)
	# The glowing crack in the middle.
	var core := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius * 0.8
	cm.bottom_radius = radius * 0.8
	cm.height = 0.05
	core.mesh = cm
	core.position.y = 0.04
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.2, 0.17, 0.12)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.82, 0.5)
	glow.emission_energy_multiplier = 1.6
	core.material_override = glow
	add_child(core)
	# Rising motes and haze.
	var p := GPUParticles3D.new()
	p.amount = 90
	p.lifetime = 2.2
	p.position.y = 0.2
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 26, 8))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = radius * 0.7
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = 6.0
	pm.initial_velocity_max = 11.0
	pm.gravity = Vector3.ZERO
	pm.damping_min = 1.0
	pm.damping_max = 2.0
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.55, 0.0))
	ramp.add_point(0.15, Color(1.0, 0.85, 0.55, 0.8))
	ramp.set_color(1, Color(1.0, 0.85, 0.55, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	pm.color_ramp = gt
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.45)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.vertex_color_use_as_albedo = true
	qm.albedo_color = Color(1.0, 0.85, 0.6)
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	quad.material = qm
	p.draw_pass_1 = quad
	add_child(p)
	var light := OmniLight3D.new()
	light.position.y = 1.0
	light.light_color = Color(1.0, 0.8, 0.5)
	light.light_energy = 1.4
	light.omni_range = 7.0
	add_child(light)
	# Trigger.
	var area := Area3D.new()
	area.collision_mask = preload("res://scripts/core/layers.gd").PHYS_PLAYER
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = radius
	sh.height = 3.0
	cs.shape = sh
	cs.position.y = 1.5
	area.add_child(cs)
	add_child(area)
	area.body_entered.connect(_on_body)


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)


func _on_body(body: Node) -> void:
	if _cooldown > 0.0 or not body is CharacterBody3D:
		return
	_cooldown = 0.4
	var cb := body as CharacterBody3D
	cb.velocity.y = power
	cb.velocity += push
	if cb.has_method("add_shake"):
		cb.call("add_shake", 0.25)
	if cb.has_method("fov_punch"):
		cb.call("fov_punch", 6.0)
