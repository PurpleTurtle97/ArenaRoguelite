extends RefCounted
## Visual feedback helpers: floating damage numbers and particle bursts.
## Use:  const Fx = preload("res://scripts/fx/fx.gd")

const Vfx = preload("res://scripts/fx/vfx.gd")


static func damage_number(context: Node, pos: Vector3, amount: float, color := Color.WHITE) -> void:
	if context == null or not context.is_inside_tree():
		return
	var label := Label3D.new()
	label.text = str(roundi(amount))
	label.font_size = 64
	label.outline_size = 16
	label.pixel_size = 0.008
	label.modulate = color
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	context.get_tree().root.add_child(label)
	var start := pos + Vector3(randf_range(-0.3, 0.3), 0.0, randf_range(-0.3, 0.3))
	label.global_position = start
	var tw := label.create_tween().set_parallel(true)
	tw.tween_property(label, "position:y", start.y + 1.2, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(label, "modulate:a", 0.0, 0.45).set_delay(0.3)
	tw.chain().tween_callback(label.queue_free)


static func burst(context: Node, pos: Vector3, color: Color, amount := 24, speed := 6.0,
		size := 0.12, lifetime := 0.5, with_light := true) -> void:
	# Layered impact (textured sparks + glow + light, smoke for big ones): see vfx.gd.
	Vfx.impact(context, pos, color, amount, speed, size, lifetime, with_light)
