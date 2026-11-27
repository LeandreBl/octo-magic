extends SceneTree
## Frames of the intro film (game/intro.gd): needs a display (xvfb-shot).
##   godot --audio-driver Dummy --path . --script tests/shot_intro.gd -- out.png 3.0 12.5 ...
## out_<t>.png at each time t (s); with no time, one frame per shot, mid-way.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var main: Node = load("res://game/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	for n in main.get_children():
		if n is Node3D and n.has_method("finish"):
			n.finish()  # the first launch's, played by the UI
	main.get_node("UI").visible = false  # the menus
	var intro: Node = load("res://game/intro.gd").new()
	intro.main = main
	main.add_child(intro)
	intro.set_process(false)  # its clock: the shots set the time
	intro.set_process_input(false)
	var times: Array = Array(args.slice(1)).map(func(a): return float(a))
	if times.is_empty():
		for id in intro.SHOTS:
			times.append((intro.starts[id] + intro.ends[id]) / 2.0)
	print("length ", intro.length, " ", intro.starts)
	for s: float in times:
		for i in 40:  # the tentacles settle, the animations run up to s
			intro.at_time(s - (40 - i) / 60.0, 1.0 / 60.0)
			await process_frame
		print("shot ", s, " mage ", intro.mage.global_position, " cam ", intro.camera.global_position, " peek ", intro.dead[0][0].global_position, " current ", intro.camera.current)
		root.get_texture().get_image().save_png(out.get_basename() + "_%05.1f.png" % s)
	quit()
