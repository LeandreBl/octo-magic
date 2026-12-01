extends SceneTree
## Not a test: the monsters' bodies alone (the Horde's, its physics off):
## N of them walking on screen under the run's camera and moonlight, the frame
## split (process, renderer cpu/gpu). What drawing a crowd costs, apart from
## simulating it (tests/bench_web.gd mobs=N). Needs a display (Xvfb is enough):
## godot --path . --rendering-driver vulkan --rendering-method mobile \
##   --script tests/bench_bodies.gd -- mobs=1000 seconds=10 kind=skeleton,zombie shadows=0

const RunState := preload("res://game/run.gd")

var o := {"mobs": "1000", "seconds": "10", "kind": "skeleton,zombie,archer,fire_mage,imp,skeletal_knight"}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		o[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var w := Node3D.new()
	root.add_child(w)
	var cam := Camera3D.new()
	cam.fov = View.FOV
	cam.rotation.x = -deg_to_rad(View.PITCH)
	cam.position = Vector3(0.0, sin(deg_to_rad(View.PITCH)), cos(deg_to_rad(View.PITCH))) * View.DISTANCE
	w.add_child(cam)
	var moon := DirectionalLight3D.new()
	moon.rotation = Vector3(-0.9, 0.5, 0.0)
	moon.shadow_enabled = o.get("shadows", "1") == "1"
	w.add_child(moon)
	await process_frame
	var horde := Horde.new()
	w.add_child(horde)
	horde.set_physics_process(false)
	var kinds: PackedStringArray = o.kind.split(",")
	var n := int(o.mobs)
	var side := ceili(sqrt(n))
	for i in n:  # a square crowd filling the view
		var at := Vector3((i % side) / float(side) - 0.5, 0.0, (i / side) / float(side) - 0.5) * Vector3(26.0, 0.0, 16.0)
		var stats: Dictionary = RunState.enemy_stats(kinds[i % kinds.size()], 1).merged({"radius": 14.0}, true)
		horde.spawn(kinds[i % kinds.size()], stats, View.flat(at))
	horde.moving.fill(1)  # they walk
	horde.b_age.fill(10.0)  # out of the ground
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var sums := {}
	var frames := 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(o.seconds) * 1000:
		var dt := 1.0 / 60.0
		var t := Time.get_ticks_usec()
		for i in n:
			horde.angle[i] += dt
		horde._process(dt)  # what the bodies cost the horde each frame
		horde.set_process(false)  # (not twice)
		var body := (Time.get_ticks_usec() - t) / 1000.0
		await process_frame
		if Time.get_ticks_msec() - t0 < 2000:
			continue
		frames += 1
		for kv in [["frame", root.get_process_delta_time() * 1000.0], ["bodies", body],
				["process", Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0],
				["rcpu", RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu()],
				["rgpu", RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())],
				["draws", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)]]:
			sums[kv[0]] = sums.get(kv[0], 0.0) + kv[1]
	var f := maxf(frames, 1.0)
	print("BENCH bodies mobs=%d fps=%.1f frame=%.2fms bodies=%.2fms process=%.2fms rcpu=%.2fms rgpu=%.2fms draws=%d" % [n, 1000.0 / (sums.frame / f),
		sums.frame / f, sums.bodies / f, sums.process / f, sums.rcpu / f, sums.rgpu / f, sums.draws / f])
	quit()
