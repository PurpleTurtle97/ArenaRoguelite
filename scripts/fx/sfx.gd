extends RefCounted
## Fire-and-forget sound helpers.
## Use:  const Sfx = preload("res://scripts/fx/sfx.gd")  then  Sfx.play_3d(self, stream, pos)


static func play_3d(context: Node, stream: AudioStream, pos: Vector3, volume_db := 0.0, pitch_jitter := 0.08) -> void:
	if stream == null or context == null or not context.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db
	p.unit_size = 8.0
	p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	context.get_tree().root.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
