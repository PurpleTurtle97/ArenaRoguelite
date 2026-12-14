extends RefCounted
## Loads a rigged character model (.glb / .fbx scene) for use in game code.
## Every script that shows a character (first-person arms, slide legs, third-person
## body) goes through here, so import quirks are fixed once:
##  - Godot 4.8's importer leaves MeshInstance3D.skeleton empty on skinned meshes
##    (4.2 set it to ".."). An unlinked skinned mesh doesn't draw, so link each one
##    to its skeleton (its parent, or the first Skeleton3D in the model).

static func instantiate(scene: PackedScene) -> Node3D:
	var model := scene.instantiate() as Node3D
	if model == null:
		return null
	var first_skel: Skeleton3D = null
	for s in model.find_children("*", "Skeleton3D", true, false):
		first_skel = s
		break
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin == null or not mi.skeleton.is_empty():
			continue
		if mi.get_parent() is Skeleton3D:
			mi.skeleton = NodePath("..")
		elif first_skel:
			mi.skeleton = mi.get_path_to(first_skel)
	return model


## The shared clip library (Quaternius Universal Animation Library, baked onto the
## player model's skeleton by tools/bake_ual.gd). Clips play as "ual/<name>".
const LIBRARY_NAME := "ual"
const LIBRARY_PATH := "res://assets/animations/ual_sentinel.res"


## Adds the shared clip library to a model's AnimationPlayer (once).
static func add_clip_library(anim: AnimationPlayer) -> void:
	if anim and not anim.has_animation_library(LIBRARY_NAME):
		anim.add_animation_library(LIBRARY_NAME, load(LIBRARY_PATH))
