extends SceneTree
## Run: godot --headless --script tests/test_arena.gd  (see tests/run.sh)


func _initialize() -> void:
	var failures := 0
	var square := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)])
	var keep: Array = Arena.polygons
	Arena.polygons = [square]
	var circles: Array = Arena.solids
	Arena.solids = []
	# Walking right into the square's left side: stopped at its side, still sliding down.
	var p := Vector2(-30, 50)
	for i in 10:
		p = Arena.slide(p, Vector2(5, 3), 12.0)
	if not (absf(p.x + 12.0) < 0.1 and p.y > 50.0 + 20.0):
		failures += 1
		printerr("FAIL: a mover slides along a polygon (%s)" % p)
	# Pushed out of it when inside (spawned there).
	if Geometry2D.is_point_in_polygon(Arena.slide(Vector2(20, 50), Vector2.ZERO, 12.0), square):
		failures += 1
		printerr("FAIL: out of a polygon it is in")
	# A closed pen (a thick square ring, away from the start): no monster comes out inside.
	var pen := PackedVector2Array([Vector2(100, 100), Vector2(500, 100), Vector2(500, 500), Vector2(100, 500),
		Vector2(100, 101), Vector2(140, 140), Vector2(140, 460), Vector2(460, 460), Vector2(460, 140), Vector2(140, 140), Vector2(100, 101)])
	Arena.polygons = [pen]
	var open := Arena.walkable()
	if open.is_empty() or open.any(func(v): return Rect2(100, 100, 400, 400).has_point(v)):
		failures += 1
		printerr("FAIL: the ground stops at a closed pen (%d points)" % open.size())
	# A monster behind a long wall walks around it to its mage (straight at it, it would stay against the wall).
	var s := Arena.START
	Arena.polygons = [PackedVector2Array([s + Vector2(60, -300), s + Vector2(90, -300), s + Vector2(90, 300), s + Vector2(60, 300)])]
	if _walk(s, s + Vector2(200, 0)) > 40.0:
		failures += 1
		printerr("FAIL: a monster walks around a wall")
	# A gap narrower than a boss in a long wall: the boss walks around the wall, a skeleton through the gap.
	Arena.polygons = [PackedVector2Array([s + Vector2(60, -400), s + Vector2(90, -400), s + Vector2(90, -30), s + Vector2(60, -30)]),
		PackedVector2Array([s + Vector2(60, 30), s + Vector2(90, 30), s + Vector2(90, 400), s + Vector2(60, 400)])]
	if _walk(s, s + Vector2(250, 0), 58.0) > 70.0:
		failures += 1
		printerr("FAIL: a boss walks around a gap too narrow for it")
	if Arena.way(s, s + Vector2(250, 0), 58.0).x > 0.5:
		failures += 1
		printerr("FAIL: a boss does not head into a gap too narrow for it")
	Arena.polygons = keep
	Arena.solids = circles
	var t := Time.get_ticks_msec()
	Arena.walk_all()
	print("grids walked in %d ms" % (Time.get_ticks_msec() - t))
	# On the graveyard: every size spawns where it walks to the start (zombies and bosses got stuck).
	for r in [22.0, 58.0]:
		for i in 12:
			var at := Arena.spawn_point(Arena.views([Arena.START], Vector2(640, 360)), r)
			var left := _walk(at, Arena.START, r)
			if left > 40.0 + r:
				failures += 1
				printerr("FAIL: a monster of radius %d from %s stops %d px from the start" % [r, at, left])
				break
	# On the graveyard: a boss goes to a mage anywhere, or as near as it fits when the mage is in streets too narrow for it.
	var boss_ground: Array = Arena.walkable(56.0)
	var mage_ground: Array = Arena.walkable(16.0)
	for i in 30:
		var to: Vector2 = mage_ground[i * 97 % mage_ground.size()]
		var near: Vector2 = (Vector2(Arena._nearest(to, 56.0)) + Vector2(0.5, 0.5)) * Arena.CELL
		var b: Vector2 = boss_ground[i * 31 % boss_ground.size()]
		for k in 5400:
			if b.distance_to(near) < 60.0:
				break
			b = Arena.slide(b, Arena.way(b, to, 56.0) * 80.0 / 60.0, 56.0)
		if b.distance_to(near) >= 60.0:
			failures += 1
			printerr("FAIL: a boss walking to %s is stuck at %s" % [to, b])
			break
	# On the graveyard: the crowd's flow field (one Dijkstra for all, Horde._flow) leads from anywhere to the start.
	for r in [16.0, 22.0]:
		t = Time.get_ticks_usec()
		Arena.flow([Arena.START, Arena.START + Vector2(600, 0)], r)
		print("flow field of size %d in %.1f ms" % [r, (Time.get_ticks_usec() - t) / 1000.0])
		var ground: Array = Arena.walkable(r)
		for i in 60:
			var from: Vector2 = ground[i * 101 % ground.size()]
			var left := _walk(from, Arena.START, r)
			if left > 40.0:
				failures += 1
				printerr("FAIL: a monster of radius %d from %s down the flow field stops %d px from the start" % [r, from, left])
				break
	# On the graveyard: from every grave, a monster reaches the start.
	for g in Arena.spawns:
		var left := _walk(Vector2(g[0], g[1]), Arena.START)
		if left > 40.0:
			failures += 1
			printerr("FAIL: a monster from the grave at %s stops %d px from the start" % [g, left])
	if not Arena.RECT.has_point(Arena.START):
		failures += 1
		printerr("FAIL: the graveyard's map.json loads")
	for poly in Arena.polygons:
		if Geometry2D.is_point_in_polygon(Arena.START, poly):
			failures += 1
			printerr("FAIL: the start is free")
	# Monsters come out off every mage's view, even when the graves are all in one.
	var view := Vector2(640, 360)
	var mages := [Arena.START, Arena.START + Vector2(900, 0)]
	var seen := Arena.views(mages, view)
	for i in 50:
		var at := Arena.spawn_point(seen)
		if seen.any(func(r): return r.has_point(at)):
			failures += 1
			printerr("FAIL: a monster comes out in a mage's view (%s)" % at)
			break
	var keep_spawns: Array = Arena.spawns
	Arena.spawns = [[Arena.START.x, Arena.START.y]]
	if seen.any(func(r): return r.has_point(Arena.spawn_point(seen))):
		failures += 1
		printerr("FAIL: an open grave in view is not used")
	Arena.spawns = keep_spawns
	print("arena tests: ", "OK" if failures == 0 else "%d failed" % failures)
	quit(1 if failures else 0)


## How far from `to` a monster (radius r, 80 px/s) walking from `from` ends
## after 90 s: down a flow field to `to` (the crowd's, Horde._flow) up to 24
## px, a boss down Arena.way.
func _walk(from: Vector2, to: Vector2, r := 12.0) -> float:
	var p := from
	var field := Arena.flow([to], r)
	for i in 5400:
		if p.distance_to(to) < 12.0 + r:
			break
		p = Arena.slide(p, (Arena.down(field, p, to, r) if r <= 24.0 else Arena.way(p, to, r)) * 80.0 / 60.0, r)
	return p.distance_to(to)
