extends SceneTree
## Not a test: the host's physics time per frame with a crowd of real
## enemies chasing a still mage, half of them around it; then the time of a
## bolt's hit search (SpellBody._check_hits' sweep), through the grid
## (Horde.near) and through the whole crowd (Horde.all, the way before #593).
## Run: godot --headless --script tests/bench_mobs.gd [-- mobs]  (default 220)

const RunState := preload("res://game/run.gd")
const ProfileState := preload("res://game/profile.gd")
const Player := preload("res://game/player.gd")
const SEARCHES := 200  # bolts in flight, one search each a frame
const REACH := 6.0 + 10.0 + 10.0  # a bolt's half sweep at 600 px/s, its size, HIT_MARGIN

var frame := 0
var total := 0.0
var player: Node2D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var mobs := int(args[0]) if args else 220
	Arena.walk_all()
	var world := Node2D.new()
	root.add_child(world)
	var horde := Horde.new()
	world.add_child(horde)
	var run := RunState.new()
	var spells := {}
	for e in ProfileState.new().base_spells:
		spells[e.id] = e.spell
	run.start(spells)
	player = Player.new()
	player.run = run
	player.position = Arena.START
	world.add_child(player)
	player.set_physics_process(false)
	_spawn.call_deferred(horde, mobs)  # in the tree: spawn is an RPC


func _spawn(horde: Horde, mobs: int) -> void:
	var ground: Array = Arena.walkable(24.0)
	for i in mobs:
		var at: Vector2 = ground.pick_random() if i % 2 else Arena.START + Vector2.from_angle(randf() * TAU) * randf_range(40, 200)
		horde.spawn("skeleton", RunState.enemy_stats("skeleton", 1), at).hp = 1e6
	print("mobs: %d" % mobs)


func _physics_process(_delta: float) -> bool:
	frame += 1
	if frame > 30:  # once they are all in and spread a bit
		total += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
	if frame < 150:
		return false
	print("physics: %.2f ms/frame" % (total / 120.0 * 1000.0))
	var at := []  # the bolts: round the mage, where the crowd is
	for k in SEARCHES:
		at.append(player.position + Vector2.from_angle(k * 0.7) * (40.0 + k))
	var hits := [0, 0]
	var t := Time.get_ticks_usec()
	for p: Vector2 in at:
		hits[0] += Horde.near(p, REACH).size()
	var grid := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	for p: Vector2 in at:
		for e in Horde.all():
			hits[1] += int(p.distance_to(e.position) <= REACH + e.radius)
	var scan := (Time.get_ticks_usec() - t) / 1000.0
	print("%d hit searches: grid %.2f ms, whole crowd %.2f ms (%d / %d found)" % [SEARCHES, grid, scan, hits[0], hits[1]])
	return true
