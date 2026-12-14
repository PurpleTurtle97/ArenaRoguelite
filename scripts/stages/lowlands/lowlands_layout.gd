extends RefCounted
## The Lowlands, stage 1: the shape of the land. Pure data + functions (no nodes), so the
## builder (lowlands.gd), the foliage scatter and the enemy director all read one source.
##
## Map (x east, z south, metres; the Time Keeper's tower is far to the NORTH, -z):
##
##             far north: the gorge, then the tower (z -1500)
##   +-------------------------------------------------+
##   | ridge   |        BELL OUTCROP (plateau 11 m)    |
##   | (15 m)  |          ramp down to the east ->     |
##   | aque-   |                                       |
##   | duct    |      MARSH (water -0.6, boardwalks,   |   DROWNED VILLAGE
##   | along   |        reeds, mud islands, vents)     |   (east, low terraces)
##   | the     |                                       |
##   | edge    |                                       |
##   |  ramp \ |    old road winds from spawn ...      |
##   |        \|   SPAWN HILL (gatehouse, 9 m)         |
##   +-------------------------------------------------+
##
## Routes: low (road + boardwalks across the marsh), high (ridge + aqueduct, wall runs),
## side loop (village). Vents launch you up onto the ridge, outcrop and watchtower.

const WATER := -0.6
const SIZE := 420.0
const PLAY := 165.0          # playable half-size; beyond it the land rises (hills) or drops

const SPAWN := Vector3(0, 0, 118)
const BELL := Vector3(-8, 0, -118)
const VILLAGE := Vector3(96, 0, 12)
const MARSH := Vector2(8, -6)
const MARSH_R := Vector2(88, 62)
const RIDGE_X := -84.0       # the ridge's cliff edge (west of this is high ground)
const AQUEDUCT_X := -96.0
const TOWER := Vector3(0, 0, -1500)

## The old road (polyline, xz), and the boardwalk routes across the marsh.
const ROAD := [Vector2(0, 104), Vector2(14, 78), Vector2(36, 58), Vector2(66, 40), Vector2(84, 22),
	Vector2(88, -8), Vector2(70, -40), Vector2(46, -70), Vector2(30, -96), Vector2(12, -108)]
const BOARDWALKS := [
	[Vector2(-14, 52), Vector2(-10, 24), Vector2(4, 2), Vector2(-2, -26), Vector2(-12, -52)],
	[Vector2(52, -18), Vector2(30, -12), Vector2(4, 2)],
]
## Updraft vents (xz): marsh -> outcrop, cliff foot -> ridge, village -> watchtower.
const VENTS := [Vector2(-18, -68), Vector2(-74, 10), Vector2(-70, -64), Vector2(104, -10)]

static var _noise: FastNoiseLite
static var _detail: FastNoiseLite


static func _init_noise() -> void:
	if _noise:
		return
	_noise = FastNoiseLite.new()
	_noise.seed = 1871
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.008
	_noise.fractal_octaves = 4
	_detail = FastNoiseLite.new()
	_detail.seed = 77
	_detail.frequency = 0.05
	_detail.fractal_octaves = 3


static func smooth(a: float, b: float, x: float) -> float:
	return smoothstep(a, b, x)


## 0 outside the marsh, 1 in its middle.
static func marsh_t(x: float, z: float) -> float:
	_init_noise()
	var d := Vector2((x - MARSH.x) / MARSH_R.x, (z - MARSH.y) / MARSH_R.y).length()
	d += _noise.get_noise_2d(x * 1.7, z * 1.7) * 0.18
	return 1.0 - smooth(0.62, 1.0, d)


static func dist_to_polyline(p: Vector2, pts: Array) -> float:
	var best := INF
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


static func plateau(x: float, z: float, c: Vector3, r_flat: float, r_out: float, h: float, base: float) -> float:
	var d := Vector2(x - c.x, z - c.z).length()
	return lerpf(base, h, 1.0 - smooth(r_flat, r_out, d))


static func height(x: float, z: float) -> float:
	_init_noise()
	var n := _noise.get_noise_2d(x, z)
	var d := _detail.get_noise_2d(x, z)
	var h := 2.2 + n * 3.0 + d * 0.35

	# Spawn hill (gatehouse) - gentle to the north so you run down into the valley.
	h = maxf(h, plateau(x, z, SPAWN, 26.0, 74.0, 9.0, h))
	# East village: low terraces.
	h = maxf(h, plateau(x, z, VILLAGE, 30.0, 62.0, 4.5 + n * 1.0, h))

	# West ridge: high ground west of RIDGE_X with a steep cliff face, a ramp up from the
	# spawn hill in the south, and a gully (way up) halfway along.
	var ridge_h := 15.0 + n * 2.5 + d * 0.6
	var edge := RIDGE_X + _noise.get_noise_2d(z * 2.0, 0.0) * 6.0
	var ridge_t := 1.0 - smooth(edge - 2.0, edge + 7.0, x)
	var ramp := smooth(40.0, 110.0, z)          # south end slopes down toward the spawn
	var gully := 1.0 - smooth(6.0, 16.0, absf(z + 26.0))
	ridge_t *= 1.0 - 0.75 * gully * smooth(edge - 20.0, edge, x)
	h = lerpf(h, lerpf(ridge_h, h, ramp * 0.85), ridge_t)

	# Bell outcrop: rocky plateau with cliffs toward the marsh (south) and a ramp that
	# runs down its east side to the road.
	var bell_d := Vector2(x - BELL.x, (z - BELL.z) * 1.25).length() + _detail.get_noise_2d(x * 2.0, z * 2.0) * 4.0
	var bell_t := 1.0 - smooth(30.0, 38.0, bell_d)
	h = maxf(h, lerpf(h, 11.5 + d * 0.6, bell_t))
	var rx := (x - (BELL.x + 24.0)) / 46.0
	if rx > -0.1 and rx < 1.1:
		var strip := 1.0 - smooth(5.0, 10.0, absf(z - (BELL.z + 10.0)))
		var ramp_h := lerpf(11.5, 2.6, clampf(rx, 0.0, 1.0))
		h = maxf(h, lerpf(h, ramp_h, strip * (1.0 - smooth(1.0, 1.1, rx))))

	# Marsh basin: water with mud islands and shallows.
	var mt := marsh_t(x, z)
	var floor_h := WATER - 1.3 + maxf(0.0, _detail.get_noise_2d(x * 0.6, z * 0.6) - 0.05) * 2.4
	h = lerpf(h, floor_h, mt)

	# The road is cut slightly into the ground (old, worn).
	var road_d := dist_to_polyline(Vector2(x, z), ROAD)
	h -= 0.25 * (1.0 - smooth(2.0, 4.0, road_d))

	# Edges: hills all round, lower to the north so the tower's base shows.
	var out := maxf(absf(x), absf(z)) - PLAY
	if out > 0.0:
		var rise := 34.0 if z > -PLAY else 16.0
		h = lerpf(h, h + rise + n * 10.0, smooth(0.0, 45.0, out))
	return h


static func paint(x: float, z: float, h: float, slope: float) -> Color:
	_init_noise()
	var mt := marsh_t(x, z)
	var mud := smooth(0.25, 0.6, mt) + (1.0 - smooth(WATER, WATER + 0.9, h)) * 0.8
	var road_d := dist_to_polyline(Vector2(x, z), ROAD)
	var broken := _detail.get_noise_2d(x * 3.0, z * 3.0)
	var path := (1.0 - smooth(1.6, 3.4, road_d + broken * 1.2)) * smooth(-0.2, 0.2, h - WATER - 0.3)
	var rock := smooth(0.25, 0.45, slope)
	# Rocky patches on the ridge and the outcrop.
	if x < RIDGE_X - 4.0 or Vector2(x - BELL.x, z - BELL.z).length() < 34.0:
		rock = maxf(rock, smooth(0.15, 0.45, _noise.get_noise_2d(x * 4.0, z * 4.0) + 0.2))
	var moss := smooth(0.2, 0.6, _noise.get_noise_2d(x * 2.5 + 40.0, z * 2.5)) * 0.6
	return Color(clampf(mud, 0.0, 1.0), clampf(rock, 0.0, 1.0), clampf(path, 0.0, 1.0), moss)
