extends SceneTree
## A screenshot of a menu screen (ui/ui.gd screens: title, shop, characters,
## multiplayer...): needs a display, `xvfb-shot` in front on a machine without one.
##   godot --audio-driver Dummy --path . --script tests/shot_ui.gd -- out.png screen=shop [frames=60]
## (screen=title: as if logged in with a character, not the account form.)
## tab=Look: the shop's tab; hat=c62828: the mage's dye (look.hat).
## play=1: Play pressed on the title, the shot `frames` later (the camera's glide to the run).


func _initialize() -> void:
	var o := {"screen": "title", "frames": "60"}
	var args := OS.get_cmdline_user_args()
	for a in args.slice(1):
		o[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var main: Node = load("res://game/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if o.screen == "title":
		var online := root.get_node("Online")
		online.set("_refresh", "shot")
		online.set("character", "shot")
		online.set("characters", [{"id": "shot", "name": "Octavia"}])
	if o.has("hat"):
		root.get_node("Profile").look.hat = "#" + o.hat
		root.get_node("Profile").changed.emit()  # the portraits repaint (not set_look: no save)
	main.get_node("UI").show_screen(o.screen)
	if o.has("tab"):
		for n in root.find_children("*", "", true, false):
			if n.get_script() and n.get_script().resource_path == "res://ui/shop.gd":
				n._tab = o.tab
				n._rebuild()
	if o.has("play"):
		while main.get_node("UI")._launching:  # the graveyard prepared first
			await process_frame
		main.get_node("UI")._play()
	for i in int(o.frames):
		await process_frame
	root.get_texture().get_image().save_png(args[0])
	quit()
