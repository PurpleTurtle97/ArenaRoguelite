"""Bake the "worn" look for the Void Sentinel (the magneto ninja).

Run from the project root:  python3 tools/bake_worn_sentinel.py

Input: the Meshy textures in assets/meshy/ (albedo Image_0, metal/rough Image_1, normal
Image_2) and ambientCG CC0 sets in assets/stages/textures/ (Fabric062 woven cloth,
Leather026). Output: assets/meshy/worn/sentinel_worn_{albedo,orm,normal}.png.

What it does, in the atlas (UV) space so nothing swims when the character animates:
  - cloth (non-metal) areas get a woven fabric pattern, darker earthy wool colour, frayed
    lighter fibres, and high roughness
  - mid-metal areas (straps, wraps) get leather grain
  - armour plates keep their metal but are dulled, scratched and chipped at the edges
  - everything gets grime: dark build-up in crevices (from the normal map's curvature),
    dust patches, and a colour shift away from neon purple to dyed, faded violet-grey
"""
import numpy as np
from PIL import Image, ImageFilter

M = "assets/meshy/"
T = "assets/stages/textures/"
OUT = "assets/meshy/worn/"
N = 2048
rng = np.random.default_rng(7)


def load(p, mode="RGB", size=N):
    return np.asarray(Image.open(p).convert(mode).resize((size, size), Image.LANCZOS), dtype=np.float32) / 255.0


def tile(img, reps):
    """Tile a texture `reps` times across the atlas."""
    t = Image.fromarray((img * 255).astype(np.uint8)).resize((N // reps, N // reps), Image.LANCZOS)
    a = np.asarray(t, dtype=np.float32) / 255.0
    big = np.tile(a, (reps + 1, reps + 1, 1) if a.ndim == 3 else (reps + 1, reps + 1))
    return big[:N, :N]


def noise(scale, octaves=4, seed=0):
    """Smooth value noise, 0..1, feature size ~ N/scale."""
    r = np.random.default_rng(seed)
    out = np.zeros((N, N), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        s = int(scale * 2 ** o)
        small = Image.fromarray((r.random((s, s)) * 255).astype(np.uint8))
        out += amp * np.asarray(small.resize((N, N), Image.BICUBIC), np.float32) / 255.0
        tot += amp
        amp *= 0.5
    return out / tot


def lum(c):
    return c[..., 0] * 0.3 + c[..., 1] * 0.59 + c[..., 2] * 0.11


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


alb = load(M + "void_sentinel_Image_0.jpg")
mr = load(M + "void_sentinel_Image_1.jpg")
nrm = load(M + "void_sentinel_Image_2.png")
metal = mr[..., 2]
rough = mr[..., 1]

cloth = 1.0 - smooth(0.18, 0.4, metal)          # woven cloth
leather = smooth(0.2, 0.4, metal) * (1.0 - smooth(0.5, 0.7, metal))
plate = smooth(0.5, 0.7, metal)

# --- Colour: pull the neon purple down into a faded dye, warm the greys a little ------
l = lum(alb)[..., None]
grey = np.concatenate([l * 1.04, l * 1.0, l * 0.94], axis=2)       # slightly warm grey
purple = np.clip((alb[..., 2] - alb[..., 1]) * 2.5, 0, 1)[..., None]  # where it was purple
dye = np.concatenate([l * 0.95 + 0.05, l * 0.66 + 0.025, l * 0.9 + 0.05], axis=2)  # faded plum dye
col = grey * (1 - purple) + dye * purple
col = col * 0.92 + 0.025

# --- Cloth: woven pattern + fibres ---------------------------------------------------------
fab = load(T + "Fabric062/Fabric062_1K-JPG_Color.jpg", size=1024)
fab_n = load(T + "Fabric062/Fabric062_1K-JPG_NormalGL.jpg", size=1024)
fab_r = load(T + "Fabric062/Fabric062_1K-JPG_Roughness.jpg", "L", size=1024)
REPS = 14
fab_t = tile(fab, REPS)
fab_nt = tile(fab_n, REPS)
fab_rt = tile(fab_r, REPS)
weave = lum(fab_t)
weave = (weave / max(weave.mean(), 1e-3))[..., None]           # detail around 1.0
wool = np.array([1.12, 1.0, 0.84], np.float32)                  # warm the cloth toward brown wool
cloth_col = (col * wool + 0.012) * (0.6 + 0.4 * weave)
fray = (noise(180, 2, 3) > 0.72).astype(np.float32) * noise(40, 3, 4)
cloth_col += fray[..., None] * 0.05
col = col * (1 - cloth[..., None]) + cloth_col * cloth[..., None]

# --- Leather on wraps / straps -------------------------------------------------------------
lea = load(T + "Leather026/Leather026_1K-JPG_Color.jpg", size=1024)
lea_n = load(T + "Leather026/Leather026_1K-JPG_NormalGL.jpg", size=1024)
lea_t = tile(lea, 10)
lea_nt = tile(lea_n, 10)
grain = (lum(lea_t) / max(lum(lea_t).mean(), 1e-3))[..., None]
leather_col = (col * 0.7 + np.array([0.2, 0.14, 0.09], np.float32) * 0.3) * (0.7 + 0.3 * grain)
col = col * (1 - leather[..., None]) + leather_col * leather[..., None]

# --- Grime: crevices (curvature from the normal map), dust, scratches --------------------
nx = nrm[..., 0] * 2 - 1
ny = nrm[..., 1] * 2 - 1
curv = np.abs(np.gradient(nx, axis=1)) + np.abs(np.gradient(ny, axis=0))
curv = np.asarray(Image.fromarray(np.clip(curv * 40 * 255, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(3)), np.float32) / 255.0
cavity = np.clip(curv, 0, 1)
dirt = noise(6, 5, 11)
col *= (1.0 - 0.45 * cavity * (0.5 + dirt))[..., None]                      # dark build-up in creases
dust = smooth(0.62, 0.85, noise(10, 5, 12))[..., None] * 0.2
col = col * (1 - dust) + np.array([0.42, 0.38, 0.31], np.float32) * dust        # dust patches
# Plates: dull, scratched, chipped edges show bare lighter metal.
scratch = (noise(300, 1, 13) > 0.86).astype(np.float32) * (noise(20, 2, 14) > 0.55)
edge = smooth(0.25, 0.6, cavity) * (noise(30, 3, 15) > 0.5)
bare = np.clip(scratch * 0.6 + edge * 0.8, 0, 1) * plate
col = col * (1 - bare[..., None]) + np.array([0.48, 0.46, 0.43], np.float32) * bare[..., None]
col = np.clip(col, 0, 1)

# --- ORM (glTF layout: R occlusion, G roughness, B metallic) ------------------------------
r_new = rough.copy()
r_new = r_new * (1 - cloth) + np.clip(0.82 + fab_rt * 0.15, 0, 1) * cloth
r_new = r_new * (1 - leather) + 0.68 * leather
r_new = np.clip(r_new + plate * (0.18 + dirt * 0.15) - bare * 0.25, 0.05, 1)
m_new = np.clip(metal * 0.8 * (1 - cloth) + bare * 0.2, 0, 1)
occ = np.clip(1.0 - cavity * 0.6, 0, 1)
orm = np.stack([occ, r_new, m_new], axis=2)

# --- Normal: blend fabric / leather detail into the model's normal (UDN blend) ------------
def udn(base, det, w):
    b = base * 2 - 1
    d = det * 2 - 1
    out = np.stack([b[..., 0] + d[..., 0] * w, b[..., 1] + d[..., 1] * w, b[..., 2]], axis=2)
    out /= np.linalg.norm(out, axis=2, keepdims=True) + 1e-6
    return out * 0.5 + 0.5

n_new = udn(nrm, fab_nt, cloth * 0.9)
n_new = udn(n_new, lea_nt, leather * 0.8)

import os
os.makedirs(OUT, exist_ok=True)
Image.fromarray((col * 255).astype(np.uint8)).save(OUT + "sentinel_worn_albedo.png")
Image.fromarray((orm * 255).astype(np.uint8)).save(OUT + "sentinel_worn_orm.png")
Image.fromarray((n_new * 255).astype(np.uint8)).save(OUT + "sentinel_worn_normal.png")
print("cloth %.2f leather %.2f plate %.2f" % (cloth.mean(), leather.mean(), plate.mean()))
