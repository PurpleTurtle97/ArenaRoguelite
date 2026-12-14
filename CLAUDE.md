# Notes for AI assistants working on this project

- Engine: Godot 4.8 (since Dec 2026; was 4.2), GDScript, Forward+ renderer. No C#.
  The user's Godot lives in the project's `engine/` folder (gitignored, .gdignore'd),
  unpacked by `launcher/godot.cmd` from Downloads\Godot_v4.8-stable_win64.exe.zip.
  4.8 has: native FBX import, SkeletonModifier3D, TwoBoneIK3D, RetargetModifier3D.
- Keep everything as text: prefer scripts and .tscn files over editor-only setup.
- Static typing in GDScript (`var x := ...`, typed function signatures).
- Player origin is at the feet. Forward is -Z. Character meshes use render layer 2
  (hidden from the first-person camera).
- Main scene: `scenes/gallery.tscn` (the Collector's Labyrinth). `scenes/main.tscn` is the old
  arena, kept as a test range (`scripts/arena.gd`, drones, spawner) for `tests/smoke_test.gd`.
- Dungeon: `scripts/dungeon/gallery_generator.gd` builds a floor in code (grid of rooms, CELL 28 m,
  corridors 5 m wide x 5 m high). Rooms dict: cell -> {center, hw, hd, height, links}.
  `next_waypoint(from, to)` gives enemies a route through rooms. Nodes with moving physics parts
  (the vault's AnimatableBody3D doors) must be positioned BEFORE add_child.
- Theme: the user chose "The Collector's Labyrinth" (heroes from many worlds in a god's maze-museum;
  floors = museum wings). Hero roster will have varied vibes; the arena must not use any one
  hero's colours. No space/cyberpunk. No on-screen difficulty meter (user's call).
- Run: 5 floors, 2 keys + 2 chests per floor (`gallery_run.gd` exports). Items in `items.gd`.
- Indoors there's no sky to reflect: fully metallic materials look black, keep metallic low.
- Interactables: any node (or ancestor of the hit collider) with `interact()` and
  optionally `get_prompt() -> String` works with the player's E key.
- Layout: `scripts/player/` (visuals), `scripts/weapons/`, `scripts/enemies/`, `scripts/fx/`
  (Sfx/Fx static helpers, use via `const X = preload(...)`, no class_name), `scripts/ui/`.
  Planned: `data/items/` (one resource per item).
- Layers: never write bare numbers. `const L = preload("res://scripts/core/layers.gd")`
  -> L.PHYS_WORLD / L.PHYS_PLAYER / L.PHYS_ENEMY (bits 1/2/4), L.RENDER_BODY (2, third-person
  body) / L.RENDER_VIEWMODEL (3, first-person), L.VIS_* = the matching VisualInstance3D bits.
- Structure (scalable parts):
  - Abilities extend `scripts/abilities/ability.gd` (display_name, key_label, hud_order,
    cooldown, cooldown_left, is_ready(), hud_state()). They join group "abilities"; the HUD
    builds one box per ability on the player, sorted by hud_order. A new ability = a new
    script + a node on the player; no HUD edits.
  - player.gd = movement/input/glue. Child components: `scripts/player/components/camera_fx.gd`
    (view height, FOV, roll, kick, shake, camera mode) and `health.gd` (damage, regen,
    respawn). The player keeps forwarding methods (add_shake, add_kick, fov_punch,
    take_damage, is_invulnerable) and the health vars/signals, so callers don't change.
  - Character models load through `scripts/core/character_model.gd` (CharacterModel.instantiate):
    Godot 4.8's importer leaves MeshInstance3D.skeleton EMPTY on skinned meshes, which makes
    them silently not draw. The loader links them. The smoke test checks this.
  - First-person meshes (render layer L.RENDER_VIEWMODEL) draw over the world, like other
    shooters: `scripts/core/viewmodel_render.gd` (ViewmodelRender.apply(node) /
    material_for(mat)) swaps their materials for shaders that squeeze DEPTH toward the
    camera, so walls never cut through the hands. Call apply() on any new first-person
    mesh. Viewmodel meshes must not cast shadows. `ViewmodelRender.enabled = false` turns
    it off for A/B films (tests/film/film_facewall.gd, film_wallhug.gd).
- Damage interface: anything with `take_damage(amount, from: Vector3, knockback)` can be hit.
  Enemies also take `apply_pull(velocity)` each frame from Magnetize fields; enemy bolts are in
  group "enemy_bolts" (with `pull_toward`), player balls in "magnet_balls".
- The user plays with Godot 4.8 (engine/ folder). Older-version workarounds are no longer needed.
- New models/sounds: import locally with `godot --headless --import --path .`, ship the
  `*.import` files (and any textures the importer extracts next to a .glb), and bump
  IMPORT_STAMP in `launcher/godot.cmd`: the launcher then re-imports on the user's PC
  (`--headless --import`, log in import_log.txt) on the next Play.
- Make one feature at a time; keep the game runnable after every change.
- After any change, run `godot --headless --path . --script res://tests/smoke_test.gd`
  and extend it with checks for new features.
- Player look: Meshy "Void Sentinel" (assets/meshy/void_sentinel.glb, 1.8 m, faces +Z so it is
  rotated PI). One mesh "Mesh_0", skeleton at SmartRigArmature/Skeleton3D, Mixamo bones named
  mixamorig_* (e.g. mixamorig_RightForeArm). In-place animations: Combat_Stance, Running,
  Walking, Walk_Backward, Regular_Jump, Roll_Dodge, Hit_Reaction, dying_backwards,
  mage_soell_cast_3 (sic). No strafe clips: the body yaws toward the movement direction.
  First person hides the rest of the body by overriding every non-arm bone to a zero-scale
  pose inside the shoulder (read ALL global poses before setting any override).
  Glow map: assets/meshy/void_sentinel_emission.png (purple areas of the texture),
  emission operator MULTIPLY. Gauntlet sphere positions: SLOT_OFFSETS in sentinel_body.gd.
- Clip library: Quaternius Universal Animation Library 1+2 (CC0, UE-mannequin skeleton) in
  assets/animations/ual/, baked onto the Void Sentinel skeleton by `tools/bake_ual.gd`
  (world-space rotation retarget with rest-direction alignment, hips scaled) into
  assets/animations/ual_sentinel.res. Load it with CharacterModel.add_clip_library(anim)
  and play "ual/<clip>" (Sprint, Jog_Fwd, Slide, Slide_Start, NinjaJump_Idle, Punch_Jab,
  Spell_Simple_Shoot, Crouch_Idle, Roll, Hit_Knockback, ...: 84 clips; "_Loop" suffixes are
  dropped by the importer). Re-bake: `godot --headless --path . --script res://tools/bake_ual.gd`.
  Check a clip with tests/film/compare_ual.gd (mannequin vs our model side by side).
  Used by: third-person body states, first-person sprint arms (RUN_ANIM), slide leg angles.
  Library clips are in-place; at 1x Jog ~4.5 m/s and Sprint ~6.5 m/s look right.
- Wall-run hand (sentinel_viewmodel.gd): the first-person shoulder is ~0.5 m from the wall,
  beyond arm reach, so _wall_reach_shift() moves the arm toward the wall by the shortfall.
  Hand: palm flat on the wall, fingers ahead (Mirror's Edge). Arms draw over the world, so
  contact cues are added: a soft Decal shadow under the palm + a dust puff on plant.
  User feedback: the hand "looked pushed into the wall" without those cues.
- Arm collision: ArmRig.keep_off_planes(side, planes) runs after posing both arms every frame
  (planes = short raycasts left/right/ahead from the camera, sentinel_viewmodel _near_walls):
  any forearm/hand/fingertip point inside a wall (with skin thickness) swings the whole arm
  about the shoulder away from it - keeps the pose shape. Fixed the left arm swinging through
  the wall when a wall run ends (up to 11 cm before). Wrist IK uses a swing-twist split: the
  roll goes into the forearm, the wrist only bends (<= 45 deg) - no pinched "bent back" wrist.
  Check: tests/film/wall_clip_check.gd skins the drawn arm mesh and reports any skin behind
  the wall (RESULT PASS if < 1 cm), left and right wall runs, five look directions.
- Slide legs (slide_legs.gd): thighs-down mesh playing ual/Slide_Start -> ual/Slide, hips
  anchored under and behind the camera (legs come up from the bottom edge: "attached");
  legs tipped each frame so the lead foot stays >= lead_view_degrees below eye level but
  never under the floor. Lead leg sits centre-left (right of it is hidden by the gauntlet).
  User feedback history: knees-only shins "don't look attached"; full hips "too much body".
- More models can come from Meshy (the user's account). Its API is api.meshy.ai.
- Old look (unused): KayKit Rogue_Hooded (assets/kaykit), recoloured via magneto_ninja_texture.png.
- Character building is separate from level design (user's call). Main scene is the Training
  Ground (`scenes/training.tscn`); the dungeon opens from `Play dungeon.bat`.
- Progression: `scripts/progression/progression.gd` (child of Player, group
  "player_progression"; enemies call add_xp on death). Upgrades are data in
  `magneto_upgrades.gd` (tiers: 1 always, 2 after 2 picks in branch, 3 = keystone after 4).
  `reset()` restores the stats listed in GAUNTLET_STATS / MAGNETIZE_STATS and
  Magnetized.reset_defaults(). Tests set `auto_offer = false` so no card screen pauses them.
- Magnetized passive: child node "Magnetized" on enemies, static tuning vars in magnetized.gd.
  Enemies scale movement by `speed_mult()` (slows / Lodestone Lock).
- Spawn enemies by setting `position` BEFORE add_child (a body added at the origin and moved
  afterwards can overlap others there). Enemies have platform_floor_layers = world only.
- Bindings (user's choice): LMB balls, RMB/Q Magnetize, E Lodestone Tether (movement),
  R Lodestar (ultimate, hold to charge, R again to detonate), F interact. Recall was removed on purpose.
- Import new assets with `godot --headless --editor --quit-after 2000 --path .`
  (plain --quit can abort the scan before new files are imported).
- Look: "stylized realism". Effects are layered from `scripts/fx/vfx.gd` (textured sparks,
  glow, smoke, light flash, heat-haze shockwave, scorch decal, electric arcs, debris, energy
  shader). `Fx.burst` routes through `Vfx.impact`. Feel: `scripts/fx/juice.gd` (hitstop,
  flash, colour fringe); player has add_shake / add_kick / fov_punch; arm motions go through
  `player.hand("throw_motion" | "yank" | "begin_charge" | "set_charge" | "end_charge" |
  "release_punch" | "land")`. Tests set `Juice.hitstop_enabled = false`.
- Springs are stepped at <= 1/120 s so a slow frame can't blow them up (NaN transforms).
- First-person arm animations are hand-keyed on the rig's bones in
  `scripts/player/sentinel_viewmodel.gd` (ARM ANIMATIONS: poses are named controls like
  curl/spread/thumb/wrist/elbow; one-shot animations are [time, pose] lists; sprint pump and
  Lodestar grip are built in `_current_pose`). Bone axes on this rig: fingers curl on +X,
  wrist bends back (palm forward) on -X, thumb tucks on +X and splays on -Z, elbow bends on
  forearm +X. Full-body clips (Running etc.) drop the hand out of a first-person view.
- Levels / skill trees are OFF for now (Progression.enabled = false; the user isn't sure they
  belong in this game). Code and tests (which set enabled = true) are kept.
- Lodestar (R) does NOT use your balls (user: needing them made play rigid). Shooting or charging
  R interrupts sprint briefly (player.interrupt_sprint). Shot anim is a fist jab (balls launch off
  the forearm); sprint shows both arms via the Running clip, peeking in at the top of each stride.
- Arm rig module: `scripts/player/arm_rig.gd` (reusable). Standard techniques, not hand-tuned axes:
  hand poses blend per finger between authored snapshots (open / fist frames taken from the
  model's own clips, see HAND_POSES in sentinel_viewmodel.gd) like VR hand posers; joints get
  offsets; analytic two-bone IK with pole vector + palm orientation plants hands on surfaces.
  Wall run: viewmodel raycasts from just ahead of the shoulder to the wall (_physics_process)
  and IKs the near hand flat onto the hit point (tunables wall_reach_ahead / wall_hand_height).
  Verify arm changes by filming the REAL game loop (--fixed-fps), not by driving the arm.
- Slide: scripts/player/slide_legs.gd (added to the Player in code). First-person legs-only mesh
  (knees down only - user: "way too much body") posed with arm_rig LEG_LIMBS two-bone IK into a
  Deadlock-style hip slide (both knees bent, tilted; springy kick-out, swing on turns, wobble),
  feet on the real floor; slide_start / slide_loop (volume+pitch follow speed) / slide_end
  sounds; heel dust; camera roll slide_tilt_degrees in player.gd. Tunables are exports on SlideLegs.
- Momentum (player.gd _move_horizontal): above top speed, extra speed bleeds off slowly
  (momentum_decay_ground / _air) and is steerable; no input on the ground stops fast. Slides start
  from any speed >= slide_min_speed (no sprint needed), also on landing with crouch held, and last
  while still fast.

## Theme and stages (Dec 2026)
- Theme: a climb from the lowlands to the top of the Time Keeper's colossal tower; 5 stages
  (Lowlands, Buttress Town, Terraces, Shattered Span, Clockface) on the outside of/around the
  tower; time gets stranger as you climb. Not a story game - the tower on the horizon is the goal.
- Stages are wide and movement-based; NOT every character has a grapple, so every high route
  must also be reachable by updraft vents (scripts/stages/vent.gd), stairs or wall runs.
- Objective per stage: ring the bell (scripts/stages/bell_pull.gd) -> hold a 24 m ring for 60 s
  with boosted spawns -> frozen-debris stair -> exit gate. Target 6-8 minutes per stage.
- Lowlands = scenes/lowlands.tscn ("Play Lowlands.bat"). Built entirely in code:
  lowlands_layout.gd (pure data: heights, paint, routes - read by everything),
  lowlands.gd (terrain, water, sky, tower, nav answers for enemies/director),
  lowlands_dressing.gd (ruins, bell tower, boardwalks, vents, nature, props, chests),
  lowlands_run.gd (the objective/run). Director: scripts/stages/open_director.gd.
- Reusable stage kit: terrain.gd (chunked heightmap + HeightMapShape3D), ruins.gd (walls, real
  arches via arch(), aqueduct, pillars, houses, stairs), nature.gd (procedural rocks, dead trees),
  foliage.gd (MultiMesh grass/reeds, coloured from the ground texture), props.gd (Poly Haven
  scans by part, collision cached per part, dense scans get box collision), texture_sets.gd,
  shaders/terrain|stone|water.gdshader (stone: triplanar, moss on top, grime at ground_y
  instance uniform, AO in mortar).
- Assets: assets/stages/textures/<Id>/<Id>_1K-JPG_*.jpg (ambientCG) and
  assets/stages/models/<id>/<id>_1k.gltf (Poly Haven). NormalGL .import files need
  compress/normal_map=1. The workspace can't reach those sites; they come via the browser.
- Tests: tests/lowlands_test.gd (spawn, chests, director points, vents, bell -> hold -> climb ->
  exit). Stills: tests/film/stage_shots.gd (env STAGE, SHOTS). Build-time breakdown is in
  stage.timing (keep the whole build a few seconds).
- Character look: "worn" textures baked by tools/bake_worn_sentinel.py (cloth weave, leather
  wraps, chipped plates, grime, faded plum dye) and applied in SentinelBody.glow_material
  (static `worn`). Suit glow is now faint (0.02-0.04): user wants grungy, less cyberpunk.
  Ability VFX/balls stay purple.

## Magneto ninja kit (reworked Dec 2026)
- LMB balls (gauntlet.gd) unchanged. E Tether unchanged.
- R = MAGNETIZE ultimate (magnetize.gd / magnetize_orb.gd): radius 8, 25 s cooldown. The field
  is a blender: `blade_count` energy blades (+ any balls shot in) whirl on two rings
  (blade_point()) at `spin_speed`, each hitting an enemy at most every `blade_hit_gap` s;
  enemies are pulled in with a sideways `swirl`. R again detonates. Control keystone
  SHREDDER (+2 blades, blade hits Magnetize) replaced Convergence.
- RMB/Q = MAGNET KUNAI (magnet_kunai.gd / kunai.gd): 3 charges; kunai stick into enemies
  (damage + Magnetized stack) or surfaces; with all 3 out, RMB pulls them to their middle,
  dragging stuck enemies (apply_pull), then a collision blast (base + per enemy slammed).
  Then they fly home and the charges return after `cooldown` (6 s). `linger` 10 s auto-recall.
- Lodestar (lodestar.gd, lodestar_ball.gd) and railgun*.gd are RETIRED: off the player,
  safe to delete. sentinel_viewmodel.gd still has unused Lodestar charge animations.
- Direction: one playable character per era (this ninja = the far-future one).


## Day cycle and dark-energy look (Dec 2026)
- scripts/stages/day_cycle.gd: a stage runs dawn -> dusk over `day_length` (420 s). It drives the sun, sky, fog, exposure and the tower clock hands. At dusk it emits `dusk`, and lowlands_run.gd rings the bell by itself. Ringing early calls rush_to_dusk(5 s). Stills at a time of day: tests/film/stage_shots.gd with TOD=0,0.5,1.
- Magnet effects use a black core with a violet rim, not plain additive glow: Vfx.void_mat(rim_color), Vfx.dark_trail(), Vfx.dark_puff(). The orb is a little black hole (void core plus distortion lens); the field shell is a dark bubble; blades and kunai are dark matter with violet edges; balls are black chrome.
- Kunai are about 1 m long and stick in by the tip, with a violet halo. Sounds are assets/sounds/kunai_throw|stick|pull|crash.wav, synthesized by tools/synth_kunai.py.

## Relics (Dec 2026)
- scripts/relics/: hit.gd (hit kinds: Hit.deal(enemy, dmg, from, kb, Hit.PRIMARY/ABILITY/ULTIMATE/RELIC/STATUS)), status.gd (Bleed/Burn/Daze, shared by every character), relic_db.gd (all relics, rarities, rolls), relic_bag.gd (the player's "Relics" node: every effect and hook, plus its HUD row, Tab list and toasts), relic_choice.gd (choose-1-of-N screen), relic_shrine.gd (reliquary / trial / sword / pedestal sites).
- Hooks are character-agnostic. Any new character's weapon must deal damage through Hit.deal with a kind, and abilities must start cooldowns with start_cooldown(). Mark the ultimate with is_ultimate.
- Proc rule: RELIC and STATUS damage never trigger relics. A duplicate tempers a relic (tier I to III, x1/1.5/2).
- Lowlands template: relic sites at fixed spots (lowlands_run.gd RELIC_SITES); chests give a Worn relic; after the bell hold you choose 1 of 3 Cursed relics. Training ground: press L to choose a relic.
- Off for now (flag "off" in relic_db): Tally Stick, Sundial of the Damned, Papal Indulgence (they need levels / later eras).
- Tests: tests/relics_test.gd. Stills: tests/film/relic_shots.gd (slow: renders the Lowlands).

## HUD (Dec 2026)
- Per-character HUD themes. The player's `hud_theme` (player.gd export, default "neon") picks scripts/ui/themes/<name>_theme.gd. hud.gd holds the logic and the theme builds the widgets (contract in hud.gd's header). "neon" (ninja, futuristic) uses SDF canvas shaders: a slanted segmented health bar with a cyan barrier strip, chamfered glass ability slots with a radial sweep, eased values, a bottom scrim and the Inter Display font (assets/fonts, OFL), which becomes the game-wide default font. "relic" (medieval) is the older iron-and-parchment look.
- The original HUD (now the relic theme) drew everything in code: relic row (bottom left, rarity frames, tier marks, pop on pickup), health bar (heart that beats when low, 25-HP ticks, damage trail, gold barrier from the relic bag), ability slots (bottom centre; icon, shrinking recharge cover, countdown, key badge, ready flash; the ultimate is bigger and gold), shot orbs under the crosshair, hit marker, hurt/low-health vignette, and the Tab relic list.
- Icons: assets/ui/icons/*.png, drawn by tools/draw_icons.py (cairo). A relic's icon is relic_<id>.png; an ability's is its `icon` export, else ability_<display_name>.png.
- Stills: tests/film/hud_shot.gd.
- Pause (Esc, handled by hud.gd): the tree pauses and the mouse is freed. Hovering an ability slot or relic shows a tooltip (name; key and cooldown, or rarity, build and tier; description). Abilities carry `description`. The primary weapon shows on the bar through group "hud_slots" plus hud_state(), here the gauntlet ("MAGNET SHOT", LMB, no cooldown).
- Relics show ERA and RARITY (relic_db.gd ERAS and label()), with no build labels: the player works out synergies. Every relic has "era" (default "medieval", era I). The neon relic tile shows the era numeral top-left.
- Dec 14 balance: slower base character (walk 5.8, sprint 9, slide boost 13; gauntlet fire_interval 0.26, return_speed_mult 0.8) so relics and trees provide the speed. The gauntlet has `attack_speed` (fire rate and return speed), which the relic bag sets on any player child with that stat (Archer's Bracer, Knight's Banner). New relics: Archer's Bracer (Worn, +15% attack speed) and Rosary of the Fallen (Gilded, each kill takes 5% of full cooldowns off). Cockerel became Lark's Feather: +20% move speed in the morning only, id still "cockerel".
