class_name Horde
extends Node
## Every enemy, in one node (Godot's "Optimization using Servers"): no node per
## enemy. Their state lives in packed arrays, index i (a gone one's place taken
## by the last one), moved in one loop per physics tick; their bodies are
## written straight into their look's MonsterCrowd (one MultiMesh) once a
## frame. A Foe is a handle on one of them for the rest of the game (spells,
## main.gd, the HUD): its index, its cold data (kind, spells, timers), the
## arrays read through it; freed once it is gone (is_instance_valid).
## Kinds, AIs and spells come from Run.ENEMIES (its stats): the AI moves it,
## each of its spells is cast on its own timer (Foe.cast).
## Coop: simulated on the host, chasing the nearest mage standing. Spawns and
## deaths reach the peers reliably (_add, _gone; a newcomer gets the roster),
## positions, hp and statuses in snapshots (_send/_snap: SEND_DT apart, only
## what changed, quantized; Gaffer on Games, "Snapshot Compression"), which the
## peers glide toward; each peer draws the shots and zones.
## Look: a body turned toward where it goes (or its mage when still), playing
## its moves; a boss keeps a skeleton (Monster3D, a child of the horde); its
## attacks' effects (Shot, Zone, Beam) in MonsterFx.

signal killed(foe: Foe)
signal summoned(kind: String, pos: Vector2, hp: float)  # summon spells, spawned by main.gd (hp: share of a real one's)

const CROWD := 120  # no summons past this many enemies
## Half the world seen on a 16:9 screen: its spells reach the mage only from
## within it (see in_view), whatever the real window. The 3D camera leans
## (View): the ground seen is a trapezoid, its narrow bottom edge about +-410 px
## wide; the box keeps inside it.
const VIEW := Vector2(410.0, 270.0)  # ponytail: a box inside the trapezoid, the trapezoid itself if the top corners matter
## The move each spell type plays (Monster3D: its model's animation for it),
## and for how long; "attack" also plays on a touch.
const SPELL_ANIM := {"summon": ["summon", 0.7], "ring": ["summon", 0.7],
	"bolt": ["attack", 0.5], "puddle": ["attack", 0.5], "burst": ["attack", 0.5],
	"laser": ["attack", 0.6], "teleport": ["vanish", 0.5], "doom": ["attack", 0.6]}
const TOUCH_REACH := 4.0  # px: kept out of its mage, it still bites it from this close
const LASER_WARN := 0.7  # s: the laser's line shows before it burns
const BITE_WARN := 0.5  # s: vanished, about to bite where the mage stood
const DOOM_WARN := 0.6  # s: its doom flies onto the mage this long, then strikes
const BOSS_CATCH_UP := 1.2  # out of cast range, a boss walks this much faster than its mage
const PREDICT_SHARE := 0.2  # of the enemies lead their mage: walk to cut it off, shoot where it will be
const PREDICT_MAX := 1.5  # s: the farthest ahead they guess
const WAY_EVERY := 6  # physics frames between two ways of an enemy away from its mage (staggered, _steer)
const WAY_NEAR := 120.0  # px: closer to its mage, every other frame
const FLOW_EVERY := 6  # physics frames between two flow fields to the mages (_flow)
## Past SLICE enemies, each one ticks only one physics frame in k (staggered by
## id, k x delta: up to SLICE_MAX), its body drawn between its last two ticks;
## bosses every frame. GDScript runs ~25 us an enemy a tick: thousands would
## spiral (several ticks a frame, up to 8). SLICE_MAX: the fastest (~290 px/s)
## still steps about its radius (19 px), one slide (_think).
const SLICE := 150
const SLICE_MAX := 4
const BUSY := 8.0  # ms a tick of the horde: this machine takes no more of them out (main.gd)
const FX_MAX := 60  # crowd bodies wearing effects (auras, a burning one's light, statuses' particles): past it, none
const APART_MAX := 6  # overlaps an enemy gets out of in a tick: a packed crowd's others wait for the next one
const DOT_EVERY := 0.5  # s between two numbers of its burns and poisons
const CRIT_WINDOW := 0.25  # s a critical hit marks its hp drop (crit_at)
const BIG_HIT := 0.3  # of its max hp in one hit: a big one (hit-stop, camera)
const NEAR := 32.0  # px: the cells enemies are bucketed in (push apart, near)
## Statuses (Spell.STATUSES), a slot each per enemy in power and left; bit s of Foe.bits.
const STATUSES := ["burn", "poison", "slow", "freeze", "stun"]
const NS := 5
## Snapshots: a record per enemy changed since it was last sent, the records
## by id, a packet each PACKET bytes: id gap from the record before (varint),
## a byte (status bits, moving, which fields follow), x and y in 1/Q px (u16),
## hp (f32). Not lockstep: the simulation is floats, the web's and native's
## differ, every peer would have to run every enemy.
const SEND_DT := 0.05  # s between two snapshots (20 Hz), whatever the host's frame rate
const PACKET := 1200  # bytes a snapshot packet, about (under one MTU)
const Q := 16.0  # a position's steps a px (u16: the map's 2304 px fit)
const STILL := 0.5  # px: moved less since it was last sent, its position is not sent again
const REFRESH := 20  # snapshots: an enemy unchanged is still sent this often (a lost packet mended within 1 s)
const JUMP := 64.0  # px: a peer puts it there at once (a teleport), not gliding
const MOVING := 32  # bits of a record's byte: STATUSES in the 5 low ones
const HAS_POS := 64
const HAS_HP := 128

static var current: Horde  # the one in the tree (spells and the HUD read its enemies)

var foes: Array[Foe] = []  # by index
var _by_id := {}  # id -> Foe
var _bosses: Array[Foe] = []
var _fx_n := 0  # crowd bodies with effects (FX_MAX)
var _next_id := 0
var _dead: Array[Foe] = []  # killed this frame, gone at its end (_flush)
# --- per enemy, index i: the simulation (host) ---
var pos := PackedVector2Array()
var hp := PackedFloat32Array()
var radius := PackedFloat32Array()
var speed := PackedFloat32Array()
var knock := PackedVector2Array()
var cooldown := PackedFloat32Array()  # s until its touch hurts again
var windup := PackedFloat32Array()  # laser, teleport: standing still until it ends
var way := PackedVector2Array()  # its last way (_steer)
var age := PackedFloat32Array()
var power := PackedFloat32Array()  # NS a enemy: each status's power
var left := PackedFloat32Array()  # NS a enemy: s left of each status (0: none)
var st := PackedByteArray()  # its statuses on, a bit each (STATUSES; peers: from the snapshots)
var sent_pos := PackedVector2Array()  # as last sent to the peers (host)
var sent_hp := PackedFloat32Array()
var sent_bits := PackedByteArray()
var goal := PackedVector2Array()  # where the last snapshot put it (peers): it glides there
var glide := PackedFloat32Array()  # px/s
# --- its look (every peer) ---
var angle := PackedFloat32Array()  # its heading: from its moves (or the nearest mage), the same on every peer
var last := PackedVector2Array()  # where it stood before its last tick
var since := PackedFloat32Array()  # s since its last tick: its body drawn from last to pos
var moving := PackedByteArray()
var act_t := PackedFloat32Array()  # s left of the special move it plays (Foe.act)
# --- its body, a crowd's instance (game/crowd.gdshaderinc) ---
var b_age := PackedFloat32Array()  # s since it came out (it climbs out of the ground)
var b_t := PackedFloat32Array()  # s into its clip
var b_rate := PackedFloat32Array()  # its clip's play speed
var b_pace := PackedFloat32Array()  # x the rate: a walk's stride
var b_from := PackedFloat32Array()  # the row it blends from
var b_blend := PackedFloat32Array()  # 1 .. 0
var b_flash := PackedFloat32Array()  # s of hit flash left
var b_squash := PackedFloat32Array()  # how hard its last hit squashes it, 0 .. 1
var b_kick := PackedVector3Array()  # m its last hit threw it back, easing back
var b_hp := PackedFloat32Array()  # hp at the last frame: a drop flashes it
var _cols := []  # [array, slots an enemy]: every array above
# The enemies sorted by NEAR cell of the map, once a tick (_bucket): a cell's
# are _items[_start[c] .. _start[c + 1]].
var _cell := PackedInt32Array()  # each one's cell
var _start := PackedInt32Array()
var _items := PackedInt32Array()
var _cols_n := 0  # cells across the map
var _rows_n := 0
var _near_r := 0.0  # the biggest radius among them
var _stale := true  # moved, added or dropped since: rebuilt at the next near()
var tick_ms := 0.0  # a physics tick of the horde, smoothed (main.gd spawns no more past BUSY)
var _k := 1  # this tick's slicing (SLICE): each enemy ticks one frame in _k
var _flows := {}  # Arena size -> [physics frame walked, its Arena.flow to the mages]
var _send_t := 0.0  # s since the last snapshot
var _snaps := 0  # snapshots sent
var sent_bytes := 0  # snapshot bytes sent (the bench's)


func _init() -> void:
	for c in [pos, hp, radius, speed, knock, cooldown, windup, way, age, st, sent_pos, sent_hp, sent_bits, goal, glide, angle, last, since, moving, act_t,
			b_age, b_t, b_rate, b_pace, b_from, b_blend, b_flash, b_squash, b_kick, b_hp]:
		_cols.append([c, 1])
	_cols.append([power, NS])
	_cols.append([left, NS])


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for f in foes:
			f.free()


## The enemies of the horde in the tree (none without one).
static func all() -> Array[Foe]:
	if is_instance_valid(current):
		return current.foes
	return []


## The bosses among them.
static func bosses() -> Array[Foe]:
	if is_instance_valid(current):
		return current._bosses
	return []


## The enemies (living or dead this frame) whose circle comes within `reach`
## of `at`: the spells' hits and searches, from the grid (Teschner et al. 2003),
## not the whole crowd.
static func near(at: Vector2, reach: float) -> Array[Foe]:
	if is_instance_valid(current):
		return current._near(at, reach)
	return []


func _near(at: Vector2, reach: float) -> Array[Foe]:
	if _stale:
		_bucket()
	var out: Array[Foe] = []
	var far := reach + _near_r
	for y in range(clampi(int((at.y - far) / NEAR), 0, _rows_n - 1), clampi(int((at.y + far) / NEAR), 0, _rows_n - 1) + 1):
		var x0 := y * _cols_n + clampi(int((at.x - far) / NEAR), 0, _cols_n - 1)
		for c in range(x0, y * _cols_n + clampi(int((at.x + far) / NEAR), 0, _cols_n - 1) + 1):
			for k in range(_start[c], _start[c + 1]):
				var j := _items[k]
				var d := reach + radius[j]
				if at.distance_squared_to(pos[j]) <= d * d:
					out.append(foes[j])
	return out


## The nearest mage standing (and passing `ok`, if given) among `players`, or null.
static func nearest_player(players: Array, at: Vector2, ok := Callable()) -> Node2D:
	var best: Node2D = null
	for p in players:
		if p.hp > 0.0 and (not ok.is_valid() or ok.call(p)) and (not best or at.distance_squared_to(p.position) < at.distance_squared_to(best.position)):
			best = p
	return best


# --- coming and going ----------------------------------------------------------

## An enemy of `kind` with `stats` (Run.enemy_stats) at `at`, on every peer (host).
func spawn(kind: String, stats: Dictionary, at: Vector2) -> Foe:
	_next_id += 1
	_add.rpc(_next_id, kind, stats, at, float(stats.hp), true)
	return _by_id.get(_next_id)


## A peer joining mid-run gets every enemy out (host).
func send_roster(peer: int) -> void:
	for f in foes:
		_add.rpc_id(peer, f.id, f.kind, f.data, f.position, f.hp, false)


## `fresh`: just out (a boss comes in on stage), not one a newcomer is told of.
@rpc("authority", "call_local", "reliable")
func _add(id: int, kind: String, stats: Dictionary, at: Vector2, life: float, fresh: bool) -> void:
	var i := foes.size()
	for c in _cols:
		c[0].resize(c[0].size() + c[1])
	var f := Foe.new(self, i, id, kind, stats)
	_stale = true
	foes.append(f)
	_by_id[id] = f
	if f.boss:
		_bosses.append(f)
	_next_id = maxi(_next_id, id)
	pos[i] = at
	last[i] = at
	sent_pos[i] = at
	goal[i] = at
	hp[i] = life
	sent_hp[i] = life
	b_hp[i] = life
	f.heard = life
	f.shown = life
	radius[i] = stats.radius
	speed[i] = stats.speed
	angle[i] = PI / 2.0
	b_rate[i] = 1.0
	b_pace[i] = 1.0
	f.look = stats.get("look", kind) if Monster3D.LOOKS.has(stats.get("look", kind)) else "skeleton"
	f.lift = Monster3D.LOOKS[f.look].get("float", 0.0)
	f.scale = Monster3D.scale_for(f.look, stats.radius)
	f.runs = Monster3D.runs(f.look, stats.speed)
	if Monster3D.crowded(f.look):
		f.crowd = MonsterCrowd.of(f.look)
		_play_clip(f, i, "idle", 0.0)
		if not fresh:
			b_age[i] = Monster3D.RISE
		if Monster3D.dressed(f.look) and _fx_n < FX_MAX:
			f.fx = Node3D.new()
			add_child(f.fx)
			_fx_n += 1
			Monster3D.dress(f.effects, f.fx, f.look, stats.radius * View.PX, f.height())
	else:
		f.body = Monster3D.make(f.look, stats.radius)
		if not fresh:
			f.body.age = Monster3D.RISE
		add_child(f.body)
	if stats.get("boss", false) and fresh:
		f.voice_in = 0.5  # it roars as it comes
		f.body.rise = Staging.RISE  # under the ground from its first frame
		Staging.boss(f, get_parent())


## Killed: gone at the frame's end, on every peer (spells striking it this
## frame still find it, dead).
func _die(f: Foe) -> void:
	_dead.append(f)
	if _dead.size() == 1:
		_flush.call_deferred()


func _flush() -> void:
	var ids := PackedInt32Array()
	for f in _dead:
		if is_instance_valid(f):
			ids.append(f.id)
	_dead.clear()
	if ids:
		_gone.rpc(ids)


## `f` gone at once, on every peer (host).
func remove(f: Foe) -> void:
	_gone.rpc(PackedInt32Array([f.id]))


@rpc("authority", "call_local", "reliable")
func _gone(ids: PackedInt32Array) -> void:
	for id in ids:
		if _by_id.has(id):
			var f: Foe = _by_id[id]
			if maxf(f.hp, 0.0) < f.shown:  # the killing blow: gone before a frame showed it
				_struck(f, f.shown - maxf(f.hp, 0.0))
			_drop(f)


## Every enemy gone, without a word (a new run, the title screen).
func clear() -> void:
	while foes:
		_drop(foes[-1])
	_dead.clear()
	MonsterCrowd.empty_all()


## Out of the arrays: the last one takes its place.
func _drop(f: Foe) -> void:
	var i := f.i
	var n := foes.size() - 1
	for c in _cols:
		var a = c[0]
		var w: int = c[1]
		for k in w:
			a[i * w + k] = a[n * w + k]
		a.resize(n * w)
	foes[i] = foes[n]
	foes[i].i = i
	foes.resize(n)
	_by_id.erase(f.id)
	_bosses.erase(f)
	_stale = true
	if f.body:
		f.body.queue_free()
	if f.fx:
		f.fx.queue_free()
		_fx_n -= 1
	f.free()


# --- the simulation, one tick for all ----------------------------------------------

func _physics_process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var players := get_tree().get_nodes_in_group("players")
	var up := players.filter(func(p): return p.hp > 0.0)
	var host := multiplayer.is_server()
	if host:
		_bucket()
	var n := foes.size()
	_k = clampi(ceili(n / float(SLICE)), 1, SLICE_MAX)
	var tick := Engine.get_physics_frames()
	for i in n:
		var f := foes[i]
		if not host:
			pos[i] = pos[i].move_toward(goal[i], glide[i] * delta)
		if _k > 1 and not f.boss and (tick + f.id) % _k:
			continue
		var dt := delta if f.boss else delta * _k
		var step := pos[i] - last[i]
		last[i] = pos[i]
		since[i] = 0.0
		if host:
			moving[i] = 1 if step.length() > 0.2 * dt * 60.0 else 0
		var mage: Node2D = up[0] if up.size() == 1 else nearest_player(up, pos[i])
		var heading := step if moving[i] or not mage else mage.position - pos[i]
		if heading.length() > 0.2:
			angle[i] = lerp_angle(angle[i], heading.angle(), minf(1.0, 10.0 * dt))
		act_t[i] -= dt
		if hp[i] < f.heard - 1.0:  # not every tick of burn or poison
			Sfx.play("hit", pos[i])
			f.heard = hp[i]
		f.heard = maxf(f.heard, hp[i])  # healed
		_feel(f, i, dt, mage)
		if host:
			_think(f, i, dt, players, up, mage)
	_stale = true
	tick_ms = lerpf(tick_ms, (Time.get_ticks_usec() - t0) / 1000.0, 0.05)


## The host's part of a tick for enemy `f` (index i): its statuses, its walk
## onto its mage (`mage`: the nearest standing), its touch and its spells.
func _think(f: Foe, i: int, delta: float, players: Array, up: Array, mage: Node2D) -> void:
	age[i] += delta
	if mage:
		f.target = mage
	elif not is_instance_valid(f.target):  # out while every mage is down: onto the nearest body
		for p in players:
			if not f.target or pos[i].distance_squared_to(p.position) < pos[i].distance_squared_to(f.target.position):
				f.target = p
	var slow := 1.0
	if st[i]:
		for s in NS:
			var k := i * NS + s
			if left[k] <= 0.0:
				continue
			left[k] -= delta
			match s:
				0, 1: f.take_damage(power[k] * delta)  # burn, poison
				2: slow *= 1.0 / (1.0 + power[k] * 0.5)
				_: slow = 0.0  # frozen, stunned
			if left[k] <= 0.0:
				left[k] = 0.0
				power[k] = 0.0
				st[i] &= ~(1 << s)
	if hp[i] <= 0.0 or not is_instance_valid(f.target):
		return
	var target := f.target
	var fallen: bool = target.hp <= 0.0  # every mage down: the horde still flocks onto its body (main.gd DYING)
	if f.later and not fallen:
		for l in f.later.duplicate():
			l[0] -= delta
			if l[0] <= 0.0:
				f.later.erase(l)
				l[1].call()
	var to := target.position - pos[i]
	var r := radius[i]
	var seen := absf(to.x) <= VIEW.x - r and absf(to.y) <= VIEW.y - r  # Foe.in_view
	var walk := speed[i]
	if f.boss and not seen:  # Foe.walk_speed
		walk = maxf(walk, target.stats.speed * BOSS_CATCH_UP)
	var motion := _steer(f, i, to, seen) * walk * slow
	windup[i] -= delta
	if windup[i] > 0.0:
		motion = Vector2.ZERO
	var flying := f.lunge > 0.0
	if flying:  # its doom: flies onto its mage, wherever it goes
		motion = to / maxf(f.lunge, delta)
		f.lunge -= delta
		if f.lunge <= 0.0:
			f._doom(target, f.lunge_dmg)
	# fully out of the mages (they are not pushed back), half out of each other enemy
	var apart := _apart(i)
	for p in up:
		apart += 2.0 * _out_of(pos[i], radius[i], p.position, p.radius, i)
	var move := (motion + knock[i]) * delta + apart
	# Arena.slide pushes out, it does not sweep: steps under its radius (a knock, SLICE); a doom flies over the walls
	var steps := 1 if flying else maxi(1, ceili(move.length() / r))
	for k in steps:
		pos[i] = Arena.slide(pos[i], move / steps, r)
	knock[i] = knock[i].move_toward(Vector2.ZERO, 1500.0 * delta)
	cooldown[i] -= delta
	if fallen:
		return
	if to.length() < radius[i] + target.radius + TOUCH_REACH and cooldown[i] <= 0.0:
		cooldown[i] = 0.6
		target.hurt(f.damage, f.fire)
		f._afflict(target)
		if act_t[i] <= 0.0:
			f.play("attack", 0.4)
	var spells := f.spells
	for k in spells.size():
		f.timers[k] -= delta * slow
		if f.timers[k] <= 0.0 and windup[i] <= 0.0 and f.cast(spells[k], to):
			f.timers[k] = spells[k].every
			if SPELL_ANIM.has(spells[k].type):
				f.play(SPELL_ANIM[spells[k].type][0], SPELL_ANIM[spells[k].type][1])


## The enemies sorted by NEAR cell of the map, once a tick (a counting
## sort): each looks for the ones it overlaps in the cells around it, not
## through the whole crowd.
func _bucket() -> void:
	var n := foes.size()
	_cols_n = ceili(Arena.RECT.end.x / NEAR)
	_rows_n = ceili(Arena.RECT.end.y / NEAR)
	_start.resize(_cols_n * _rows_n + 1)
	_start.fill(0)
	_cell.resize(n)
	_items.resize(n)
	_near_r = 0.0
	_stale = false
	for i in n:
		_near_r = maxf(_near_r, radius[i])
		var c := clampi(int(pos[i].y / NEAR), 0, _rows_n - 1) * _cols_n + clampi(int(pos[i].x / NEAR), 0, _cols_n - 1)
		_cell[i] = c
		_start[c + 1] += 1
	for c in _cols_n * _rows_n:
		_start[c + 1] += _start[c]
	var fill := _start.duplicate()
	for i in n:
		_items[fill[_cell[i]]] = i
		fill[_cell[i]] += 1


## How far enemy i moves to get out of the living ones it overlaps: half of
## each overlap, the other one moving the other half on its own turn.
func _apart(i: int) -> Vector2:
	var out := Vector2.ZERO
	var touching := 0
	var me := pos[i]
	var r := radius[i]
	var reach := r + _near_r
	var x0 := clampi(int((me.x - reach) / NEAR), 0, _cols_n - 1)  # as far as the biggest of them touches it
	var x1 := clampi(int((me.x + reach) / NEAR), 0, _cols_n - 1)
	var y0 := clampi(int((me.y - reach) / NEAR), 0, _rows_n - 1)
	var y1 := clampi(int((me.y + reach) / NEAR), 0, _rows_n - 1)
	for y in range(y0, y1 + 1):
		for c in range(y * _cols_n + x0, y * _cols_n + x1 + 1):
			for k in range(_start[c], _start[c + 1]):
				var j := _items[k]
				if j != i and hp[j] > 0.0:
					var d := me - pos[j]
					var min_d := r + radius[j]
					if d.length_squared() < min_d * min_d:
						out += (d.normalized() if d else Vector2.from_angle(foes[i].id)) * (min_d - d.length()) * 0.5
						touching += 1
						if touching == APART_MAX:
							return out
	return out


## Half of how far a circle at `a` (radius ra) moves out of one at `b` (rb);
## enemy i's own way when they stand on the same spot.
func _out_of(a: Vector2, ra: float, b: Vector2, rb: float, i: int) -> Vector2:
	var d := a - b
	var min_d := ra + rb
	if d.length_squared() >= min_d * min_d:
		return Vector2.ZERO
	return (d.normalized() if d else Vector2.from_angle(foes[i].id)) * (min_d - d.length()) * 0.5


## The direction enemy f (index i) walks, `to`: from it to its mage. It goes
## toward the mages around the walls down the crowd's flow field of its size
## (_flow); a boss, alone at its size, down its own way to its mage
## (Arena.way). Every WAY_EVERY frames when far, every other one when near.
## `seen`: whether its mage sees it (Foe.in_view).
func _steer(f: Foe, i: int, to: Vector2, seen: bool) -> Vector2:
	var ai := f.ai
	if not way[i] or (Engine.get_physics_frames() + f.id) % (2 if to.length() < WAY_NEAR else WAY_EVERY) == 0:
		way[i] = Arena.way(pos[i], pos[i] + to, radius[i]) if f.boss else Arena.down(_flow(radius[i]), pos[i], pos[i] + to, radius[i])
	var w := way[i]
	if f.predicts and w.dot(to.normalized()) > 0.9:  # in the open: cuts it off (around walls it follows the path)
		w = f.lead(to, speed[i]).normalized()
	if ai != "chase" and not seen and not f.snipes():  # too far to cast: walks in
		return w
	match ai:
		"still":
			return Vector2.ZERO
		"weave":
			return w.rotated(sin(age[i] * 5.0) * 0.8) if w.dot(to.normalized()) > 0.9 else w  # weaves only in the open
	return w


## The flow field to the mages standing (to their bodies when all are down)
## for the enemies of radius r's size: one for the whole crowd, walked again
## every FLOW_EVERY physics frames (Arena.flow: a few ms).
func _flow(r: float) -> PackedInt32Array:
	var s := Arena._size(r)
	var now := Engine.get_physics_frames()
	if not _flows.has(s) or now - _flows[s][0] > FLOW_EVERY or (now % FLOW_EVERY == Arena.SIZES.find(s) and now != _flows[s][0]):  # each size on its own tick
		var players := get_tree().get_nodes_in_group("players")
		var up := players.filter(func(p): return p.hp > 0.0)
		_flows[s] = [now, Arena.flow((up if up else players).map(func(p): return p.position), s)]
	return _flows[s][1]


## Its statuses on, a bit each (STATUSES).
func bits(i: int) -> int:
	return st[i]


# --- snapshots (host -> peers) -------------------------------------------------

## The enemies changed since they were last sent (and the REFRESH share of
## the others) to the peers, in packets (host).
func _send() -> void:
	if multiplayer.get_peers().is_empty():
		return
	for p in _pack():
		sent_bytes += p.size()
		_snap.rpc(p)


func _pack() -> Array[PackedByteArray]:
	_snaps += 1
	var keys := PackedInt64Array()  # id << 16 | index: sorted, by id
	for i in foes.size():
		var id := foes[i].id
		var bits_on := st[i] | moving[i] * MOVING
		var all := (id + _snaps) % REFRESH == 0
		var moved := all or pos[i].distance_squared_to(sent_pos[i]) > STILL * STILL
		if moved or all or hp[i] != sent_hp[i] or bits_on != sent_bits[i]:
			keys.append(id << 16 | i)
	keys.sort()
	var out: Array[PackedByteArray] = []
	var b := StreamPeerBuffer.new()
	var prev := 0
	for key in keys:
		var i := key & 0xFFFF
		var id := key >> 16
		var all := (id + _snaps) % REFRESH == 0
		var flags := st[i] | moving[i] * MOVING
		sent_bits[i] = flags
		if all or pos[i].distance_squared_to(sent_pos[i]) > STILL * STILL:
			flags |= HAS_POS
			sent_pos[i] = pos[i]
		if all or hp[i] != sent_hp[i]:
			flags |= HAS_HP
			sent_hp[i] = hp[i]
		var gap := id - prev
		prev = id
		while gap >= 128:
			b.put_u8(gap & 127 | 128)
			gap >>= 7
		b.put_u8(gap)
		b.put_u8(flags)
		if flags & HAS_POS:
			b.put_u16(clampi(roundi(pos[i].x * Q), 0, 65535))
			b.put_u16(clampi(roundi(pos[i].y * Q), 0, 65535))
		if flags & HAS_HP:
			b.put_float(hp[i])
		if b.get_position() >= PACKET:
			out.append(b.data_array)
			b = StreamPeerBuffer.new()
			prev = 0
	if b.get_position() > 0:
		out.append(b.data_array)
	return out


@rpc("authority", "call_remote", "unreliable_ordered")
func _snap(data: PackedByteArray) -> void:
	var b := StreamPeerBuffer.new()
	b.data_array = data
	var id := 0
	while b.get_position() < data.size():
		var gap := 0
		var shift := 0
		var c := 128
		while c & 128:
			c = b.get_u8()
			gap |= (c & 127) << shift
			shift += 7
		id += gap
		var flags := b.get_u8()
		var at := Vector2.INF
		if flags & HAS_POS:
			at.x = b.get_u16() / Q
			at.y = b.get_u16() / Q
		var life := b.get_float() if flags & HAS_HP else NAN
		var f: Foe = _by_id.get(id)
		if not f:
			continue  # not told of it yet, or gone
		var i := f.i
		st[i] = flags & 31
		moving[i] = 1 if flags & MOVING else 0
		if flags & HAS_POS:
			goal[i] = at
			if pos[i].distance_to(at) > JUMP:
				pos[i] = at
				_stale = true
			glide[i] = pos[i].distance_to(at) / (SEND_DT * 1.25)  # a bit slower: still gliding when the next comes
		if flags & HAS_HP:
			hp[i] = life


# --- the look (every peer) ---------------------------------------------------------

## The game feel of its hits, from its synced hp (every peer): a damage
## number per hit (burns and poisons summed every DOT_EVERY s), the body
## recoiling from the nearest mage, and on a big one (a crit, BIG_HIT of its
## life) a hit-stop and a jolt of the camera. Look only.
func _feel(f: Foe, i: int, delta: float, mage: Node2D) -> void:
	var drop := f.shown - maxf(hp[i], 0.0)  # no overkill: what it had left
	f.shown = maxf(hp[i], 0.0)
	if drop >= 1.0:
		_struck(f, drop, mage)
	elif drop > 0.0:
		f.dot += drop
	f.dot_t += delta
	if f.dot_t >= DOT_EVERY:
		f.dot_t = 0.0
		if f.dot >= 1.0:
			Feel.number(pos[i], f.dot, Feel.DOT, f.height() + 0.4)
		f.dot = 0.0


func _struck(f: Foe, drop: float, mage: Node2D = null) -> void:
	var i := f.i
	var crit := Arena.clock - f.crit_at < CRIT_WINDOW
	Feel.number(pos[i], drop, Feel.CRIT if crit else Feel.HIT, f.height() + 0.4)
	if not mage:
		mage = nearest_player(get_tree().get_nodes_in_group("players"), pos[i])
	var big := crit or drop >= f.max_hp * BIG_HIT
	var dir := (pos[i] - mage.position).normalized() if mage else Vector2.ZERO
	var k := 1.0 if big else clampf(drop / f.max_hp * 3.0, 0.35, 1.0)
	if f.body:
		f.body.recoil(dir, k)
	else:
		b_kick[i] = View.at(dir).normalized() * Monster3D.RECOIL * k
		b_squash[i] = k
		b_flash[i] = Monster3D.FLASH
	if big:
		Feel.hitstop(0.07 if crit else 0.045)
		View.quake(0.3 if crit else 0.2)


## The bodies, once a frame: a boss's skeleton follows it; the others are
## posed and written into their crowd (seen ones only, MonsterCrowd.seen).
func _process(delta: float) -> void:
	_send_t += delta
	if multiplayer.is_server() and _send_t >= SEND_DT:
		_send_t = fmod(_send_t, SEND_DT)
		_send()
	var vp := get_viewport()
	var seen := MonsterCrowd.seen(vp.get_camera_3d() if vp else null)
	var per := _k / float(Engine.physics_ticks_per_second) if multiplayer.is_server() else 0.0  # peers glide on their own
	for i in foes.size():
		var f := foes[i]
		f.voice_in -= delta
		if f.voice_in <= 0.0:
			f.voice_in = randf_range(6.0, 14.0) * (0.6 if f.data.get("boss", false) else 1.0)
			Sfx.voice(f.kind, pos[i])
		if f.body:
			f.body.follow(f, delta)
		else:
			_pose(f, i, delta, seen, per)


## Port of Monster3D.follow for a crowd's body: where it stands and faces, the
## move it plays, its hit flash and lean, its statuses' tint and effects.
## `per`: s between two of its ticks (host), its body drawn between them.
func _pose(f: Foe, i: int, delta: float, seen: Rect2, per := 0.0) -> void:
	b_age[i] += delta
	var p := pos[i]
	if per > 0.0:
		since[i] += delta
		p = last[i].lerp(p, minf(since[i] / per, 1.0))
	var at := View.at(p, f.lift + (sin(b_age[i] * 3.0) * 0.1 if f.lift > 0.0 else 0.0))
	var yaw := View.yaw(angle[i]) + PI  # the models face +z
	if not f.fx and not seen.has_point(Vector2(at.x, at.z)):  # off screen: its clock runs, nothing more
		b_t[i] += delta * b_rate[i] * b_pace[i]
		b_blend[i] = 0.0
		b_flash[i] = -delta
		b_kick[i] = Vector3.ZERO
		b_hp[i] = hp[i]
		return
	if b_age[i] < Monster3D.RISE:  # climbs out of the ground
		at.y -= (1.0 - ease(b_age[i] / Monster3D.RISE, 0.4)) * f.height()
	var bits_on := st[i]
	var acting := act_t[i] > 0.0 and f.act != ""
	var m := Monster3D.want(f.look, f.act if acting else "", moving[i] == 1, f.runs)
	if m != f.move or m == "idle" and MonsterCrowd.ended(f.clip, b_t[i]):
		_play_clip(f, i, m, f.act_len if acting else 0.0)
	if f.move == "idle" or f.move == "walk" or f.move == "run":
		b_pace[i] = clampf(1.0 if acting or not moving[i] else Monster3D.pace(speed[i], f.runs, f.scale), 0.5, 2.5)
	if b_hp[i] >= 0.0 and hp[i] < b_hp[i] - 0.5:  # its hp dropped: a white flash and a jolt
		b_flash[i] = Monster3D.FLASH
		b_squash[i] = maxf(b_squash[i], 0.3)
	b_hp[i] = hp[i]
	var basis := Basis.from_scale(Vector3.ONE * f.scale)
	if b_flash[i] > -delta or b_kick[i].length_squared() > 1e-6:  # until it settles back
		b_flash[i] -= delta
		basis = Monster3D.lean(b_kick[i], yaw, b_squash[i] * maxf(b_flash[i], 0.0) / Monster3D.FLASH, f.scale)
	b_kick[i] *= exp(-10.0 * delta)
	at += b_kick[i]
	if bits_on != f.worn and (f.fx or _fx_n < FX_MAX):  # past FX_MAX, its tint alone shows them
		if not f.fx:
			f.fx = Node3D.new()
			add_child(f.fx)
			_fx_n += 1
		Monster3D.wear(f.effects, f.fx, f.look, radius[i] * View.PX, f.height(), bits_on)
		f.worn = bits_on
	if f.fx:
		f.fx.position = at
		f.fx.rotation.y = yaw
	var dt := delta * Monster3D.rate(bits_on)
	b_t[i] += dt * b_rate[i] * b_pace[i]
	b_blend[i] = maxf(b_blend[i] - dt / Monster3D.BLEND, 0.0)
	if seen.has_point(Vector2(at.x, at.z)):
		f.crowd.put(Transform3D(Basis(Vector3.UP, yaw) * basis, at), Monster3D.tint(bits_on, b_flash[i] > 0.0),
			MonsterCrowd.pose(f.clip, b_t[i], b_from[i], b_blend[i], 0.0))


## The row (MonsterCrowd) its crowd's body shows now; -1 when it has none.
func row(f: Foe) -> float:
	return f.clip[0] + roundf(MonsterCrowd.frame(f.clip, b_t[f.i])) if f.clip else -1.0


## Its crowd's body plays move `m` (Monster3D.MOVES); `time`: s it lasts (sped
## up to fit), 0: its own pace. It blends from where the last one was.
func _play_clip(f: Foe, i: int, m: String, time: float) -> void:
	var a := Monster3D.move_anim(f.look, m)
	if not f.crowd.clips.has(a):
		return
	if f.clip:
		b_from[i] = row(f)
		b_blend[i] = 1.0
	f.move = m
	f.clip = f.crowd.clips[a]
	b_t[i] = 0.0
	b_rate[i] = clampf(f.clip[2] / time, 0.6, 3.0) if time > 0.0 else 1.0


# --- what the enemies cast: every peer draws it, the host hurts --------------------

@rpc("authority", "call_local", "unreliable_ordered")
func _spawn_shot(at: Vector2, velocity: Vector2, dmg: float, fx: String, fire: bool, from: int) -> void:
	Sfx.play("shot", at)
	var s := Shot.new()
	s.from = _by_id.get(from)
	s.position = at
	s.velocity = velocity
	s.damage = dmg
	s.fx = fx
	s.fire = fire
	get_parent().add_child(s)


@rpc("authority", "call_local", "reliable")
func _play(id: int, anim: String, duration: float) -> void:
	var f: Foe = _by_id.get(id)
	if f:
		f.act = anim
		f.act_len = duration
		act_t[f.i] = duration


## A zone: warns for `delay` seconds, then hurts once (`damage`) and/or
## every second for `linger` seconds (`dps`), showing effect `fx`
## (Zone.FX_LEN). Damage 0: a warning (or an effect) only.
@rpc("authority", "call_local", "reliable")
func _zone(at: Vector2, r: float, delay: float, damage: float, dps: float, color: Color, linger: float, fx: String) -> void:
	var z := Zone.new()
	z.position = at
	z.radius = r
	z.delay = delay
	z.damage = damage
	z.dps = dps
	z.color = color
	z.linger = linger
	z.fx = fx
	get_parent().add_child(z)


@rpc("authority", "call_local", "reliable")
func _beam(at: Vector2, rot: float, length: float, delay: float, time: float, dps: float) -> void:
	var b := Beam.new()
	b.position = at
	b.rotation = rot
	b.length = length
	b.delay = delay
	b.time = time
	b.dps = dps
	get_parent().add_child(b)


## One enemy: a handle on its index in the horde's arrays, with its cold data.
## Implements the target interface used by SpellBody: position, radius, hp,
## take_damage, add_status, push. Freed once it is gone.
class Foe extends Object:
	var h: Horde
	var i := -1  # its index in the arrays (moves when another one goes)
	var id := 0  # the same on every peer
	var kind := "skeleton"
	var data := {}  # its Run.ENEMIES entry, scaled to the wave
	var ai := "chase"  # data's, read every tick
	var spells := []
	var boss := false
	var fire := false
	var max_hp := 20.0
	var damage := 10.0  # of its touch
	var xp := 1
	var gold := 1
	var target: Node2D  # the mage it walks onto (host)
	var predicts := false  # leads its mage (PREDICT_SHARE of them, see lead)
	var timers := []  # seconds until each of data.spells
	var later := []  # [s left, Callable]: the delayed parts of its spells (host)
	var lunge := 0.0  # s left of its doom's flight onto its mage
	var lunge_dmg := 0.0
	var crit_at := -1.0  # Arena.clock of its last critical hit (SpellBody): its number shows it
	var act := ""  # a special move playing (SPELL_ANIM), for act_time s
	var act_len := 1.0
	var voice_in := randf_range(1.0, 10.0)  # s until it groans (Sfx.voice), on every peer
	var heard := 0.0  # hp at the last hit sound: hosts and peers hear hits on the synced hp
	var shown := 0.0  # hp at the last tick (Horde._feel)
	var dot := 0.0  # burn and poison damage not shown yet
	var dot_t := 0.0
	# its look
	var look := "skeleton"
	var body: Monster3D  # a boss's skeleton; the others are their crowd's instances
	var crowd: MonsterCrowd
	var scale := 1.0  # Monster3D.scale_for its look and radius
	var lift := 0.0  # m it floats
	var clip := []  # MonsterCrowd.clips entry playing
	var move := ""  # the move it plays (Monster3D.MOVES)
	var runs := false  # runs rather than walks (Monster3D.runs)
	var fx: Node3D  # its effects' node (auras, statuses), once it wears some
	var effects := {}  # fx name -> its node
	var worn := 0  # the statuses its effects show (bits)

	var position: Vector2:
		get: return h.pos[i]
		set(v):
			h.pos[i] = v
			h._stale = true
	var hp: float:
		get: return h.hp[i]
		set(v): h.hp[i] = v
	var radius: float:
		get: return h.radius[i]
	var speed: float:
		get: return h.speed[i]
		set(v): h.speed[i] = v
	var knock: Vector2:
		get: return h.knock[i]
		set(v): h.knock[i] = v
	var windup: float:
		get: return h.windup[i]
		set(v): h.windup[i] = v
	var angle: float:
		get: return h.angle[i]
	var moving: bool:
		get: return h.moving[i] == 1
	var act_time: float:
		get: return h.act_t[i]
	## Its statuses: name -> [power, s left] (a copy, host).
	var statuses: Dictionary:
		get:
			var out := {}
			for s in NS:
				if h.st[i] & (1 << s):
					out[STATUSES[s]] = [h.power[i * NS + s], h.left[i * NS + s]]
			return out

	func _init(horde: Horde, index: int, foe_id: int, k: String, s: Dictionary) -> void:
		h = horde
		i = index
		id = foe_id
		kind = k
		data = s
		max_hp = s.hp
		damage = s.damage
		xp = s.xp
		gold = s.gold
		ai = s.get("ai", "chase")
		spells = s.get("spells", [])
		boss = s.get("boss", false)
		fire = s.get("fire", false)
		predicts = randf() < PREDICT_SHARE
		timers = spells.map(func(sp): return sp.every * randf_range(0.5, 1.0))

	func bits() -> int:
		return h.bits(i)

	## Its height in m (for effects over its head).
	func height() -> float:
		return body.height() if body else crowd.top * scale

	func take_damage(amount: float) -> void:
		if hp <= 0.0:
			return
		hp -= amount
		if hp <= 0.0:
			h.killed.emit(self)
			var gunk: Array = data.get("gunk", [])
			if gunk:  # a poison pool where it falls, see-through a little (zone.gdshader: alpha x color.a)
				h._zone.rpc(position, gunk[0], 0.0, 0.0, damage * data.effect[1], Color(data.color, 0.7), gunk[1], "poison")
			h._die(self)

	func add_status(status: String, p: float, duration: float) -> void:
		var s := STATUSES.find(status)
		if s < 0 or duration <= 0.0:
			return
		var k := i * NS + s
		h.power[k] = maxf(h.power[k], p)
		h.left[k] = maxf(h.left[k], duration)
		h.st[i] |= 1 << s

	func clear_status(status: String) -> void:
		var s := STATUSES.find(status)
		h.power[i * NS + s] = 0.0
		h.left[i * NS + s] = 0.0
		h.st[i] &= ~(1 << s)

	func push(velocity: Vector2) -> void:
		knock += velocity * data.get("heavy", 1.0)

	## Plays move `anim` (SPELL_ANIM) for `duration` s, on every peer.
	func play(anim: String, duration: float) -> void:
		h._play.rpc(id, anim, duration)

	## Its "effect" (Run.ENEMIES) on mage `p`, from its touch or its shots.
	func _afflict(p: Node2D) -> void:
		var e: Array = data.get("effect", [])
		if e:
			p.afflict(e[0], e[1] * (damage if e[0] == "poison" else 1.0), e[2])

	## From it to where its mage (`to`: from it to the mage) will be when
	## something at `v` px/s from it gets there (its mage's velocity kept, at most
	## PREDICT_MAX ahead); `to` itself when it does not predict.
	func lead(to: Vector2, v: float) -> Vector2:
		if not predicts or not is_instance_valid(target) or v <= 0.0:
			return to
		var at := to
		for k in 3:  # a few fixed-point steps of the interception time
			at = to + target.velocity * minf(at.length() / v, PREDICT_MAX)
		return at

	## Where its mage will be in `t` s (its velocity kept) when it predicts,
	## where it stands otherwise: the spot its ground attacks fall on.
	func ahead(t: float) -> Vector2:
		return target.position + (target.velocity * minf(t, PREDICT_MAX) if predicts else Vector2.ZERO)

	## Its walking speed toward its mage (`to`): a boss out of cast range
	## (in_view) outruns the mage, so kiting never keeps it from casting.
	func walk_speed(to: Vector2) -> float:
		if boss and not in_view(to):
			return maxf(speed, target.stats.speed * BOSS_CATCH_UP)
		return speed

	## A shooter (a monster standing still to shoot, with shots, not a boss) shoots from
	## anywhere on the map's ground, however far its mage.
	func snipes() -> bool:
		return data.get("ai", "chase") == "still" and data.get("spells") and not data.get("boss", false) and Arena.on_ground(position, radius)

	## Whether its mage (`to`: from it to the mage) would see all of it on a
	## 16:9 screen centred on the mage (VIEW).
	func in_view(to: Vector2) -> bool:
		return absf(to.x) <= VIEW.x - radius and absf(to.y) <= VIEW.y - radius

	## The direction its AI walks toward its mage (`to`: from it to the mage).
	func steer(to: Vector2) -> Vector2:
		return h._steer(self, i, to, in_view(to))

	## Casts spell `sp` at its mage (`to`: from it to the mage). False when it
	## does not fit now (out of reach, too many enemies...): tried again next frame.
	func cast(sp: Dictionary, to: Vector2) -> bool:
		if not in_view(to) and not snipes():
			return false
		var dmg: float = damage * sp.get("dmg", 0.8)
		var d := to.length()
		var color := Color(data.color)
		match sp.type:
			"bolt":
				var v := 400.0 if data.get("shot", "").ends_with("arrow") else 340.0  # archers' arrows fly faster than orbs
				_shot(lead(to, v).normalized(), v, dmg)
			"ring":  # shots all around
				var a := randf() * TAU
				for k in sp.count:
					_shot(Vector2.from_angle(a + TAU * k / sp.count), 235.0, dmg)
			"puddle":  # a poison pool where the mage stands
				if d > 550.0:
					return false
				var at := ahead(1.0)
				h._zone.rpc(at, sp.radius, 1.0, 0.0, dmg, color, sp.get("linger", 4.0), sp.get("fx", "poison"))
				if sp.get("imps", 0) > 0:  # hatching from the fire once it lands
					later.append([1.0, _hatch.bind(at, sp.imps)])
			"burst":  # volleys of missiles at the mage
				for b in sp.bursts:
					later.append([b * 0.3, _volley.bind(sp.count, dmg)])
			"laser":  # stands still, a line warns, then it burns along it
				windup = LASER_WARN + sp.time
				h._beam.rpc(position, to.angle(), sp.length, LASER_WARN, sp.time, dmg)
			"teleport":  # vanishes, then bites where the mage stood (or will be)
				windup = BITE_WARN
				var at := ahead(BITE_WARN)
				h._zone.rpc(position, radius, 0.0, 0.0, 0.0, color, 0.0, "shadow")
				h._zone.rpc(at, radius, BITE_WARN, 0.0, 0.0, color, 0.0, "")
				later.append([BITE_WARN, _bite.bind(at, damage * sp.dmg)])
			"doom":  # unblockable: flies onto its mage, strikes it wherever it went
				windup = DOOM_WARN
				lunge = DOOM_WARN
				lunge_dmg = dmg
			"summon":
				if h.foes.size() >= CROWD:
					return false
				for k in sp.count:
					var at := position + Vector2.from_angle(randf() * TAU) * (radius + 20.0)
					h._zone.rpc(at, 24.0, 0.0, 0.0, 0.0, color, 0.0, "summon")
					h.summoned.emit(sp.kind, at, sp.get("hp", 1.0))
		return true

	## A volley of `count` missiles side by side at its mage.
	func _volley(count: int, dmg: float) -> void:
		var dir := lead(target.position - position, 390.0).normalized()
		for k in count:
			_shot(dir.rotated((k - (count - 1) / 2.0) * 0.2), 390.0, dmg)

	## Appears at `at` and bites the mages there.
	func _bite(at: Vector2, dmg: float) -> void:
		position = Arena.slide(at, Vector2.ZERO, radius)
		h._zone.rpc(position, radius, 0.0, 0.0, 0.0, Color(data.color), 0.0, "shadow")
		play("attack", 0.4)
		for p in h.get_tree().get_nodes_in_group("players"):
			if p.hp > 0.0 and position.distance_to(p.position) < radius + p.radius + 10.0:
				p.hurt(dmg)
		h.cooldown[i] = 0.6  # the bite is its touch

	## Its doom on mage `p`, wherever it stands: through its shield and armor.
	func _doom(p: Node2D, dmg: float) -> void:
		if is_instance_valid(p) and p.hp > 0.0:
			h._zone.rpc(p.position, p.radius * 2.5, 0.0, 0.0, 0.0, Color(data.color), 0.0, "shadow")
			p.hurt(dmg, false, false, true)
			h.cooldown[i] = 0.6  # the strike is its touch

	## `n` imps out of a landed fireball at `at`.
	func _hatch(at: Vector2, n: int) -> void:
		for k in n:
			if h.foes.size() >= CROWD:
				return
			h.summoned.emit("hell_imp", at + Vector2.from_angle(randf() * TAU) * randf_range(10.0, 40.0), 1.0)

	func _shot(dir: Vector2, v: float, dmg: float) -> void:
		h._spawn_shot.rpc(position, dir * v, dmg, data.get("shot", "bolt"), data.get("fire", false), id)


## A fallen enemy (main.gd _killed): its body plays its death where it fell,
## turned as it was, blending from the pose it had (`from`, a row of its
## crowd: no snap upright), then burns away into wisps; its crowd draws it. Past
## CORPSES of them at once (a horde dying), only the wisps.
class Corpse extends Node2D:
	const FALL := 0.9  # s of its death move
	const BURN := 0.7  # s burning away after it
	const CORPSES := 40
	const BIG := 18.0  # px of hit radius from which a death stops time a moment
	static var alive := 0
	var look := "skeleton"
	var radius := 12.0
	var angle := PI / 2.0
	var from := -1.0
	var age := 0.0
	var crowd: MonsterCrowd
	var _clip := []
	var _rate := 1.0
	var _basis := Basis()
	var _lift := 0.0
	var _throw := Vector3.ZERO  # m it is thrown away from its killer over its fall

	func _ready() -> void:
		alive += 1
		if alive > CORPSES:
			_wisps()
			queue_free()
			return
		_burst()
		if not Monster3D.crowded(look):
			return
		crowd = MonsterCrowd.of(look)
		_clip = crowd.clips.get(Monster3D.move_anim(look, "death"), [])
		_rate = clampf(_clip[2] / FALL, 0.6, 3.0) if _clip else 1.0
		_lift = Monster3D.LOOKS[look].get("float", 0.0)
		_basis = Basis(Vector3.UP, View.yaw(angle) + PI) * Basis.from_scale(Vector3.ONE * Monster3D.scale_for(look, radius))

	## The blow that killed it: a burst of bone chunks and sparks of its eyes'
	## color thrown away from the nearest mage, a flash, the camera jolted (a
	## big one also stops time a moment). Look only.
	func _burst() -> void:
		var c: Color = Monster3D.LOOKS.get(look, {}).get("eyes", Color(0.35, 0.95, 1.0))
		var r := radius * View.PX
		var away := Vector2.ZERO
		var best := INF
		for p in get_tree().get_nodes_in_group("players"):
			if p.position.distance_squared_to(position) < best:
				best = p.position.distance_squared_to(position)
				away = (position - p.position).normalized()
		_throw = View.at(away).normalized() * r * 1.2
		var parent := get_parent() if get_parent() else self
		MonsterFx.burst(parent, View.at(position, r) + _throw * 0.3, 12 + int(radius / 2.0), 0.9, r * 0.5, 3.0 + r * 3.0,
			[Color(0.95, 0.9, 0.8, 1.0), Color(0.6, 0.55, 0.5, 0.0)], r * 0.18, 9.0, 60.0, true)  # chunks
		MonsterFx.burst(parent, View.at(position, r), 16, 0.5, r * 0.3, 4.0 + r * 3.0,
			[Color(c * 2.0, 1.0), Color(c, 0.0)], r * 0.08, 0.0, 180.0, true)  # sparks
		View.flash(position, radius * 6.0, 0.35, c.lerp(Color.WHITE, 0.5))
		if radius >= BIG:
			Feel.hitstop(0.06)
		View.quake(0.28 if radius >= BIG else 0.14)

	func _exit_tree() -> void:
		alive -= 1

	func _process(delta: float) -> void:
		var was := age
		age += delta
		if not crowd:
			return
		if was < FALL and age >= FALL:
			_wisps()
		if age > FALL + BURN:
			queue_free()
			return
		var at := View.at(position, _lift) + _throw * ease(minf(age / FALL, 1.0), 0.3)
		var blend := 1.0 - age / Monster3D.BLEND if from >= 0.0 else 0.0
		crowd.put(Transform3D(_basis, at), Color(0, 0, 0, 0),
			MonsterCrowd.pose(_clip, age * _rate, maxf(from, 0.0), blend, clampf((age - FALL) / BURN, 0.0, 1.0)))

	## Its soul leaving: wisps of its eyes' color rising.
	func _wisps() -> void:
		var c: Color = Monster3D.LOOKS.get(look, {}).get("eyes", Color(0.35, 0.95, 1.0))
		var r := radius * View.PX
		MonsterFx.burst(get_parent() if get_parent() else self, View.at(position, r), 10, 0.8, r * 0.6, 1.5,
			[Color(c, 0.0), Color(c * 1.5, 0.9), Color(c, 0.0)], r * 0.4, -1.5, 30.0, true)


## A laser cast by an enemy (see _beam): a line warns for `delay` s, then it
## burns the mages on it (`dps`) for `time` s; hurts on the host only.
class Beam extends Node2D:
	const WIDTH := 28.0
	var length := 500.0
	var delay := 0.7
	var time := 1.5
	var dps := 30.0
	var age := 0.0
	var look: Node3D

	func _ready() -> void:
		Sfx.play("laser", position)
		look = MonsterFx.beam(length, WIDTH)
		add_child(look)
		look.position = View.at(position)
		look.rotation.y = View.yaw(rotation)
		MonsterFx.set_beam(look, age, delay, time)

	func _process(_delta: float) -> void:
		MonsterFx.set_beam(look, age, delay, time)

	func _physics_process(delta: float) -> void:
		age += delta
		if age >= delay and multiplayer.is_server():
			var dir := Vector2.from_angle(rotation)
			for p in get_tree().get_nodes_in_group("players"):
				var q := Geometry2D.get_closest_point_to_segment(p.position, position, position + dir * length)
				if p.hp > 0.0 and p.position.distance_to(q) < WIDTH / 2.0 + p.radius:
					p.hurt(dps * delta)
		if age > delay + time:
			queue_free()


## A ground zone cast by an enemy (see _zone); hurts mages on the host only.
## Its look: a warning ring filling up for `delay` s, then its effect
## (MonsterFx: a poison pool, a fire pit, smoke, the cracks of a summoning).
class Zone extends Node2D:
	## s each effect plays once (it lasts `linger` s when longer)
	const FX_LEN := {"shadow": 0.6, "summon": 0.9, "poison": 0.5, "fire_pool": 0.5, "": 0.25}
	const SOUNDS := {"shadow": "vanish", "summon": "summon", "poison": "splat", "fire_pool": "flames"}  # Sfx, as it lands
	var radius := 50.0
	var delay := 1.0
	var damage := 0.0
	var dps := 0.0
	var linger := 0.0
	var color := Color.RED
	var fx := ""
	var age := 0.0
	var look := Node3D.new()
	var _warn: MeshInstance3D
	var _plane: MeshInstance3D

	func _ready() -> void:
		add_child(look)
		look.position = View.at(position)
		if delay > 0.0:
			_warn = MonsterFx.zone_plane(radius * View.PX, color, 0)
			look.add_child(_warn)
		else:
			_land()

	func _physics_process(delta: float) -> void:
		var was := age
		age += delta
		if was < delay and age >= delay and delay > 0.0:
			_land()
		if age >= delay and multiplayer.is_server():
			for p in get_tree().get_nodes_in_group("players"):
				if p.hp > 0.0 and position.distance_to(p.position) < radius + p.radius:
					if was < delay and damage > 0.0:
						p.hurt(damage, fx == "fire_pool", fx == "poison")
					if dps > 0.0:
						p.hurt(dps * delta, fx == "fire_pool", fx == "poison")
		if age > delay + maxf(linger, _fx_len()):
			queue_free()

	func _process(_delta: float) -> void:
		if _warn:
			_warn.set_instance_shader_parameter("progress", clampf(age / delay, 0.0, 1.0))
		if _plane:
			_plane.set_instance_shader_parameter("fade", clampf((delay + maxf(linger, _fx_len()) - age) / 0.4, 0.0, 1.0))

	## Seconds the effect plays once.
	func _fx_len() -> float:
		return FX_LEN.get(fx, 0.25)

	## The warning is over: its effect shows.
	func _land() -> void:
		if _warn:
			_warn.queue_free()
			_warn = null
		if MonsterFx.ZONE_MODES.has(fx):
			_plane = MonsterFx.zone_plane(radius * View.PX * (1.15 if fx != "summon" else 1.0), color, MonsterFx.ZONE_MODES[fx])
			_plane.position.y = 0.03
			look.add_child(_plane)
			if linger > 0.0:
				MonsterFx.zone_life(fx, radius * View.PX, look)
		MonsterFx.zone_burst(fx, get_parent() if get_parent() else self, look.position, radius * View.PX, color)
		if fx in SOUNDS:
			Sfx.play(SOUNDS[fx], position)


## An enemy projectile: flies straight, hurts a mage on touch (on the host;
## peers only draw it). Its look: MonsterFx.shot.
class Shot extends Node2D:
	const RADIUS := 12.0  # px: wider than its look, so it is hard to dodge by a hair
	var velocity := Vector2.ZERO
	var damage := 5.0
	var fx := "bolt"
	var fire := false  # fire damage (Player.hurt)
	var from: Object  # its Foe, for its effect (may be gone by the hit)
	var age := 0.0
	var look: Node3D

	func _ready() -> void:
		add_to_group("shots")  # repelled by spells (SpellBody._repel_shots)
		look = MonsterFx.shot(fx)
		add_child(look)
		_process(0.0)

	func _process(delta: float) -> void:
		look.position = View.at(position, MonsterFx.SHOT_HEIGHT)
		look.rotation.y = View.yaw(velocity.angle())
		var spin := look.get_node_or_null("Spin")
		if spin:
			spin.rotate_x(delta * 18.0)

	func _physics_process(delta: float) -> void:
		position += velocity * delta
		age += delta
		var hit: Node2D = null
		for p in get_tree().get_nodes_in_group("players"):
			if p.hp > 0.0 and position.distance_to(p.position) < RADIUS + p.radius:
				hit = p
		if hit:
			if multiplayer.is_server():
				hit.hurt(damage, fire)
				if is_instance_valid(from):
					from._afflict(hit)
			MonsterFx.impact(get_parent(), look.position, MonsterFx.SHOTS.get(fx, MonsterFx.SHOTS.bolt)[0])
			queue_free()
		elif not Arena.RECT.has_point(position):  # flies until it leaves the map
			queue_free()
