extends SceneTree
## Not a test: frame rate of a real run (waves, spells, the crowd), for a
## browser or a phone. The mage takes no damage, walks in a circle and casts
## its primary at the nearest monster; every second prints "BENCH fps=.."
## and at the end "BENCH done" with the frame times' median and 95th/99th
## percentiles (ms). Native: godot --path . --script tests/bench_web.gd -- wave=8
## Web: an export including it as run/main_loop_type (a class_name; release
## builds ignore --script), with GODOT_CONFIG.args = ["--", "wave=8", ...].
## wave=8 seconds=30 seed=1 quality=high|medium|low (Options > Graphics, not saved)
## set=shadows:0,icons:false: that level's settings overridden (what costs?)

var times := PackedFloat32Array()


func _initialize() -> void:
	var o := {"wave": "8", "seconds": "30", "seed": "1"}
	for a in OS.get_cmdline_user_args():
		o[a.get_slice("=", 0)] = a.get_slice("=", 1)
	seed(int(o.seed))  # runs alike, to compare (the frame times still sway them)
	if o.has("quality"):  # from launch, as a player's: a level changed later compiles every shader again
		Settings.set_value("display", "quality", o.quality)  # not saved; auto would lower it
		Quality.refresh()
	for i in 5:
		await process_frame
	var main: Node = current_scene  # the web export runs it as its main loop (run/main_loop_type), the scene loaded
	if not main:
		main = load("res://game/main.tscn").instantiate()
		root.add_child(main)
		for i in 5:
			await process_frame
	while main.get_node("UI")._launching or View.world.progress < 1.0:  # the warm-up (View.warm): a player's run starts after it
		await process_frame
	print("BENCH start")  # what comes after is the run (the shaders a browser compiles from here on: freezes)
	main.start_run()
	await process_frame
	if o.has("set"):  # after the run started: its settings saved (the tutorial seen) apply the level again
		var q := Quality.s.duplicate()
		for kv in o.set.split(","):
			q[kv.get_slice(":", 0)] = str_to_var(kv.get_slice(":", 1))
		Quality.s = q
		Quality.hub.changed.emit()
	root.get_node("Run").wave = int(o.wave)  # its monsters: tougher, more of them
	main.to_spawn = root.get_node("Run").wave_plan(int(o.wave))
	var p: Node2D = main.local_player()
	Settings.pad = true  # aim stays where it is set, not at the mouse
	p.held = {"primary": true}
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var t0 := Time.get_ticks_msec()
	var last := t0
	var tick := Time.get_ticks_usec()
	var frames := 0
	var t := 0.0
	var nodes := 0
	while Time.get_ticks_msec() - t0 < int(o.seconds) * 1000:
		var dt := (Time.get_ticks_usec() - tick) / 1e6 if frames else 0.0  # real time: hit-stops scale the game's delta
		tick = Time.get_ticks_usec()
		frames += 1
		t += dt
		if Time.get_ticks_msec() - t0 > 3000:  # past the loading screen
			times.append(dt * 1000.0)
			if dt > 0.05:  # a hitch: what is new on screen then (a shader compiled at its first draw?)
				print("BENCH hitch %dms at %.1fs enemies=%d spells=%d new nodes=%d" % [dt * 1000.0, (Time.get_ticks_msec() - t0) / 1000.0,
					get_nodes_in_group("enemies").size(), get_nodes_in_group("spells").size(), Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - nodes])
		nodes = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
		p.stats.armor = 1.0
		p.hp = p.stats.hp
		p.mana = p.stats.mana
		p.position = Arena.START + Vector2(cos(t * 0.3), sin(t * 0.3)) * 300.0
		var near: Node2D = null
		for e in main.get_children():
			if e.is_in_group("enemies") and (not near or e.position.distance_to(p.position) < near.position.distance_to(p.position)):
				near = e
		if near:
			p.aim = (near.position - p.position).normalized()
		if Time.get_ticks_msec() - last >= 1000:
			last = Time.get_ticks_msec()
			var vp := root.get_viewport_rid()
			var info := func(type: int) -> int: return RenderingServer.viewport_get_render_info(vp, type, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			print("BENCH fps=%d rcpu=%.1fms rgpu=%.1fms enemies=%d wave=%d process=%.1fms physics=%.1fms draws=%d (seen %d shadows %d 2d %d) objects=%d prims=%dk nodes=%d" % [
				Engine.get_frames_per_second(), RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu(),
				RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()), get_nodes_in_group("enemies").size(), root.get_node("Run").wave,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE),
				info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW), info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS),
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
		await process_frame
	var s := times.duplicate()
	s.sort()
	var pct := func(q: float) -> float: return s[mini(s.size() - 1, int(s.size() * q))] if s.size() else 0.0
	var sum := 0.0
	for x in s:
		sum += x
	print("BENCH done frames=%d fps=%.1f median=%.1f p95=%.1f p99=%.1f max=%.1f" % [s.size(), 1000.0 * s.size() / maxf(sum, 1.0), pct.call(0.5),
		pct.call(0.95), pct.call(0.99), s[-1] if s.size() else 0.0])
	quit()
