extends Node3D
## Shared status effects any character can put on an enemy through relics:
##   Bleed - stacks (up to 10); each stack deals BLEED_DPS per second; all stacks fall
##           off BLEED_TIME seconds after the last new stack.
##   Burn  - BURN_DPS per second for a few seconds (refreshed, not stacked).
##   Daze  - a short stun: the enemy stops moving and acting.
## Lives as a child node named "Status" on the enemy; use the static helpers:
##   Status.bleed(enemy, 2) / Status.burn(enemy, 4.0) / Status.daze(enemy, 0.6)
##   Status.bleed_of(enemy) / is_burning(enemy) / is_dazed(enemy)
## Character passives (the ninja's Magnetized...) are separate and never live here.

const Hit = preload("res://scripts/relics/hit.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")

const BLEED_DPS := 3.0
const BLEED_TIME := 4.0
const BLEED_MAX := 10
const BURN_DPS := 9.0
const RED := Color(0.85, 0.05, 0.08)
const FIRE := Color(1.0, 0.45, 0.1)
const DAZE := Color(1.0, 0.85, 0.3)

## Multipliers set by relics (Black Death Mask doubles both).
static var tick_speed := 1.0

var bleed_stacks := 0
var _bleed_left := 0.0
var burn_left := 0.0
var daze_left := 0.0
var _tick := 0.0
var _height := 2.0
var _drip: CPUParticles3D
var _flames: CPUParticles3D
var _stars: Node3D


static func of(enemy: Node, create := false) -> Node:
	if enemy == null or not is_instance_valid(enemy) or not (enemy is Node3D):
		return null
	var s := enemy.get_node_or_null("Status")
	if s == null and create:
		if enemy.has_method("is_dead") and enemy.call("is_dead"):
			return null
		s = load("res://scripts/relics/status.gd").new()
		s.name = "Status"
		if enemy.has_method("_top_height"):
			s._height = enemy.call("_top_height")
		enemy.add_child(s)
	return s


static func bleed(enemy: Node, stacks := 1) -> void:
	var s = of(enemy, true)
	if s:
		s.bleed_stacks = mini(s.bleed_stacks + stacks, BLEED_MAX)
		s._bleed_left = BLEED_TIME


static func burn(enemy: Node, seconds := 4.0) -> void:
	var s = of(enemy, true)
	if s:
		s.burn_left = maxf(s.burn_left, seconds)


static func daze(enemy: Node, seconds := 0.6) -> void:
	var s = of(enemy, true)
	if s:
		s.daze_left = maxf(s.daze_left, seconds)


static func bleed_of(enemy: Node) -> int:
	var s = of(enemy)
	return s.bleed_stacks if s else 0


static func is_burning(enemy: Node) -> bool:
	var s = of(enemy)
	return s != null and s.burn_left > 0.0


static func is_dazed(enemy: Node) -> bool:
	var s = of(enemy)
	return s != null and s.daze_left > 0.0


static func reset_defaults() -> void:
	tick_speed = 1.0


func _ready() -> void:
	_drip = _emitter(RED, 0.16, Vector3(0, -7, 0), 18)
	_flames = _emitter(Color(0.9, 0.3, 0.05), 0.22, Vector3(0, 2.0, 0), 26)
	_flames.mesh = Vfx._quad("glow", true, 0.4)  # soft additive flame licks
	_flames.lifetime = 0.45
	_stars = Node3D.new()
	_stars.position.y = _height + 0.35
	add_child(_stars)
	for i in 3:
		var star := MeshInstance3D.new()
		var m := SphereMesh.new()
		m.radius = 0.09
		m.height = 0.18
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = DAZE
		m.material = mat
		star.mesh = m
		var a := TAU * i / 3.0
		star.position = Vector3(cos(a), 0, sin(a)) * 0.45
		_stars.add_child(star)


func _emitter(color: Color, size: float, gravity: Vector3, amount: int) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = 0.6
	p.emitting = false
	p.local_coords = false
	p.position.y = _height * 0.55
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.45
	p.gravity = gravity
	p.initial_velocity_max = 0.6
	var mesh := SphereMesh.new()
	mesh.radius = size * 0.5
	mesh.height = size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mesh.material = mat
	p.mesh = mesh
	var g := Gradient.new()
	g.set_color(0, Color(color, 1.0))
	g.set_color(1, Color(color.darkened(0.4), 0.0))
	p.color_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _physics_process(delta: float) -> void:
	var enemy := get_parent()
	if enemy == null or (enemy.has_method("is_dead") and enemy.call("is_dead")):
		return
	var dt := delta * tick_speed
	daze_left = maxf(daze_left - delta, 0.0)
	if bleed_stacks > 0:
		_bleed_left -= delta
		if _bleed_left <= 0.0:
			bleed_stacks = 0
	burn_left = maxf(burn_left - dt, 0.0)
	_drip.emitting = bleed_stacks > 0
	_flames.emitting = burn_left > 0.0
	_stars.visible = daze_left > 0.0
	if _stars.visible:
		_stars.rotation.y += delta * 9.0
	# Damage ticks 4 times a second (so the numbers stay readable).
	_tick += dt
	if _tick >= 0.25:
		var amount := (bleed_stacks * BLEED_DPS + (BURN_DPS if burn_left > 0.0 else 0.0)) * _tick
		_tick = 0.0
		if amount > 0.0:
			Hit.deal(enemy, amount, (enemy as Node3D).global_position, 0.0, Hit.STATUS)
