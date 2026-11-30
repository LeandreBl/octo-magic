extends Node2D
## An enemy. Implements the target interface used by SpellBody.
## Kinds, AIs and spells come from Run.ENEMIES (passed to setup as stats):
## the AI moves it, each of its spells is cast on its own timer (see cast).
## Coop: simulated on the host, chasing the nearest mage standing; peers get
## its position, hp and statuses, and draw its shots and zones.
## Look: a 3D body (Monster3D, by its look), turned toward where it goes (or
## its mage when still), playing its moves; its attacks' effects (Shot, Zone,
## Beam) in MonsterFx.

signal killed(enemy: Node2D)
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
const WAY_EVERY := 6  # physics frames between two Arena.way of an enemy away from its mage (staggered)
const WAY_NEAR := 120.0  # px: closer to its mage, every other frame
const DOT_EVERY := 0.5  # s between two numbers of its burns and poisons
const CRIT_WINDOW := 0.25  # s a critical hit marks its hp drop (crit_at)
const BIG_HIT := 0.3  # of its max hp in one hit: a big one (hit-stop, camera)

var kind := "skeleton"
var data := {}  # its Run.ENEMIES entry, scaled to the wave
var target: Node2D
var hp := 20.0
var max_hp := 20.0
var speed := 80.0
var radius := 12.0
var touch_damage := 10.0
var xp := 1
var gold := 1
var statuses := {}  # name -> [power, time_left]
var knock := Vector2.ZERO
var hit_cooldown := 0.0
var timers := []  # seconds until each of data.spells
var windup := 0.0  # laser, teleport: standing still until it ends
var _lunge := 0.0  # s left of its doom's flight onto its mage
var _lunge_dmg := 0.0
var age := 0.0
var _later := []  # [s left, Callable]: the delayed parts of its spells (host)
var _heard_hp := 0.0  # hp at the last hit sound: hosts and peers hear hits on the synced hp
var _last_pos := Vector2.ZERO
var _angle := PI / 2.0  # its heading: from the synced position (or the nearest mage), the same on every peer
var _moving := false
var _act := ""  # a special move playing (SPELL_ANIM), for _act_time seconds
var _act_time := 0.0
var _act_len := 1.0
var predicts := false  # leads its mage (PREDICT_SHARE of them, see lead)
var _way := Vector2.ZERO  # its last Arena.way (_steer)
var body: Monster3D  # its look
var _voice_in := randf_range(1.0, 10.0)  # s until it groans (Sfx.voice), on every peer
var crit_at := -1.0  # Arena.clock of its last critical hit (SpellBody): its number shows it
var _shown_hp := 0.0  # hp at the last frame (_feel)
var _dot := 0.0  # burn and poison damage not shown yet
var _dot_t := 0.0

func setup(k: String, s: Dictionary) -> void:
	kind = k
	data = s
	max_hp = s.hp
	hp = s.hp
	speed = s.speed
	radius = s.radius
	touch_damage = s.damage
	xp = s.xp
	gold = s.gold
	_heard_hp = hp
	_shown_hp = hp
	predicts = randf() < PREDICT_SHARE
	timers = s.get("spells", []).map(func(sp): return sp.every * randf_range(0.5, 1.0))


func _ready() -> void:
	add_to_group("enemies")
	body = Monster3D.make(data.get("look", kind), radius)
	add_child(body)
	if data.get("boss", false):
		_voice_in = 0.5  # it roars as it comes
		body.rise = Staging.RISE  # under the ground from its first frame
		Staging.boss.call_deferred(self)  # its parent is busy adding it: the staging joins next


func _process(delta: float) -> void:
	body.follow(self, delta)
	_voice_in -= delta
	if _voice_in <= 0.0:
		_voice_in = randf_range(6.0, 14.0) * (0.6 if data.get("boss", false) else 1.0)
		Sfx.voice(kind, global_position)


## The game feel of its hits, from its synced hp (every peer): a damage
## number per hit (burns and poisons summed every DOT_EVERY s), the body
## recoiling from the nearest mage, and on a big one (a crit, BIG_HIT of its
## life) a hit-stop and a jolt of the camera. Look only.
func _feel(delta: float) -> void:
	var drop := _shown_hp - maxf(hp, 0.0)  # no overkill: what it had left
	_shown_hp = maxf(hp, 0.0)
	if drop >= 1.0:
		_struck(drop)
	elif drop > 0.0:
		_dot += drop
	_dot_t += delta
	if _dot_t >= DOT_EVERY:
		_dot_t = 0.0
		if _dot >= 1.0:
			Feel.number(position, _dot, Feel.DOT, body.height() + 0.4)
		_dot = 0.0


func _struck(drop: float) -> void:
	var crit := Arena.clock - crit_at < CRIT_WINDOW
	Feel.number(position, drop, Feel.CRIT if crit else Feel.HIT, body.height() + 0.4)
	var mage := nearest_player(self)
	var big := crit or drop >= max_hp * BIG_HIT
	if body:
		body.recoil((position - mage.position).normalized() if mage else Vector2.ZERO, 1.0 if big else clampf(drop / max_hp * 3.0, 0.35, 1.0))
	if big:
		Feel.hitstop(0.07 if crit else 0.045)
		View.quake(0.3 if crit else 0.2)


func _exit_tree() -> void:
	if maxf(hp, 0.0) < _shown_hp:  # the killing blow: freed before its frame showed it
		_struck(_shown_hp - maxf(hp, 0.0))


func take_damage(amount: float) -> void:
	if hp <= 0.0:
		return
	hp -= amount
	if hp <= 0.0:
		killed.emit(self)
		var gunk: Array = data.get("gunk", [])
		if gunk:  # a poison pool where it falls, see-through a little (zone.gdshader: alpha x color.a)
			_zone.rpc(position, gunk[0], 0.0, 0.0, touch_damage * data.effect[1], Color(data.color, 0.7), gunk[1], "poison")
		queue_free()


func add_status(status: String, power: float, duration: float) -> void:
	var cur: Array = statuses.get(status, [0.0, 0.0])
	statuses[status] = [maxf(cur[0], power), maxf(cur[1], duration)]


func push(velocity: Vector2) -> void:
	knock += velocity * data.get("heavy", 1.0)


## The nearest mage standing (and passing `ok`, if given), or null.
static func nearest_player(from: Node2D, ok := Callable()) -> Node2D:
	var best: Node2D = null
	for p in from.get_tree().get_nodes_in_group("players"):
		if p.hp > 0.0 and (not ok.is_valid() or ok.call(p)) and (not best or from.position.distance_squared_to(p.position) < from.position.distance_squared_to(best.position)):
			best = p
	return best


func _physics_process(delta: float) -> void:
	var step := position - _last_pos
	_last_pos = position
	_moving = step.length() > 0.2
	var near_mage := nearest_player(self)
	var heading := step if _moving or not near_mage else near_mage.position - position
	if heading.length() > 0.2:
		_angle = lerp_angle(_angle, heading.angle(), minf(1.0, 10.0 * delta))
	_act_time -= delta
	if hp < _heard_hp - 1.0:  # not every tick of burn or poison
		Sfx.play("hit", global_position)
		_heard_hp = hp
	_heard_hp = maxf(_heard_hp, hp)  # healed
	_feel(delta)
	if not multiplayer.is_server():
		return
	age += delta
	if near_mage:
		target = near_mage
	elif not is_instance_valid(target):  # out while every mage is down: onto the nearest body
		for p in get_tree().get_nodes_in_group("players"):
			if not target or position.distance_squared_to(p.position) < position.distance_squared_to(target.position):
				target = p
	var slow := 1.0
	for s in statuses.keys():
		var p: float = statuses[s][0]
		statuses[s][1] -= delta
		match s:
			"burn", "poison": take_damage(p * delta)
			"slow": slow *= 1.0 / (1.0 + p * 0.5)
			"freeze", "stun": slow = 0.0
		if statuses[s][1] <= 0.0:
			statuses.erase(s)
	if hp <= 0.0 or not is_instance_valid(target):
		return
	var fallen: bool = target.hp <= 0.0  # every mage down: the horde still flocks onto its body (main.gd DYING)
	for l in [] if fallen else _later.duplicate():
		l[0] -= delta
		if l[0] <= 0.0:
			_later.erase(l)
			l[1].call()
	var to := target.global_position - global_position
	var motion := _steer(to) * walk_speed(to) * slow
	windup -= delta
	if windup > 0.0:
		motion = Vector2.ZERO
	if _lunge > 0.0:  # its doom: flies onto its mage, wherever it goes
		motion = to / maxf(_lunge, delta)
		_lunge -= delta
		if _lunge <= 0.0:
			_doom(target, _lunge_dmg)
	# fully out of the mages (they are not pushed back), half out of each other enemy
	var apart := Arena.apart(self, Arena.neighbours(self)) + 2.0 * Arena.apart(self, get_tree().get_nodes_in_group("players"))
	position = Arena.slide(position, (motion + knock) * delta + apart, radius)
	knock = knock.move_toward(Vector2.ZERO, 1500.0 * delta)
	hit_cooldown -= delta
	if fallen:
		return
	if to.length() < radius + target.radius + TOUCH_REACH and hit_cooldown <= 0.0:
		hit_cooldown = 0.6
		target.hurt(touch_damage, data.get("fire", false))
		_afflict(target)
		if _act_time <= 0.0:
			_play.rpc("attack", 0.4)
	var spells: Array = data.get("spells", [])
	for i in spells.size():
		timers[i] -= delta * slow
		if timers[i] <= 0.0 and windup <= 0.0 and cast(spells[i], to):
			timers[i] = spells[i].every
			if SPELL_ANIM.has(spells[i].type):
				_play.rpc(SPELL_ANIM[spells[i].type][0], SPELL_ANIM[spells[i].type][1])


## Its "effect" (Run.ENEMIES) on mage `p`, from its touch or its shots.
func _afflict(p: Node2D) -> void:
	var e: Array = data.get("effect", [])
	if e:
		p.afflict(e[0], e[1] * (touch_damage if e[0] == "poison" else 1.0), e[2])


## The direction its AI walks, `to`: from it to its mage. It goes toward the
## mage around the walls (Arena.way: every WAY_EVERY frames when far, every
## other one when near; a crowd's worth of them is the host's heaviest work).
func _steer(to: Vector2) -> Vector2:
	var ai: String = data.get("ai", "chase")
	if not _way or (Engine.get_physics_frames() + get_instance_id()) % (2 if to.length() < WAY_NEAR else WAY_EVERY) == 0:
		_way = Arena.way(position, position + to, radius)
	var w := _way
	if predicts and w.dot(to.normalized()) > 0.9:  # in the open: cuts it off (around walls it follows the path)
		w = lead(to, speed).normalized()
	if ai != "chase" and not in_view(to) and not snipes():  # too far to cast: walks in
		return w
	match ai:
		"still":
			return Vector2.ZERO
		"weave":
			return w.rotated(sin(age * 5.0) * 0.8) if w.dot(to.normalized()) > 0.9 else w  # weaves only in the open
	return w


## From it to where its mage (`to`: from it to the mage) will be when
## something at `v` px/s from it gets there (its mage's velocity kept, at most
## PREDICT_MAX ahead); `to` itself when it does not predict.
func lead(to: Vector2, v: float) -> Vector2:
	if not predicts or not is_instance_valid(target) or v <= 0.0:
		return to
	var at := to
	for i in 3:  # a few fixed-point steps of the interception time
		at = to + target.velocity * minf(at.length() / v, PREDICT_MAX)
	return at


## Where its mage will be in `t` s (its velocity kept) when it predicts,
## where it stands otherwise: the spot its ground attacks fall on.
func ahead(t: float) -> Vector2:
	return target.position + (target.velocity * minf(t, PREDICT_MAX) if predicts else Vector2.ZERO)


## Its walking speed toward its mage (`to`): a boss out of cast range
## (in_view) outruns the mage, so kiting never keeps it from casting.
func walk_speed(to: Vector2) -> float:
	if data.get("boss", false) and not in_view(to):
		return maxf(speed, target.stats.speed * BOSS_CATCH_UP)
	return speed


## Casts spell `sp` at its mage (`to`: from it to the mage). False when it
## does not fit now (out of reach, too many enemies...): tried again next frame.
func cast(sp: Dictionary, to: Vector2) -> bool:
	if not in_view(to) and not snipes():
		return false
	var dmg: float = touch_damage * sp.get("dmg", 0.8)
	var d := to.length()
	match sp.type:
		"bolt":
			var v := 310.0 if data.get("shot", "").ends_with("arrow") else 260.0  # archers' arrows fly faster than orbs
			_shot(lead(to, v).normalized(), v, dmg)
		"ring":  # shots all around
			var a := randf() * TAU
			for i in sp.count:
				_shot(Vector2.from_angle(a + TAU * i / sp.count), 180.0, dmg)
		"puddle":  # a poison pool where the mage stands
			if d > 550.0:
				return false
			var at := ahead(1.0)
			_zone.rpc(at, sp.radius, 1.0, 0.0, dmg, Color(data.color), sp.get("linger", 4.0), sp.get("fx", "poison"))
			if sp.get("imps", 0) > 0:  # hatching from the fire once it lands
				_later.append([1.0, _hatch.bind(at, sp.imps)])
		"burst":  # volleys of missiles at the mage
			for b in sp.bursts:
				_later.append([b * 0.3, _volley.bind(sp.count, dmg)])
		"laser":  # stands still, a line warns, then it burns along it
			windup = LASER_WARN + sp.time
			_beam.rpc(position, to.angle(), sp.length, LASER_WARN, sp.time, dmg)
		"teleport":  # vanishes, then bites where the mage stood (or will be)
			windup = BITE_WARN
			var at := ahead(BITE_WARN)
			_zone.rpc(position, radius, 0.0, 0.0, 0.0, Color(data.color), 0.0, "shadow")
			_zone.rpc(at, radius, BITE_WARN, 0.0, 0.0, Color(data.color), 0.0, "")
			_later.append([BITE_WARN, _bite.bind(at, touch_damage * sp.dmg)])
		"doom":  # unblockable: flies onto its mage, strikes it wherever it went
			windup = DOOM_WARN
			_lunge = DOOM_WARN
			_lunge_dmg = dmg
		"summon":
			if get_tree().get_nodes_in_group("enemies").size() >= CROWD:
				return false
			for i in sp.count:
				var at := position + Vector2.from_angle(randf() * TAU) * (radius + 20.0)
				_zone.rpc(at, 24.0, 0.0, 0.0, 0.0, Color(data.color), 0.0, "summon")
				summoned.emit(sp.kind, at, sp.get("hp", 1.0))
	return true


## A volley of `count` missiles side by side at its mage.
func _volley(count: int, dmg: float) -> void:
	var dir := lead(target.position - position, 300.0).normalized()
	for i in count:
		_shot(dir.rotated((i - (count - 1) / 2.0) * 0.2), 300.0, dmg)


## Appears at `at` and bites the mages there.
func _bite(at: Vector2, dmg: float) -> void:
	position = Arena.slide(at, Vector2.ZERO, radius)
	_zone.rpc(position, radius, 0.0, 0.0, 0.0, Color(data.color), 0.0, "shadow")
	_play.rpc("attack", 0.4)
	for p in get_tree().get_nodes_in_group("players"):
		if p.hp > 0.0 and position.distance_to(p.position) < radius + p.radius + 10.0:
			p.hurt(dmg)
	hit_cooldown = 0.6  # the bite is its touch


## Its doom on mage `p`, wherever it stands: through its shield and armor.
func _doom(p: Node2D, dmg: float) -> void:
	if is_instance_valid(p) and p.hp > 0.0:
		_zone.rpc(p.position, p.radius * 2.5, 0.0, 0.0, 0.0, Color(data.color), 0.0, "shadow")
		p.hurt(dmg, false, false, true)
		hit_cooldown = 0.6  # the strike is its touch


## `n` imps out of a landed fireball at `at`.
func _hatch(at: Vector2, n: int) -> void:
	for i in n:
		if get_tree().get_nodes_in_group("enemies").size() >= CROWD:
			return
		summoned.emit("hell_imp", at + Vector2.from_angle(randf() * TAU) * randf_range(10.0, 40.0), 1.0)


## A shooter (a monster standing still to shoot, with shots, not a boss) shoots from
## anywhere on the map's ground, however far its mage.
func snipes() -> bool:
	return data.get("ai", "chase") == "still" and data.get("spells") and not data.get("boss", false) and Arena.on_ground(position, radius)


## Whether its mage (`to`: from it to the mage) would see all of it on a
## 16:9 screen centred on the mage (VIEW).
func in_view(to: Vector2) -> bool:
	return absf(to.x) <= VIEW.x - radius and absf(to.y) <= VIEW.y - radius


func _shot(dir: Vector2, v: float, dmg: float) -> void:
	_spawn_shot.rpc(position, dir * v, dmg, data.get("shot", "bolt"))


@rpc("authority", "call_local", "unreliable_ordered")
func _spawn_shot(pos: Vector2, velocity: Vector2, dmg: float, fx: String) -> void:
	Sfx.play("shot", pos)
	var s := Shot.new()
	s.from = self
	s.position = pos
	s.velocity = velocity
	s.damage = dmg
	s.fx = fx
	s.fire = data.get("fire", false)
	get_parent().add_child(s)


@rpc("authority", "call_local", "reliable")
func _play(anim: String, duration: float) -> void:
	_act = anim
	_act_time = duration
	_act_len = duration


## A zone: warns for `delay` seconds, then hurts once (`damage`) and/or
## every second for `linger` seconds (`dps`), showing effect `fx`
## (Zone.FX_LEN). Damage 0: a warning (or an effect) only.
@rpc("authority", "call_local", "reliable")
func _zone(pos: Vector2, r: float, delay: float, damage: float, dps: float, color: Color, linger: float, fx: String) -> void:
	var z := Zone.new()
	z.position = pos
	z.radius = r
	z.delay = delay
	z.damage = damage
	z.dps = dps
	z.color = color
	z.linger = linger
	z.fx = fx
	get_parent().add_child(z)


## A fallen enemy (main.gd _killed): its body plays its death where it fell,
## turned as it was, then burns away into wisps. Past CORPSES of them at once
## (a horde dying), only the wisps.
class Corpse extends Node2D:
	const FALL := 0.9  # s of its death move
	const BURN := 0.7  # s burning away after it
	const CORPSES := 40
	const BIG := 18.0  # px of hit radius from which a death stops time a moment
	static var alive := 0
	var look := "skeleton"
	var radius := 12.0
	var angle := PI / 2.0
	var age := 0.0
	var body: Monster3D
	var _throw := Vector3.ZERO  # m it is thrown away from its killer over its fall

	func _ready() -> void:
		alive += 1
		if alive > CORPSES:
			_wisps()
			queue_free()
			return
		_burst()
		body = Monster3D.make(look, radius)
		add_child(body)
		body.age = Monster3D.RISE  # already out of the ground
		body.position = View.at(position, body.spec.get("float", 0.0))
		body.rotation.y = View.yaw(angle) + PI  # as Monster3D.follow turns it
		body.play("death", FALL)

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
		if not body:
			return
		body.advance(delta)
		body.position = View.at(position, body.spec.get("float", 0.0)) + _throw * ease(minf(age / FALL, 1.0), 0.3)
		if was < FALL and age >= FALL:
			_wisps()
		body.set_dissolve(clampf((age - FALL) / BURN, 0.0, 1.0))
		if age > FALL + BURN:
			queue_free()

	## Its soul leaving: wisps of its eyes' color rising.
	func _wisps() -> void:
		var c: Color = Monster3D.LOOKS.get(look, {}).get("eyes", Color(0.35, 0.95, 1.0))
		var r := radius * View.PX
		MonsterFx.burst(get_parent() if get_parent() else self, View.at(position, r), 10, 0.8, r * 0.6, 1.5,
			[Color(c, 0.0), Color(c * 1.5, 0.9), Color(c, 0.0)], r * 0.4, -1.5, 30.0, true)


@rpc("authority", "call_local", "reliable")
func _beam(pos: Vector2, angle: float, length: float, delay: float, time: float, dps: float) -> void:
	var b := Beam.new()
	b.position = pos
	b.rotation = angle
	b.length = length
	b.delay = delay
	b.time = time
	b.dps = dps
	get_parent().add_child(b)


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
	const RADIUS := 5.0
	var velocity := Vector2.ZERO
	var damage := 5.0
	var fx := "bolt"
	var fire := false  # fire damage (Player.hurt)
	var from: Node2D  # its enemy, for its effect (may be dead by the hit)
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
