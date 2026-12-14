# Arena Roguelite (prototype)

First-person roguelite in the spirit of Risk of Rain, built with Godot 4 and AI.

**The Collector's Labyrinth:** heroes from different worlds are pulled into a bored god's
endless maze-museum. Each run is 5 procedurally generated floors. Find the 2 Curator's Keys
to unseal the vault door, open the chests for items, and fight the exhibits that come to life.
Dying starts a new run; clearing floor 5 wins.

Double-click **Play.bat** to open the **Training Ground**: a big open space with a constant,
growing crowd of enemies, for testing the character and builds. Ability cooldowns are off there. **Play dungeon.bat** opens the
5-floor dungeon. **Play test range.bat** opens the old small arena.

**Character building (switched off for now):** kills give XP. Each level-up pauses the game and offers 3 upgrade cards
from the magneto-ninja's skill trees - click one or press 1 / 2 / 3. Hold Tab to see your build.

- **Barrage** (the balls): faster fire, harder hits, faster returns; then Ricochet, Pierce,
  a 4th ball; keystone **Satellites** (loaded balls orbit you and shred what they touch).
- **Field** (Magnetize): bigger, longer, faster recharge, stronger pull; then Overload,
  Reflection (swallowed bolts fired back), Feedback (kills refund cooldown); keystone
  **Singularity** (the burst leaves a second orb behind).
- **Control** (Magnetized crowd control): longer stacks, slows, stronger orb pull; then
  Lodestone Lock (root at max stacks), Attraction (Magnetized enemies drift together),
  +1 max stack; keystones **Vortex** (hit a max-stack enemy to suck every Magnetized enemy
  into it, then it pops) and **Convergence** (fire the Lodestar into your Magnetize orb: the
  field grows 60% and pulls harder, and its detonation becomes a mega blast with the
  Lodestar's damage added).

Small upgrades are always available; a branch's mid tier unlocks after 2 picks in it and
its keystone after 4.

**Passive - Magnetized:** every ball hit puts a stack on the enemy (up to 3, shown as little
purple orbs circling it; they fade after 5 s without hits). Magnetized enemies are pulled harder
by Magnetize and take extra damage from returning balls.

## Run it

1. Put **Godot_v4.8-stable_win64.exe.zip** (the standard Windows build from godotengine.org)
   in your Downloads folder.
2. Double-click **Play.bat**. The first time, it unpacks Godot into this folder's `engine\`
   and imports the assets (about a minute), then starts the game.
3. To edit, use **Open in Godot editor.bat** (same Godot).

## Controls

| Key | Action |
|---|---|
| W A S D | Move |
| Mouse | Look |
| Mouse front side button (or Shift) | Sprint (hold) |
| Mouse back side button (or C / Ctrl) | Crouch (hold); while sprinting it starts a slide - jump out of it to keep the speed |
| Space | Jump. In the air next to a wall you stick and run along it for a moment; Space again kicks off it (up to 3 wall jumps before you land) |
| Left mouse (hold) | Fire a magnet ball (3 slots on the gauntlet) |
| Right mouse (or Q) | Magnetize: throw a magnetic orb that drags enemies in, swallows enemy bolts and damages everything inside (12 s cooldown). Balls you shoot into it get magnetized: each one pulses the field for normal ball damage when it reaches the core, then circles it. Right click again to detonate: a big burst, bigger for every ball inside, and the balls fly back to you. Left alone it bursts the same way after 6 s |
| E | Lodestone Tether: fire a magnetic line and get yanked to the wall, enemy (which gets a Magnetized stack) or your own Magnetize orb (slings you through it). Jump or E again to let go early and keep your speed. 5 s cooldown |
| R (hold, release) | Lodestar (ultimate): hold to fuse every loaded ball into one huge magnetic ball (it grows as you charge, up to 1 s), release to launch it. It flies fairly slowly, dragging every enemy nearby in and along with it and grinding the ones it touches. It detonates in a huge explosion when it hits something, after about 2 s, or when you press R again; then your balls fly home. 20 s cooldown (none in the Training Ground) |
| F | Open the vault / a chest (or a door in the test range) |
| V | Toggle first / third person (to compare the two) |
| K / P / J | Training Ground: spawn a wave / pause spawning / clear enemies |
| Esc | Free the mouse (click to recapture) |

## What's here

- `scenes/training.tscn` – the Training Ground (main scene): `scripts/training/training_ground.gd`
  builds the space, `training_spawner.gd` keeps the crowd coming.
- `scripts/progression/` – `progression.gd` (XP, levels, the card screen, Tab build list) and
  `magneto_upgrades.gd` (the three skill trees and what each upgrade does).
- `scripts/weapons/magnetized.gd` (the passive's stacks, slows, roots, attraction) and
  `vortex.gd` (the Control keystone).

- `scenes/gallery.tscn` + `scripts/dungeon/gallery_run.gd` – the game: a run of 5 floors, keys,
  chests and items, win and death.
- `scripts/dungeon/gallery_generator.gd` – builds one floor: rooms on a grid joined by corridors,
  dressed as "The Marble Hall" (`gallery_style.gd` makes the materials in code), picks the start,
  the vault room (furthest away), key rooms (spread out) and chest rooms. Also tells enemies
  which way to walk through the rooms.
- `scripts/dungeon/key_pickup.gd`, `vault_door.gd`, `chest.gd`, `items.gd` – the objectives and loot.
- `scripts/dungeon/director.gd` – spawns enemies with credits that grow over time and per floor
  (hidden; nothing on screen).
- `scripts/enemies/statue.gd` (Living Statue: hunts you, telegraphed sword slam) and
  `bust.gd` (Haunted Bust: floats, keeps its distance, spits gold bolts), both built from
  shapes in code on top of `exhibit_enemy.gd`.
- `scripts/ui/run_hud.gd` – floor, keys, items found, banners.
- `scenes/main.tscn` – the test range: the old open arena with doors and drones.
- `scenes/player.tscn` + `scripts/player.gd` – movement, health (regenerates), both camera views.
- `scripts/player/` – the magneto-ninja's look, made with Meshy (`assets/meshy/void_sentinel.glb`):
  `sentinel_body.gd` (third-person body: run / backpedal / jump / hit animations, turns toward
  the way you move, holds the gauntlet out while firing) and `sentinel_viewmodel.gd`
  (first-person: the same model's right arm; pose, position and tilt are Inspector settings).
  The glowing balls on the gauntlet's three spheres show which slots are loaded.
  `ninja_model.gd` / `viewmodel.gd` (KayKit rogue) and `ninja_body.gd` (blocky) are older
  looks, kept but unused - point scenes/player.tscn back at them to compare.
- `scripts/weapons/` – `gauntlet.gd` (3 slots, fire), `magnetize.gd` + `magnetize_orb.gd` (Q ability) and `magnet_ball.gd`
  (fly out, hit, curve back to its slot, damaging enemies it passes through).
- `scenes/enemies/drone.tscn`, `drone.gd`, `spawner.gd` – the old drone and spawner (test range only).
- `scripts/ui/hud.gd` – health bar, ball indicators, hit marker, damage flash.
- `assets/` – Meshy "Void Sentinel" player model + glow map, KayKit hooded rogue (CC0, unused), Kenney drone model + sounds (CC0),
  generated sounds. See CREDITS.md.

## Automated checks

`tests/gallery_test.gd` plays the dungeon by itself (generation, route-finding, keys, vault,
chests and items, statue and bust attacks, the director, moving to floor 2, winning, dying).
`tests/smoke_test.gd` plays the test range (movement, crouch/slide, doors, cameras, firing,
ball return, enemies, damage, regen). Both print PASS/FAIL. Run from the project
folder (import first if models/sounds changed):

    godot --headless --editor --quit --path .
    godot --headless --path . --script res://tests/gallery_test.gd
    godot --headless --path . --script res://tests/smoke_test.gd

## Roadmap

1. ~~Movement + arena + doors~~
2. ~~Magneto-ninja primary (magnet balls), health~~
3. ~~Procedural dungeon floors, keys + vault, chests + first items, statue and bust enemies, spawn director~~
4. Proper models for the gallery and enemies (Meshy), crouch/slide/strafe animations (Mixamo)
5. Utility + special abilities; more items; shops between floors
6. More museum wings with their own looks and enemies; bosses
7. XP, level-ups and a skill tree
