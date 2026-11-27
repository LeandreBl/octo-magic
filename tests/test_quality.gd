extends SceneTree
## Run: godot --headless --script tests/test_quality.gd  (see tests/run.sh)
## The graphics quality's levels reach the world, and the ground's tiles stay
## under Compatibility's lights per object (lamps past it go dark on a tile).

var failures := 0


func _initialize() -> void:
	var main: Node = load("res://game/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	var map: Map3D = root.find_children("*", "Map3D", true, false)[0]
	var cap: int = ProjectSettings.get_setting("rendering/limits/opengl/max_lights_per_object")
	var lights := map.find_children("*", "OmniLight3D", true, false).filter(func(l): return l.is_visible_in_tree())
	for t in map.get_children():
		if t is MeshInstance3D and t.mesh is PlaneMesh and is_equal_approx(t.mesh.size.x, Map3D.CHUNK):
			var n := lights.filter(func(l):
				var d := Vector2(maxf(0.0, absf(l.global_position.x - t.position.x) - Map3D.CHUNK / 2.0),
					maxf(0.0, absf(l.global_position.z - t.position.z) - Map3D.CHUNK / 2.0))
				return d.length() < l.omni_range).size()
			_check(n <= cap, "a ground tile at %s lit by %d lamps, over %d" % [t.position, n, cap])
	Settings.set_value("display", "quality", "low")
	_check(Quality.level == "low" and not View.world.moon.shadow_enabled, "low: no moon shadows")
	_check(map._tufts.all(func(mm): return mm.visible_instance_count == 0), "low: no grass")
	_check(Quality.amount(3) == 1 and Quality.lights(16) < 16, "low: fewer particles and lights")
	Settings.set_value("display", "quality", "high")
	_check(View.world.moon.shadow_enabled and map._tufts.all(func(mm): return mm.visible_instance_count == mm.instance_count), "high: shadows and all the grass")
	Settings.set_value("display", "quality", "auto")
	Settings.set_value("display", "auto_level", "medium")
	_check(Quality.level == "medium", "auto: the level it guessed")
	print("quality tests: ", "OK" if failures == 0 else "%d failed" % failures)
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", what)
