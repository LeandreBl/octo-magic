extends SceneTree
## The spell icons (SpellIcon) of the base spells and the ring of fire side by
## side on the UI's dark: godot --script tests/shot_icons.gd -- out.png
## Needs a display (not --headless).


func _initialize() -> void:
	await process_frame  # the autoloads come after _initialize
	var spells: Array = root.get_node("/root/Profile").base_spells.map(func(e): return e.spell)
	spells.append(Spell.sanitize(root.get_node("/root/Profile").RING_OF_FIRE))
	var icons: Array = spells.map(func(s): return SpellIcon.of(s))
	for i in 60:
		await process_frame
	var out := Image.create_empty(SpellIcon.SIZE * icons.size(), SpellIcon.SIZE, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.1, 0.12, 0.17))
	for i in icons.size():
		out.blend_rect(icons[i].get_image(), Rect2i(0, 0, SpellIcon.SIZE, SpellIcon.SIZE), Vector2i(i * SpellIcon.SIZE, 0))
	out.save_png(OS.get_cmdline_user_args()[0])
	quit()
