extends RefCounted
## Look of the first wing, "The Marble Hall": materials and textures, all made in code.
## Use:  const Style = preload("res://scripts/dungeon/gallery_style.gd")  then Style.mat("floor")

const GOLD := Color(1.0, 0.72, 0.3)
const WARM_LIGHT := Color(1.0, 0.8, 0.58)

static var _cache := {}


static func mat(name: String) -> Material:
	if _cache.has(name):
		return _cache[name]
	var m := StandardMaterial3D.new()
	match name:
		"floor":
			m.albedo_texture = _marble_checker()
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.25  # one texture = 4 m = 2x2 tiles of 2 m
			m.roughness = 0.25
			m.metallic_specular = 0.7
		"marble":
			m.albedo_texture = _marble(Color(0.86, 0.84, 0.8), Color(0.55, 0.53, 0.52), 11)
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.6
			m.roughness = 0.35
		"dark_marble":
			m.albedo_texture = _marble(Color(0.16, 0.15, 0.15), Color(0.45, 0.42, 0.4), 23)
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.3
			m.roughness = 0.3
		"wall":
			m.albedo_texture = _damask()
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.5
			m.roughness = 0.9
		"wood":
			m.albedo_color = Color(0.2, 0.11, 0.06)
			m.roughness = 0.55
		"ceiling":
			m.albedo_color = Color(0.11, 0.07, 0.05)
			m.roughness = 0.8
		"gold":
			# Indoors there is no sky to reflect, so fully metallic gold looks black;
			# keep it part-metallic with a faint warm glow so it reads as gilded.
			m.albedo_color = Color(0.78, 0.55, 0.22)
			m.metallic = 0.45
			m.roughness = 0.35
			m.emission_enabled = true
			m.emission = Color(0.9, 0.6, 0.2)
			m.emission_energy_multiplier = 0.05
		"gold_glow":
			m.albedo_color = GOLD
			m.emission_enabled = true
			m.emission = GOLD
			m.emission_energy_multiplier = 2.5
		"velvet":
			m.albedo_color = Color(0.45, 0.04, 0.07)
			m.roughness = 1.0
		"lamp":
			m.albedo_color = Color(1.0, 0.85, 0.6)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.8, 0.55)
			m.emission_energy_multiplier = 4.0
		_:
			m.albedo_color = Color.MAGENTA
	_cache[name] = m
	return m


## A random oil-painting-ish canvas (blurry colour fields), for picture frames.
static func painting(seed: int) -> Material:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var palettes := [
		[Color(0.15, 0.22, 0.18), Color(0.55, 0.45, 0.25), Color(0.75, 0.6, 0.35)],  # landscape
		[Color(0.08, 0.06, 0.05), Color(0.45, 0.25, 0.15), Color(0.85, 0.7, 0.55)],  # portrait
		[Color(0.1, 0.15, 0.3), Color(0.35, 0.4, 0.55), Color(0.8, 0.75, 0.6)],      # seascape
		[Color(0.25, 0.05, 0.05), Color(0.6, 0.2, 0.1), Color(0.9, 0.6, 0.3)],       # battle
	]
	var pal: Array = palettes[rng.randi() % palettes.size()]
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.03
	noise.fractal_octaves = 3
	var size := 48
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var v := clampf(n + (float(y) / size - 0.5) * 0.6, 0.0, 1.0)
			var c: Color = (pal[0] as Color).lerp(pal[1], clampf(v * 2.0, 0.0, 1.0)) if v < 0.5 else (pal[1] as Color).lerp(pal[2], (v - 0.5) * 2.0)
			img.set_pixel(x, y, c)
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.7
	return m


static func _marble(base: Color, vein: Color, seed: int) -> Texture2D:
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = 0.012
	noise.fractal_octaves = 5
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var n := noise.get_noise_2d(x, y)
			var veins := pow(1.0 - absf(sin((x * 0.02 + y * 0.01 + n * 4.0) * PI)), 8.0)
			img.set_pixel(x, y, base.lerp(vein, veins * 0.8 + n * 0.08))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _marble_checker() -> Texture2D:
	var light := (_marble(Color(0.82, 0.8, 0.76), Color(0.55, 0.52, 0.5), 3) as ImageTexture).get_image()
	var dark := (_marble(Color(0.13, 0.12, 0.12), Color(0.38, 0.34, 0.32), 7) as ImageTexture).get_image()
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var half := size / 2
	for y in size:
		for x in size:
			var c := light.get_pixel(x, y) if ((x / half) + (y / half)) % 2 == 0 else dark.get_pixel(x, y)
			if x % half < 2 or y % half < 2:
				c = c.darkened(0.35)  # grout line
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _damask() -> Texture2D:
	# Deep red wallpaper with a faint repeating diamond pattern.
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var base := Color(0.32, 0.05, 0.07)
	for y in size:
		for x in size:
			var u := absf(float(x % 64) - 32.0) / 32.0
			var v := absf(float(y % 64) - 32.0) / 32.0
			var d := absf(u + v - 0.75)
			var pattern := 1.0 - smoothstep(0.0, 0.08, d)
			img.set_pixel(x, y, base.lerp(Color(0.48, 0.12, 0.1), pattern * 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
