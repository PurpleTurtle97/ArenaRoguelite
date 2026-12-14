extends Node
## Dawn-to-dusk day for a stage. You arrive at dawn; the sun crosses the sky over
## `day_length` seconds; at dusk `dusk` is emitted (the stage's objective starts by itself
## then - the bell tolls whether you're ready or not). Ringing early calls rush_to_dusk():
## the sun races across the sky in a few seconds (time skipping ahead).
##
## Drives: the sun (angle, colour, strength), the procedural sky, fog colour, ambient and
## exposure, and - if given - the hands of the Keeper's clock (6 am at dawn to 7 pm).

signal dusk

@export var day_length := 420.0  # seconds, dawn to dusk (7 minutes)

var sun: DirectionalLight3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var hour_hand: Node3D
var minute_hand: Node3D
## 0 = dawn, 1 = dusk.
var progress := 0.0
var running := true
var _rush := 0.0  # > 0 while racing to dusk: progress per second
var _dusk_sent := false

## Keyframes: t, sun elevation (deg), sun heading (deg, 90 = from the east, 0 = from the
## south, -90 = from the west), sun colour, sun energy, sky top, sky horizon, fog colour,
## ambient energy, exposure.
const KEYS := [
	[0.00, 3.0, 100.0, Color(1.0, 0.55, 0.34), 0.55, Color(0.24, 0.29, 0.45), Color(0.96, 0.62, 0.45), Color(0.78, 0.62, 0.56), 0.45, 1.1],
	[0.12, 17.0, 72.0, Color(1.0, 0.84, 0.66), 1.3, Color(0.36, 0.45, 0.58), Color(0.86, 0.74, 0.58), Color(0.74, 0.7, 0.64), 0.75, 1.0],
	[0.50, 55.0, 0.0, Color(1.0, 0.95, 0.88), 1.6, Color(0.32, 0.47, 0.68), Color(0.78, 0.8, 0.8), Color(0.72, 0.74, 0.76), 0.85, 0.95],
	[0.85, 18.0, -70.0, Color(1.0, 0.78, 0.55), 1.3, Color(0.36, 0.42, 0.55), Color(0.92, 0.7, 0.5), Color(0.78, 0.66, 0.55), 0.7, 1.0],
	[0.96, 4.0, -95.0, Color(1.0, 0.46, 0.25), 0.9, Color(0.28, 0.25, 0.42), Color(1.0, 0.5, 0.32), Color(0.8, 0.52, 0.42), 0.5, 1.08],
	[1.00, 1.5, -100.0, Color(0.95, 0.35, 0.3), 0.5, Color(0.13, 0.11, 0.26), Color(0.7, 0.32, 0.36), Color(0.48, 0.32, 0.42), 0.38, 1.2],
]

const PHASES := [[0.08, "Dawn"], [0.35, "Morning"], [0.6, "Midday"], [0.88, "Afternoon"], [0.97, "Sunset"], [1.01, "Dusk"]]


func _ready() -> void:
	add_to_group("day_cycle")
	apply(progress)


func _process(delta: float) -> void:
	if not running:
		return
	var rate := _rush if _rush > 0.0 else 1.0 / maxf(day_length, 1.0)
	progress = minf(progress + rate * delta, 1.0)
	apply(progress)
	if progress >= 1.0 and not _dusk_sent:
		_dusk_sent = true
		_rush = 0.0
		dusk.emit()


## Race to dusk in `seconds` (ringing the bell early).
func rush_to_dusk(seconds := 5.0) -> void:
	if progress >= 1.0:
		return
	_rush = (1.0 - progress) / maxf(seconds, 0.1)


func seconds_to_dusk() -> float:
	return (1.0 - progress) * day_length


func phase_name() -> String:
	for p in PHASES:
		if progress < p[0]:
			return p[1]
	return "Dusk"


## Set everything for time `t` (0 dawn .. 1 dusk).
func apply(t: float) -> void:
	var i := 0
	while i < KEYS.size() - 2 and t > KEYS[i + 1][0]:
		i += 1
	var a: Array = KEYS[i]
	var b: Array = KEYS[i + 1]
	var f := clampf((t - a[0]) / maxf(b[0] - a[0], 0.0001), 0.0, 1.0)
	f = f * f * (3.0 - 2.0 * f)
	if sun:
		sun.rotation_degrees = Vector3(-lerpf(a[1], b[1], f), lerpf(a[2], b[2], f), 0.0)
		sun.light_color = (a[3] as Color).lerp(b[3], f)
		sun.light_energy = lerpf(a[4], b[4], f)
	if sky_mat:
		sky_mat.sky_top_color = (a[5] as Color).lerp(b[5], f)
		sky_mat.sky_horizon_color = (a[6] as Color).lerp(b[6], f)
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color.darkened(0.45)
	if env:
		env.fog_light_color = (a[7] as Color).lerp(b[7], f)
		env.volumetric_fog_albedo = env.fog_light_color.lightened(0.1)
		env.ambient_light_energy = lerpf(a[8], b[8], f)
		env.tonemap_exposure = lerpf(a[9], b[9], f)
	# The Keeper's clock: 6 am at dawn, 7 pm at dusk.
	var hours := 6.0 + 13.0 * t
	if hour_hand:
		hour_hand.rotation.z = -TAU * fmod(hours, 12.0) / 12.0
	if minute_hand:
		minute_hand.rotation.z = -TAU * fmod(hours, 1.0)
