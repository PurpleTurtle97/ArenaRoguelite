extends RefCounted
## One place for every physics and render layer in the game. Use it as
##   const L = preload("res://scripts/core/layers.gd")
## and write L.PHYS_WORLD, L.VIS_VIEWMODEL, ... instead of bare numbers.

# Physics layers (bit values for collision_layer / collision_mask).
const PHYS_WORLD := 1
const PHYS_PLAYER := 2
const PHYS_ENEMY := 4

# Render layers (layer numbers for Camera3D.set_cull_mask_value).
const RENDER_BODY := 2       # third-person body: only drawn in third person
const RENDER_VIEWMODEL := 3  # first-person arms, legs and orbs: only in first person

# Render layer bits (for VisualInstance3D.layers).
const VIS_BODY := 1 << (RENDER_BODY - 1)
const VIS_VIEWMODEL := 1 << (RENDER_VIEWMODEL - 1)
