extends SceneTree
## Run: godot --headless --script tests/test_tutorial.gd  (see tests/run.sh)
## The tutorial end to end in the real game scene: each step done as a
## player would (walk, kill, pick up, choose, cast the secondary, dodge),
## the run it plays leaves no score, then it marks itself done.

const Zone := preload("res://game/enemy.gd").Zone

var failures := 0


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: ", what)


func _initialize() -> void:
	var settings: GDScript = load("res://ui/settings.gd")
	var saved := FileAccess.get_file_as_bytes(settings.PATH)  # the player's settings, put back at the end
	settings.cfg = ConfigFile.new()  # a fresh device
	var main: Node = load("res://game/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	while View.world.progress < 1.0:  # Play waits for the warm-up (View.warm)
		await process_frame
	var ui: Node = main.get_node("UI")
	var run: Node = root.get_node("Run")
	var profile: Node = root.get_node("Profile")
	profile.stats.runs = 0
	var Tutorial: GDScript = load("res://ui/tutorial.gd")
	check(Tutorial.due(), "a new player's first Play is the tutorial")
	var t: Control = Tutorial.new()
	t.main = main
	t.hud = ui.hud
	t.then_play = false
	ui._tutorial = t
	t.finished.connect(ui._end_tutorial)
	ui.root.add_child(t)
	main.start_tutorial(t)
	Engine.time_scale = 3.0
	var p: Node2D = main.local_player()
	check(run.active and run.spells.has("secondary"), "the tutorial run has the ring of fire as its secondary")
	await _until(func(): return t.step == "move", 30)
	check(main.get_tree().get_nodes_in_group("enemies").is_empty(), "no wave comes out")

	# Walk.
	await _until(func():
		p.position += Vector2(3, 0).rotated(Time.get_ticks_msec() * 0.003)
		return t.step == "cast", 600)
	check(t.step == "cast" and t._foes.size() == 3, "walking leads to the skeletons")
	await physics_frame
	check(not p.guide.is_empty(), "arrows point to the skeletons")
	p.hp = 1.0
	p.hurt(50.0)
	check(p.hp == p.stats.hp and run.active, "the mage cannot die in the tutorial")
	await _until(func():
		for e in t._alive():
			e.take_damage(1e6)
		return t.step == "loot", 300)
	check(t.step == "loot", "killing them leads to the loot")
	await _until(func():
		var drops := get_nodes_in_group("pickups")
		if drops:
			p.position = drops[0].position
		return t.step == "grimoire", 900)
	check(t.step == "grimoire", "picking up the loot leads to a grimoire")
	await _until(func():
		var drops := get_nodes_in_group("pickups")
		if drops:
			p.position = drops[0].position
		if not run.offers.is_empty():
			run.choose(0)
			ui.show_screen("")
		return t.step == "secondary", 900)
	check(t.step == "secondary" and run.levels.size() == 1, "choosing a skill leads to the secondary spell")
	await process_frame  # emitted before the nodes' _process
	await process_frame
	check(t._glow.visible, "the secondary spell's slot glows")
	await _until(func():
		p.held = {"secondary": true}
		return t._secondary, 300)
	p.held = {}
	check(t._secondary and t.step == "secondary", "casting it is not enough: the ring must fall")
	await _until(func():
		for e in t._alive():
			e.take_damage(1e6)
		return t.step == "zones", 300)
	check(t.step == "zones" and is_instance_valid(t._caster), "a fire mage casts zones")
	await _until(func():
		for z in main.get_children():  # the mage steps out of each zone
			if z is Zone and z.age < z.delay:
				p.position = z.position + Vector2(200, 0)
		return t._dodged >= t.DODGES, 3000)
	check(t._dodged >= t.DODGES, "zones dodged: %d" % t._dodged)
	await _until(func():
		if is_instance_valid(t._caster):
			t._caster.take_damage(1e6)
		return t.step == "ready", 300)
	check(t.step == "ready" and t._end.visible, "the end: ready for the first run")
	var scores: int = profile.scores.size()
	t._end_button.pressed.emit()
	await process_frame
	check(not run.active and main.tutorial == null and ui.current == ui._home(), "done: back to the menu")
	check(settings.get_value("general", Tutorial.DONE_KEY, false) and not Tutorial.due(), "not shown again")
	check(profile.scores.size() == scores and profile.stats.runs == 0, "the tutorial leaves no score")
	if saved.is_empty():
		DirAccess.remove_absolute(settings.PATH)
	else:
		FileAccess.open(settings.PATH, FileAccess.WRITE).store_buffer(saved)
	print("tutorial tests: %s" % ("OK" if failures == 0 else "%d failure(s)" % failures))
	quit(1 if failures else 0)


## Frames until `done` (called each frame) holds, `frames` at most.
func _until(done: Callable, frames: int) -> void:
	for i in frames:
		if done.call():
			return
		await physics_frame
