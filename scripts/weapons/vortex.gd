extends Node3D
## Vortex (Control keystone): set off by hitting an enemy that's already at max
## Magnetized stacks. For a moment it swirls every magnetized enemy nearby in toward
## that enemy, then pops - hitting everything close, harder for each enemy it pulled in.

const Hit = preload("res://scripts/relics/hit.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Juice = preload("res://scripts/fx/juice.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const POP_SOUND := preload("res://assets/sounds/magnetize_burst.wav")
const PURPLE := Color(0.62, 0.28, 1.0)

var reach := 12.0
var duration := 0.8
var pull_speed := 16.0
var swirl_speed := 6.0
var base_damage := 30.0
var damage_per_pulled := 15.0
var pop_radius := 4.0

var target: Node3D
var _time := 0.0
var _pulled := {}
var _swirl: CPUParticles3D


func start(on_enemy: Node3D) -> void:
	target = on_enemy
	global_position = on_enemy.global_position + Vector3(0, 1.0, 0)
	_swirl = CPUParticles3D.new()
	_swirl.amount = 60
	_swirl.lifetime = 0.5
	_swirl.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	_swirl.emission_sphere_radius = 4.0
	_swirl.gravity = Vector3.ZERO
	_swirl.radial_accel_min = -30.0
	_swirl.radial_accel_max = -20.0
	_swirl.tangential_accel_min = 14.0
	_swirl.tangential_accel_max = 20.0
	var spark := SphereMesh.new()
	spark.radius = 0.06
	spark.height = 0.12
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.85, 0.6, 1.0)
	spark.material = mat
	_swirl.mesh = spark
	add_child(_swirl)
	var light := OmniLight3D.new()
	light.light_color = PURPLE
	light.light_energy = 3.0
	light.omni_range = 8.0
	add_child(light)


func _physics_process(delta: float) -> void:
	if target and is_instance_valid(target):
		global_position = target.global_position + Vector3(0, 1.0, 0)
	_time += delta
	var center := global_position
	var Magnetized = load("res://scripts/weapons/magnetized.gd")
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy == null or enemy == target or not enemy.has_method("apply_pull"):
			continue
		if Magnetized.stacks_of(enemy) <= 0 and not _pulled.has(enemy.get_instance_id()):
			continue
		var to := center - (enemy.global_position + Vector3(0, 1.0, 0))
		var d := to.length()
		if d > reach or d < 1.2:
			continue
		_pulled[enemy.get_instance_id()] = true
		var inward := to.normalized() * pull_speed
		var around := to.normalized().cross(Vector3.UP) * swirl_speed
		enemy.call("apply_pull", Vector3(inward.x + around.x, inward.y * 0.3, inward.z + around.z))
	if _time >= duration:
		_pop()


func _pop() -> void:
	var center := global_position
	var total := base_damage + damage_per_pulled * _pulled.size()
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy and is_instance_valid(enemy) and enemy.has_method("take_damage"):
			if (enemy.global_position + Vector3(0, 1.0, 0)).distance_to(center) <= pop_radius:
				Hit.deal(enemy, total, center, 6.0, Hit.ABILITY)
	Fx.burst(self, center, PURPLE, 50, 9.0, 0.1, 0.5)
	Vfx.shockwave(self, center, 5.0, 0.35, 0.04)
	Sfx.play_3d(self, POP_SOUND, center, -2.0, 0.05)
	queue_free()
