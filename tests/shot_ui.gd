extends SceneTree
## A screenshot of a menu screen (ui/ui.gd screens: title, shop, characters,
## multiplayer...): needs a display, `xvfb-shot` in front on a machine without one.
##   godot --audio-driver Dummy --path . --script tests/shot_ui.gd -- out.png screen=shop [frames=60]


func _initialize() -> void:
	var o := {"screen": "title", "frames": "60"}
	var args := OS.get_cmdline_user_args()
	for a in args.slice(1):
		o[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var main: Node = load("res://game/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	main.get_node("UI").show_screen(o.screen)
	for i in int(o.frames):
		await process_frame
	root.get_texture().get_image().save_png(args[0])
	quit()
