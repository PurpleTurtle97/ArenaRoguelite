extends Node
const Hit = preload("res://scripts/relics/hit.gd")
const L = preload("res://scripts/core/layers.gd")
## The magnet gauntlet (primary).
##  - Left mouse (hold): fire the next loaded ball toward the crosshair.
## Three slots (one per sphere on the gauntlet); a ball reloads its slot when it returns.
## The Barrage skill tree changes the numbers below and can add Pierce, Ricochet, a 4th
## slot, and the Satellites keystone (loaded balls orbit you and hurt what they touch).
## Child of the Player.

signal slots_changed(loaded: Array)
signal hit_confirmed

const MagnetBall = preload("res://scripts/weapons/magnet_ball.gd")
const MagnetizedScript = preload("res://scripts/weapons/magnetized.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const FIRE_SOUND := preload("res://assets/sounds/magnet_fire.wav")
const RETURN_SOUND := preload("res://assets/sounds/magnet_return.wav")

@export var slot_count := 3
@export var fire_interval := 0.26
@export var ball_speed := 55.0
@export var ball_range := 22.5
@export var ball_damage := 25.0
@export var return_damage := 12.0
@export var knockback := 6.0
## Barrage tree
@export var return_speed_mult := 0.8
@export var pierce := 0
@export var ricochet := 0
@export var satellites := false
@export var satellite_damage := 10.0
const SATELLITE_RADIUS := 1.5
## Waist height, so they circle below your view instead of across it.
const SATELLITE_HEIGHT := 0.8

var loaded: Array[bool] = []
var balls := {}
var _cooldown := 0.0
## Attack speed (1 = base). Relics raise it: faster firing and faster ball returns.
var attack_speed := 1.0
# Shown on the HUD's ability bar like an ability (it has no cooldown).
var display_name := "MAGNET SHOT"
var key_label := "LMB"
var hud_order := -1
var is_ultimate := false
var cooldown := 0.0
var cooldown_left := 0.0
var description := "Your primary. Hold to fire the magnet balls on your gauntlet at the crosshair; each hit Magnetizes the enemy, and the ball flies back to reload its slot, hurting what it passes on the way home. Magnetized enemies take more from returning balls."
var icon: Texture2D

var _next_slot := 0
var _orbit := 0.0
var _satellite_meshes: Array[MeshInstance3D] = []
var _satellite_hits := {}

@onready var player: Node3D = get_parent()


func _ready() -> void:
	add_to_group("hud_slots")
	if ResourceLoader.exists("res://assets/ui/icons/ability_magnet_shot.png"):
		icon = load("res://assets/ui/icons/ability_magnet_shot.png")
	loaded.resize(slot_count)
	loaded.fill(true)
	_emit.call_deferred()


func _physics_process(delta: float) -> void:
	_cooldown -= delta
	if satellites:
		_update_satellites(delta)
	elif not _satellite_meshes.is_empty():
		for mi in _satellite_meshes:
			mi.queue_free()
		_satellite_meshes.clear()
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if Input.is_action_pressed("fire") and _cooldown <= 0.0:
		fire()


func fire() -> bool:
	var slot := _pick_slot()
	if slot < 0:
		return false
	var origin: Vector3 = get_slot_position(slot)
	var aim: Vector3 = player.call("get_aim_point")
	var direction := aim - origin
	if direction.length() < 0.5:
		direction = -player.global_transform.basis.z

	var ball := MagnetBall.new()
	ball.speed = ball_speed
	ball.return_max_speed = 70.0 * ball_speed / 55.0 * return_speed_mult * attack_speed
	ball.return_accel = 140.0 * return_speed_mult * attack_speed
	ball.pierce = pierce
	ball.ricochet = ricochet
	ball.max_range = ball_range
	ball.damage = ball_damage
	ball.return_damage = return_damage
	ball.knockback = knockback
	player.get_parent().add_child(ball)
	ball.global_position = origin
	ball.launch(self, slot, direction, [player.get_rid()])

	loaded[slot] = false
	balls[slot] = ball
	_cooldown = fire_interval / maxf(attack_speed, 0.1)
	Sfx.play_3d(player, FIRE_SOUND, origin, -6.0)
	player.call("on_fired", slot)
	_emit()
	return true


## Railgun: take every loaded ball off the gauntlet (to fuse into a slug).
func take_loaded() -> Array[int]:
	var taken: Array[int] = []
	for i in slot_count:
		if loaded[i]:
			loaded[i] = false
			taken.append(i)
	_emit()
	return taken


## Railgun: the slug came back; reload those slots.
func restore_slots(slots: Array[int]) -> void:
	for i in slots:
		if i < loaded.size():
			loaded[i] = true
	Sfx.play_3d(player, RETURN_SOUND, player.global_position + Vector3.UP * 1.4, -6.0)
	_emit()


## Send every ball flying out straight home (used by tests and as a utility).
func recall_all() -> void:
	for ball in balls.values():
		if is_instance_valid(ball):
			ball.recall()


## Where a given slot is right now: on the hand/arm, or orbiting you with Satellites.
func get_slot_position(slot: int) -> Vector3:
	if satellites:
		var a := _orbit + slot * TAU / slot_count
		return player.global_position + Vector3(cos(a) * SATELLITE_RADIUS, SATELLITE_HEIGHT + sin(a * 2.0) * 0.12, sin(a) * SATELLITE_RADIUS)
	return player.call("get_slot_position", slot)


## Barrage: add a slot (it starts loaded).
func set_slot_count(count: int) -> void:
	slot_count = count
	while loaded.size() < count:
		loaded.append(true)
	loaded.resize(count)
	_emit()


func enable_satellites() -> void:
	satellites = true
	_emit()


## Satellites: loaded balls circle you; each one hurts enemies it touches.
func _update_satellites(delta: float) -> void:
	_orbit += delta * 2.4
	var mat: Material = null
	while _satellite_meshes.size() < slot_count:
		var mi := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 0.13
		mesh.height = 0.26
		mi.mesh = mesh
		if mat == null:
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.35, 0.12, 0.6)
			m.emission_enabled = true
			m.emission = Color(0.62, 0.28, 1.0)
			m.emission_energy_multiplier = 3.0
			mat = m
		mi.material_override = mat
		mi.top_level = true
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_satellite_meshes.append(mi)
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = 0.55
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = sphere
	params.collision_mask = L.PHYS_ENEMY
	for k in _satellite_hits.keys():
		_satellite_hits[k] -= delta
		if _satellite_hits[k] <= 0.0:
			_satellite_hits.erase(k)
	for i in _satellite_meshes.size():
		var mi := _satellite_meshes[i]
		mi.visible = i < slot_count and loaded[i]
		if not mi.visible:
			continue
		mi.global_position = get_slot_position(i)
		params.transform = Transform3D(Basis(), mi.global_position)
		for hit in space.intersect_shape(params, 4):
			var enemy: Object = hit.collider
			var id: int = enemy.get_instance_id()
			if _satellite_hits.has(id) or not enemy.has_method("take_damage"):
				continue
			_satellite_hits[id] = 0.4
			Hit.deal(enemy, satellite_damage, player.global_position, 3.0, Hit.PRIMARY)
			MagnetizedScript.add_stack(enemy as Node)
			hit_confirmed.emit()


func on_ball_returned(slot: int) -> void:
	loaded[slot] = true
	balls.erase(slot)
	Sfx.play_3d(player, RETURN_SOUND, player.global_position + Vector3.UP * 1.4, -10.0)
	_emit()


func notify_hit() -> void:
	hit_confirmed.emit()


func loaded_count() -> int:
	return loaded.count(true)


## Instantly put every ball back (used on respawn).
func reset_all() -> void:
	for ball in balls.values():
		if is_instance_valid(ball):
			ball.queue_free()
	balls.clear()
	loaded.fill(true)
	_emit()


func _pick_slot() -> int:
	for i in slot_count:
		var s := (_next_slot + i) % slot_count
		if loaded[s]:
			_next_slot = (s + 1) % slot_count
			return s
	return -1


func _emit() -> void:
	slots_changed.emit(loaded.duplicate())


## For the HUD's ability bar: balls loaded right now.
func hud_state() -> Dictionary:
	var n := loaded.count(true)
	return {"text": str(n), "caption": display_name, "ready": n > 0}
