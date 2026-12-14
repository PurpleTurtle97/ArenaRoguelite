@tool
extends Node3D
## Third-person body: a hooded magneto-ninja (dark cloth, purple accents, glowing eyes)
## with the magnet gauntlet on the right arm. Built from simple shapes, with simple
## code-driven animation (leg/arm swing, raising the gauntlet to aim).
## Lives on render layer 2: only the third-person camera draws it (its shadow always shows).

const Parts = preload("res://scripts/player/parts.gd")
const LAYERS := preload("res://scripts/core/layers.gd").VIS_BODY

var leg_l: Node3D
var leg_r: Node3D
var arm_l: Node3D
var arm_r: Node3D
var slot_markers: Array[Node3D] = []
var slot_balls: Array[MeshInstance3D] = []
var _phase := 0.0
var _aim := 0.0
var _aim_timer := 0.0


func _ready() -> void:
	if leg_l == null:
		_build()


func _build() -> void:
	var cloth := Parts.cloth()
	var cloth2 := Parts.cloth_light()
	var purple := Parts.purple_cloth()
	var glow := Parts.purple_glow()
	var metal := Parts.metal()
	var dark := Parts.shadow()
	var chrome := Parts.ball()

	# Legs (pivot at the hip so they can swing).
	leg_l = Parts.pivot(self, Vector3(-0.12, 0.86, 0), "LegL")
	leg_r = Parts.pivot(self, Vector3(0.12, 0.86, 0), "LegR")
	for leg in [leg_l, leg_r]:
		Parts.box(leg, Vector3(0.17, 0.86, 0.19), Vector3(0, -0.43, 0), cloth2, LAYERS)
		Parts.box(leg, Vector3(0.18, 0.09, 0.2), Vector3(0, -0.68, 0), purple, LAYERS)
		Parts.box(leg, Vector3(0.18, 0.08, 0.27), Vector3(0, -0.82, -0.035), cloth, LAYERS)

	# Torso, sash, coat tail, glowing seam.
	Parts.box(self, Vector3(0.5, 0.68, 0.3), Vector3(0, 1.2, 0), cloth, LAYERS)
	Parts.box(self, Vector3(0.52, 0.07, 0.32), Vector3(0, 0.9, 0), purple, LAYERS)
	Parts.box(self, Vector3(0.48, 0.5, 0.04), Vector3(0, 0.82, 0.17), cloth, LAYERS, Vector3(deg_to_rad(-10), 0, 0))
	Parts.box(self, Vector3(0.025, 0.55, 0.01), Vector3(0.07, 1.2, -0.155), glow, LAYERS)

	# Scarf with a tail blowing back.
	Parts.box(self, Vector3(0.36, 0.11, 0.32), Vector3(0, 1.53, 0), purple, LAYERS)
	Parts.box(self, Vector3(0.1, 0.5, 0.03), Vector3(0.1, 1.32, 0.19), purple, LAYERS, Vector3(deg_to_rad(14), 0, deg_to_rad(-6)))

	# Hood, pointed tip, shadowed face and glowing eyes.
	Parts.sphere(self, 0.21, Vector3(0, 1.72, 0.02), cloth, LAYERS, Vector3(1.0, 1.08, 1.12))
	Parts.cylinder(self, 0.0, 0.13, 0.34, Vector3(0, 1.7, 0.27), cloth, LAYERS, Vector3(deg_to_rad(155), 0, 0))
	Parts.box(self, Vector3(0.2, 0.17, 0.05), Vector3(0, 1.69, -0.205), dark, LAYERS)
	Parts.box(self, Vector3(0.055, 0.022, 0.01), Vector3(-0.05, 1.715, -0.233), glow, LAYERS)
	Parts.box(self, Vector3(0.055, 0.022, 0.01), Vector3(0.05, 1.715, -0.233), glow, LAYERS)

	# Left arm.
	arm_l = Parts.pivot(self, Vector3(-0.32, 1.48, 0), "ArmL")
	Parts.box(arm_l, Vector3(0.13, 0.6, 0.15), Vector3(0, -0.3, 0), cloth2, LAYERS)
	Parts.box(arm_l, Vector3(0.14, 0.07, 0.16), Vector3(0, -0.5, 0), purple, LAYERS)
	Parts.box(arm_l, Vector3(0.11, 0.11, 0.12), Vector3(0, -0.66, 0), cloth, LAYERS)

	# Right arm with the gauntlet: four ball slots on its outer side.
	arm_r = Parts.pivot(self, Vector3(0.32, 1.48, 0), "ArmR")
	Parts.box(arm_r, Vector3(0.13, 0.3, 0.15), Vector3(0, -0.15, 0), cloth2, LAYERS)
	Parts.box(arm_r, Vector3(0.19, 0.32, 0.2), Vector3(0, -0.45, 0), metal, LAYERS)
	Parts.box(arm_r, Vector3(0.195, 0.022, 0.205), Vector3(0, -0.32, 0), glow, LAYERS)
	Parts.box(arm_r, Vector3(0.16, 0.12, 0.15), Vector3(0, -0.67, 0), metal, LAYERS)
	var side := Vector3(0, 0, deg_to_rad(90))
	for i in 4:
		var pos := Vector3(0.1, -0.39 - (i / 2) * 0.11, -0.045 + (i % 2) * 0.09)
		Parts.cylinder(arm_r, 0.036, 0.036, 0.014, pos, glow, LAYERS, side)
		Parts.cylinder(arm_r, 0.027, 0.027, 0.018, pos + Vector3(0.002, 0, 0), dark, LAYERS, side)
		var marker := Parts.pivot(arm_r, pos + Vector3(0.025, 0, 0), "Slot%d" % i)
		slot_markers.append(marker)
		slot_balls.append(Parts.sphere(marker, 0.032, Vector3.ZERO, chrome, LAYERS))


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or leg_l == null:
		return
	var player := get_parent() as CharacterBody3D
	if player == null:
		return
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	var grounded := player.is_on_floor()
	var blend := clampf(delta * 14.0, 0.0, 1.0)

	_phase += delta * speed * 1.5
	var amount := clampf(speed / 7.0, 0.0, 1.3)
	var swing := sin(_phase) * 0.55 * amount

	var leg_l_target := swing if grounded else 0.55
	var leg_r_target := -swing if grounded else -0.35
	leg_l.rotation.x = lerpf(leg_l.rotation.x, leg_l_target, blend)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, leg_r_target, blend)
	arm_l.rotation.x = lerpf(arm_l.rotation.x, -swing * 0.8 if grounded else -0.6, blend)

	# Raise the gauntlet toward where the camera is aiming for a moment after firing.
	_aim_timer -= delta
	_aim = move_toward(_aim, 1.0 if _aim_timer > 0.0 else 0.0, delta * 9.0)
	var pitch := 0.0
	if player.has_method("get_aim_pitch"):
		pitch = player.call("get_aim_pitch")
	arm_r.rotation.x = lerpf(swing * 0.8, PI / 2.0 + pitch, _aim)


func aim_pulse() -> void:
	_aim_timer = 0.7


func set_slot_loaded(slot: int, is_loaded: bool) -> void:
	if slot >= 0 and slot < slot_balls.size():
		slot_balls[slot].visible = is_loaded


func get_slot_position(slot: int) -> Vector3:
	return slot_markers[slot].global_position
