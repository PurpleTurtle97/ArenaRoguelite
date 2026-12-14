extends SceneTree
func _initialize() -> void:
	for p in OS.get_environment("SCRIPTS").split(","):
		var s = load(p)
		print(p, " -> ", "OK" if s and s.can_instantiate() else "FAIL")
	quit()
