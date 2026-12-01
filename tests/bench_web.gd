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
## Stress (mobs=N): no waves, N unkillable monsters out at once (kind=skeleton,
## or a list cycled: kind=skeleton,zombie), the mage casts only with cast=1.
## The averages split the frame: process (the monsters' bodies: follow and
## their AnimationPlayer), physics (enemy.gd: Arena.way, neighbours and apart,
## Arena.slide), net (multiplayer.poll: the synchronizers) and the renderer's
## cpu and gpu; then each piece of the physics and the animation timed alone.
## net=enet (native): a second headless Godot joins over ENet on localhost, as
## a coop peer, and prints its own "BENCH client" lines (port=9400).
## Reference numbers and how to run it native/web: docs/perf.md.

const Enemy := preload("res://game/enemy.gd")

var times := PackedFloat32Array()
var o := {"wave": "8", "seconds": "30", "seed": "1", "kind": "skeleton", "port": "9400"}
var sums := {}  # stress: ms summed over the measured frames
var net_ms := 0.0  # multiplayer.poll this frame


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		o[a.get_slice("=", 0)] = a.get_slice("=", 1)
	multiplayer_poll = false  # polled by hand (poll()): its time is the network's
	process_frame.connect(poll)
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
	if o.has("join"):
		await client(main)
		return
	if o.get("net") == "enet":
		var host := ENetMultiplayerPeer.new()
		host.create_server(int(o.port))
		root.multiplayer.multiplayer_peer = host
		main._reset_world()  # the host's mage again, as a coop host's (main._on_net_joined)
		OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://tests/bench_web.gd", "--", "join=1", "port=" + o.port, "seconds=" + o.seconds, "seed=" + o.seed])
		while get_nodes_in_group("players").size() < 2:  # its id is random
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
	if o.has("mobs"):
		stress(main)
	var p: Node2D = main.local_player()
	Settings.pad = true  # aim stays where it is set, not at the mouse
	p.held = {"primary": not o.has("mobs") or o.get("cast") == "1"}
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var t0 := Time.get_ticks_msec()
	var last := t0
	var tick := Time.get_ticks_usec()
	var frames := 0
	var t := 0.0
	var nodes := 0
	var steps := Engine.get_physics_frames()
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
		for m in get_nodes_in_group("players"):  # a client's too (the host owns every hp)
			m.stats.armor = 1.0
			m.hp = m.stats.hp
		p.mana = p.stats.mana
		p.position = Arena.START + Vector2(cos(t * 0.3), sin(t * 0.3)) * 300.0
		var near: Node2D = null
		for e in main.get_children() if p.held.primary else []:  # not timed in a stress run (the frame's process)
			if e.is_in_group("enemies") and (not near or e.position.distance_to(p.position) < near.position.distance_to(p.position)):
				near = e
		if near:
			p.aim = (near.position - p.position).normalized()
		if Time.get_ticks_msec() - last >= 1000:
			last = Time.get_ticks_msec()
			var vp := root.get_viewport_rid()
			var info := func(type: int) -> int: return RenderingServer.viewport_get_render_info(vp, type, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			print("BENCH fps=%d net=%.2fms sent=%dKB/s rcpu=%.1fms rgpu=%.1fms enemies=%d wave=%d process=%.1fms physics=%.1fms draws=%d (seen %d shadows %d 2d %d) objects=%d prims=%dk nodes=%d" % [
				Engine.get_frames_per_second(), net_ms, sent() / 1024, RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu(),
				RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()), get_nodes_in_group("enemies").size(), root.get_node("Run").wave,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE),
				info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW), info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS),
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
		if Time.get_ticks_msec() - t0 > 3000:
			add({"frame": dt * 1000.0, "process": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				"physics": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, "net": net_ms,
				"steps": Engine.get_physics_frames() - steps, "rcpu": RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu(),
				"rgpu": RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())})
		steps = Engine.get_physics_frames()
		await process_frame
	if o.has("mobs"):
		report()
	var s := times.duplicate()
	s.sort()
	var pct := func(q: float) -> float: return s[mini(s.size() - 1, int(s.size() * q))] if s.size() else 0.0
	var sum := 0.0
	for x in s:
		sum += x
	print("BENCH done frames=%d fps=%.1f median=%.1f p95=%.1f p99=%.1f max=%.1f" % [s.size(), 1000.0 * s.size() / maxf(sum, 1.0), pct.call(0.5),
		pct.call(0.95), pct.call(0.99), s[-1] if s.size() else 0.0])
	quit()


## multiplayer.poll, timed: the replication of every synchronizer (sent by the
## host, applied by a client), the spawns and the RPCs.
func poll() -> void:
	var t := Time.get_ticks_usec()
	root.multiplayer.poll()
	net_ms = (Time.get_ticks_usec() - t) / 1000.0


## Bytes the host sent since the last call (net=enet), else 0.
func sent() -> int:
	var peer := root.multiplayer.multiplayer_peer
	return peer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) if peer is ENetMultiplayerPeer else 0


func add(d: Dictionary) -> void:
	for k in d:
		sums[k] = sums.get(k, 0.0) + d[k]
	sums.n = sums.get("n", 0.0) + 1.0


## N monsters out at once around the map, half of them near the mage; they
## never die (the bench measures a crowd, not a wave).
func stress(main: Node) -> void:
	main.to_spawn = []
	var kinds: PackedStringArray = o.kind.split(",")
	var ground: Array = Arena.walkable(24.0)
	for i in int(o.mobs):
		var stats: Dictionary = root.get_node("Run").enemy_stats(kinds[i % kinds.size()], int(o.wave))
		stats.hp = 1e9
		stats.xp = 0
		var pos: Vector2 = ground.pick_random() if i % 2 else Arena.START + Vector2.from_angle(randf() * TAU) * randf_range(60, 400)
		main.spawn_enemy_at(kinds[i % kinds.size()], stats, pos)


## The averages over the measured frames, then the physics and the animation
## piece by piece (each timed alone over the crowd as it stands at the end, as
## many calls as one frame makes).
func report() -> void:
	var n: float = maxf(sums.get("n", 1.0), 1.0)
	var enemies := get_nodes_in_group("enemies")
	print("BENCH split mobs=%d frame=%.2fms process=%.2fms physics=%.2fms x%.1f steps net=%.2fms rcpu=%.2fms rgpu=%.2fms" % [enemies.size(),
		sums.frame / n, sums.process / n, sums.physics / n, sums.steps / n, sums.net / n, sums.rcpu / n, sums.rgpu / n])
	var t := Time.get_ticks_usec()
	var calls := 0.0
	for e in enemies:  # as often as _steer does: every other frame near its mage, every WAY_EVERY far
		var to: Vector2 = e.target.position - e.position if is_instance_valid(e.target) else Vector2.ZERO
		Arena.way(e.position, e.position + to, e.radius)
		calls += 1.0 / (2.0 if to.length() < Enemy.WAY_NEAR else Enemy.WAY_EVERY)
	var way := (Time.get_ticks_usec() - t) / 1000.0 * calls / maxf(enemies.size(), 1.0)
	Arena._near_frame = -1  # bucketed again, as each physics frame does
	t = Time.get_ticks_usec()
	for e in enemies:
		var _push = Arena.apart(e, Arena.neighbours(e)) + 2.0 * Arena.apart(e, get_nodes_in_group("players"))
	var apart := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	for e in enemies:
		Arena.slide(e.position, Vector2.from_angle(e._angle) * e.speed / 60.0, e.radius)
	var slide := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	var shown := 0
	var cam := root.get_viewport().get_camera_3d()
	for e in enemies:
		if e.body.anim:
			e.body.anim.advance(1.0 / 60.0)
			shown += int(not cam or cam.is_position_in_frustum(e.body.global_position))
	var anim := (Time.get_ticks_usec() - t) / 1000.0
	var skels := []
	for e in enemies:
		skels.append_array(e.body.find_children("*", "Skeleton3D", true, false))
	t = Time.get_ticks_usec()
	for s in skels:  # the bones' poses the advance left dirty, as the frame's end does (the skinning's cpu part)
		s.force_update_all_bone_transforms()
	var bones := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	for e in enemies:  # the whole of it (moves them a step: the bench is over)
		e._physics_process(1.0 / 60.0)
	var whole := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	for e in enemies:
		e._process(1.0 / 60.0)
	var bodies := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	for c in MonsterCrowd._all.values():  # the crowds' instances set (the GPU skins them)
		c._process(1.0 / 60.0)
	var crowd := (Time.get_ticks_usec() - t) / 1000.0
	var every: int = mini(1 + Monster3D.alive / Quality.s.crowd, 3)  # Monster3D.advance: a crowd's at a half, a third of the frames
	print("BENCH physics enemies=%.2fms: way=%.2fms apart=%.2fms slide=%.2fms rest=%.2fms (a physics frame)" % [whole, way, apart, slide, whole - way - apart - slide])
	print("BENCH anim all=%.2fms bones=%.2fms on_screen=%d every=%d frames -> %.2fms/frame, of the bodies' _process %.2fms, crowds' instances %.2fms" % [anim, bones, shown, every,
		(anim + bones) * shown / maxf(enemies.size(), 1.0) / every, bodies, crowd])


## net=enet's peer: joins the host on localhost, as a coop player, and prints
## its own frame times (what applying the host's crowd costs a client).
func client(main: Node) -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", int(o.port))
	root.multiplayer.multiplayer_peer = peer
	await root.multiplayer.connected_to_server
	main._reset_world()
	while not root.get_node("Run").active:
		await process_frame
	var t0 := Time.get_ticks_msec()
	var last := t0
	while Time.get_ticks_msec() - t0 < (int(o.seconds) + 2) * 1000 and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		add({"frame": root.get_process_delta_time() * 1000.0, "process": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			"physics": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, "net": net_ms})
		if Time.get_ticks_msec() - last >= 1000:
			last = Time.get_ticks_msec()
			var n: float = sums.n
			print("BENCH client enemies=%d frame=%.2fms process=%.2fms physics=%.2fms net=%.2fms recv=%dKB/s" % [get_nodes_in_group("enemies").size(),
				sums.frame / n, sums.process / n, sums.physics / n, sums.net / n, peer.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA) / 1024])
			sums = {}
		await process_frame
	quit()
