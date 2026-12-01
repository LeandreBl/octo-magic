class_name SpellBody
extends Node2D
## Runtime of one emitted body (bolt or zone). Reads a sanitized body dict.
## Targets are the Horde's enemies (Horde.Foe: position, radius,
## take_damage(amount), add_status(name, power, duration), push(velocity)).
## The caster exposes heal(amount).
## It plays on the 2D plane; its look is a SpellVfx (3D), built from its data.

var body: Dictionary
var caster: Node2D
var spell: Dictionary  # the whole spell: color and palette for the art
var color: Color
var dir := Vector2.RIGHT
var speed := 0.0
var age := 0.0
var pierce_left := 0
var bounce_left := 0
var tick_timer := 0.0
var hit_ids := {}
var origin := Vector2.ZERO
var wave_phase := 0.0
var homing := false  # auto-aim: no lifetime, see _physics_process
var depth := 0  # 0 = cast by the player, n = sub-cast n levels deep
var anchor := Vector2.ZERO  # beam / cone: offset from the caster, kept while it moves
var struck := false  # beam / cone: strike once, when cast
var target: Horde.Foe  # beam: the enemy the arc grips
var links: Array = []  # beam: the enemies the arc jumps on to from its target (the caster's "chain" stat)
var paths: Array = []  # beam: its arcs as world polylines (PackedVector2Array), the gripped one first, then each Catena link
var lit: PackedVector2Array = []  # beam: world points along its arcs lighting the ground (Arena)
var index := 0  # beam / cone: which body of its emit (count > 1: one arc / cone each)
var turn := 0.0  # beam / cone: its angle off the caster's aim (spread, radial...)
var ember_timer := 0.0  # bolt: time since its last ember (the caster's "embers" stat)
var swept_from := Vector2.ZERO  # bolt: where its last hit check ended (see _check_hits)
var from_caster := false  # bolt: cast by a mage, its first hit check starts at the mage's center

const BURN_TIME := 3.0  # s: how long an immolated enemy burns after the bolt
const CHILL_TIME := 1.0  # s: how long a chilled enemy stays slowed after the cone
const FREEZE_TIME := 0.6  # s: how long a Rigor freeze holds an enemy
const STUN_TIME := 0.6  # s: how long a Stupor stun holds an enemy
const BLAST_SHARE := 0.3  # Displosio: the blast deals this share of the hit's damage
const CHAIN_REACH := 140.0  # px: how far a chained arc jumps from one enemy to the next
const CHAIN_SHARE := 0.9  # Catena: each jump deals this share of the previous strike's damage
const EMBER_EVERY := 0.12  # s: a cast bolt drops one ember this often (Embers)
const ABOVE_DECOR := 11  # 2D z over the map's trees, roofs and statues (Arena.above, z 10)
const HIT_MARGIN := 10.0  # px: a bolt hits an enemy this much beyond their touching


## Emit an "emit" dict from pos toward dir. Bursts are spread over time.
static func cast(emit: Dictionary, pos: Vector2, aim: Vector2, owner_node: Node2D, spell: Dictionary, world: Node, depth := 0) -> void:
	var dirs := _directions(emit, pos, aim, world)
	var base := aim.normalized() if aim != Vector2.ZERO else Vector2.RIGHT
	for i in dirs.size():
		if i > 0 and emit.burst_delay > 0.0:
			await world.get_tree().create_timer(emit.burst_delay).timeout
			if not is_instance_valid(world):
				return
		var b := _channeled(emit.body, owner_node, depth, i, spell, world)
		if b:  # a channel tick renews the live arc / cone: one on screen, not a stack
			b.body = emit.body  # this tick's damage (a crit, Vis Teli, short of mana)
			b.spell = spell
			b.modulate.a = spell.get("weak", 1.0)
			b.age = 0.0
			b.struck = false
			b.dir = dirs[i]
			b.turn = base.angle_to(dirs[i])
			b.position = pos
			SpellSound.play(spell, emit.body, depth, b, world)
			continue
		b = SpellBody.new()
		b.body = emit.body
		b.caster = owner_node
		b.spell = spell
		b.dir = dirs[i]
		b.turn = base.angle_to(dirs[i])
		b.index = i
		b.position = pos
		b.depth = depth
		world.add_child(b)
		# One sound per emit; each body of a timed burst gets its own one-shot.
		if i == 0 or (emit.burst_delay > 0.0 and not SpellSound.is_continuous(emit.body)):
			SpellSound.play(spell, emit.body, depth, b, world)


## The live arc / cone of this spell's body: matched by spell id, not by dict,
## as a crit or Vis Teli tick casts a scaled copy (Spell.scale_damage).
static func _channeled(body: Dictionary, owner_node: Node2D, depth: int, index: int, spell: Dictionary, world: Node) -> SpellBody:
	if body.shape not in ["beam", "cone"]:
		return null
	for n in world.get_children():
		if n is SpellBody and n.body.shape == body.shape and n.spell.get("id") == spell.get("id") and n.caster == owner_node \
				and n.depth == depth and n.index == index and not n.is_queued_for_deletion():
			return n
	return null


static func _directions(emit: Dictionary, pos: Vector2, aim: Vector2, world: Node) -> Array:
	var n: int = emit.count
	var base := aim.normalized() if aim != Vector2.ZERO else Vector2.RIGHT
	if emit.pattern == "nearest":
		var e := nearest_enemy(world, pos, {})
		if e:
			base = (e.position - pos).normalized()
	var out := []
	for i in n:
		var a := 0.0
		match emit.pattern:
			"radial":
				a = TAU * i / n
			"random":
				a = deg_to_rad(randf_range(-emit.spread, emit.spread) / 2.0)
			_:
				a = 0.0 if n == 1 else deg_to_rad(emit.spread) * (float(i) / (n - 1) - 0.5)
		out.append(base.rotated(a))
	return out


static func nearest_enemy(_world: Node, pos: Vector2, exclude: Dictionary) -> Horde.Foe:
	for reach in [160.0, 640.0, INF]:  # the grid around first (homing asks every tick), the whole crowd last
		var best: Horde.Foe = null
		var best_d := INF
		for e in Horde.all() if reach == INF else Horde.near(pos, reach):
			if exclude.has(e.get_instance_id()):
				continue
			var d := pos.distance_squared_to(e.position)
			if d < best_d:
				best_d = d
				best = e
		if best and best_d <= reach * reach:  # one beyond reach may lose to one just outside the search
			return best
	return null


func _ready() -> void:
	speed = body.speed
	pierce_left = body.pierce
	bounce_left = body.bounce
	origin = position
	from_caster = depth == 0 and is_instance_valid(caster)
	swept_from = caster.global_position if from_caster else position
	add_to_group("spells")  # lit in the night (Arena)
	if is_instance_valid(caster):
		anchor = position - caster.global_position
	homing = body.motion.any(func(m): return m.type == "homing" and m.strength > 0.0)
	color = Color.html(spell.color)
	if spell.has("weak"):  # cast short of mana (Spell.weakened): 1 % of damage, 1 % visible
		modulate.a = spell.weak
	if body.shape == "beam":  # gripped before its first frame: no straight arc for a frame
		target = _beam_target()
		_arc()
	SpellVfx.of(self)


func _physics_process(delta: float) -> void:
	age += delta
	# Auto-aim bolts never time out: they fly until they hit, or leave the
	# map while no enemy is left on it.
	if age >= body.lifetime and not homing:
		_expire()
		return
	if body.shape in ["beam", "cone"]:
		_channel()
	else:
		_move(delta)
	if body.shape == "bolt":
		_check_hits()
		if depth == 0:
			_drop_embers(delta)
	if not body.on_tick.is_empty():
		tick_timer += delta
		if tick_timer >= body.tick_interval:
			tick_timer -= body.tick_interval
			apply_effects(body.on_tick, global_position, null)
	if body.shape == "beam":
		_arc()


func _move(delta: float) -> void:
	var offset := Vector2.ZERO
	for m in body.motion:
		match m.type:
			"homing":
				var e := nearest_enemy(get_parent(), global_position, hit_ids)
				if e:
					var diff := angle_difference(dir.angle(), (e.position - global_position).angle())
					# Turn rate grows with speed (turning radius about 50 px /
					# strength), so fast bolts don't circle a target inside it.
					var rate: float = m.strength * maxf(3.0, speed / 50.0)
					dir = dir.rotated(clampf(clampf(diff, -1, 1) * rate * delta, -absf(diff), absf(diff)))
			"accelerate":
				speed = maxf(0.0, speed + m.strength * 300.0 * delta)
			"boomerang":
				if age > body.lifetime / 2.0 and is_instance_valid(caster):
					dir = (caster.global_position - global_position).normalized()
			"wave":
				wave_phase += delta * 10.0
				offset += dir.orthogonal() * cos(wave_phase) * m.strength * 4.0
			"orbit":
				if is_instance_valid(caster):
					var r := maxf(30.0, speed)  # orbit: speed is the orbit radius
					var a: float = age * m.strength * 3.0 + dir.angle()
					position = caster.global_position + Vector2.from_angle(a) * r
					return
	position += dir * speed * delta + offset
	if homing:
		if global_position.distance_to(origin) > 1500.0 \
				and Horde.all().is_empty():
			queue_free()
	elif global_position.distance_to(origin) > 1500.0:  # about off-screen
		queue_free()


## Beam and cone stay on the caster and strike once, when cast: a channeled
## spell is recast every `cooldown`, so each cast is one tick (and costs mana).
## Cast by the player, they follow its aim and its staff's gem every frame (the
## arc re-grips too).
func _channel() -> void:
	# Released: after its strike, the arc / cone stops at once, not at the end
	# of its lifetime. ponytail: any held slot keeps it, per-slot if a mage gets two channels.
	var firing: Variant = caster.get("firing") if struck and depth == 0 and is_instance_valid(caster) else null
	if firing is Dictionary and not firing.values().has(true):
		queue_free()
		return
	if is_instance_valid(caster):
		var aim: Variant = caster.get("aim")
		if depth == 0 and aim is Vector2 and aim != Vector2.ZERO:
			dir = aim.normalized().rotated(turn)
			anchor = dir * anchor.length()
		global_position = caster.gem() if depth == 0 and caster.has_method("gem") else caster.global_position + anchor
	if struck:
		if body.shape == "beam":
			target = _beam_target()
			links = _chain()
		return
	struck = true
	if body.shape == "beam":
		target = _beam_target()
		links = _chain()
		var from := global_position
		var hits: Array = body.on_hit
		for e in ([target] if target else []) + links:
			if e != target:  # each Catena jump deals CHAIN_SHARE of the one before
				hits = hits.map(func(f): return f.merged({"amount": f.amount * CHAIN_SHARE}, true) if f.type == "damage" else f)
			apply_effects(hits, e.position if e != target else global_position, e)
			_stun(e)
			_bleed(e, from)
			from = e.position
	else:
		var gust := _stat("gust")  # Procella (Upgrades "hurricane"): an engine stat, not spell data
		for e in Horde.near(global_position, body.speed * _cone_scale()):
			if _in_reach(e):
				apply_effects(body.on_hit, global_position, e)
				if gust > 0.0 and multiplayer.is_server():
					e.push((e.position - global_position).normalized() * gust)
				_chill(e)
				_harden(e)
				_bleed(e, global_position)
		if gust > 0.0:  # Procella also turns the shots (archers' arrows...) in the cone away; every peer, as _repel_shots
			var k := _cone_scale()
			for s in get_tree().get_nodes_in_group("shots"):
				var away: Vector2 = s.position - global_position
				if away.length() <= body.speed * k + s.RADIUS and s.velocity.dot(away) < 0.0 \
						and absf(angle_difference(dir.angle(), away.angle())) <= deg_to_rad(body.angle) * k / 2.0:
					s.velocity = away.normalized() * maxf(s.velocity.length(), gust)


## Within `speed` px and `angle` degrees (full width) around the aim; a cone
## scaled by its caster's "cone" stat.
func _in_reach(e: Horde.Foe) -> bool:
	var to := e.position - global_position
	var k := _cone_scale()
	return to.length() <= body.speed * k + e.radius \
		and absf(angle_difference(dir.angle(), to.angle())) <= deg_to_rad(body.angle) * k / 2.0


## The Conus Glaciei skill (Upgrades "cone_of_ice"): a cone's reach and width
## times its caster's "cone" stat. An engine stat, not spell data: no forged spell has it.
func _cone_scale() -> float:
	return maxf(_stat("cone"), 1.0) if body.shape == "cone" else 1.0  # no stats: 0, as 1


## Each cast (tick) the arc grips the enemy in reach that is both nearest and
## closest to the aim: no lock. At the angle's edge an enemy counts as twice as far.
func _beam_target() -> Horde.Foe:
	var best: Horde.Foe = null
	var best_score := INF
	var half := maxf(deg_to_rad(body.angle) / 2.0, 0.001)
	for e in Horde.near(global_position, body.speed * _cone_scale()):
		var to: Vector2 = e.position - global_position
		var score: float = to.length() * (1.0 + absf(angle_difference(dir.angle(), to.angle())) / half)
		if score < best_score and _in_reach(e):
			best_score = score
			best = e
	return best


## The Catena skill (Upgrades "chaining"): from its target the arc jumps on to
## the nearest enemy within CHAIN_REACH not yet struck, once per "chain" of
## its caster's stats. An engine stat, not spell data: no forged spell has it.
func _chain() -> Array:
	var n := int(_stat("chain"))
	var out := []
	var hit := {}
	var from := target
	while from and out.size() < n:
		hit[from.get_instance_id()] = true
		var next := nearest_enemy(get_parent(), from.position, hit)
		if not next or from.position.distance_to(next.position) > CHAIN_REACH + next.radius:
			break
		out.append(next)
		from = next
	return out


## Its caster's `key` stat (game/stats.gd), 0 without one. A sub-skill stat
## (Upgrades "spell"): 0 on a weakened cast (short of mana), no sub-skill applies.
func _stat(key: String) -> float:
	var st: Variant = caster.get("stats") if is_instance_valid(caster) and not spell.has("weak") else null
	return float(st.get(key, 0.0)) if st is Dictionary else 0.0


## The Ventus Algidus skill (Upgrades "chill_wind"): a cone slows what it
## strikes by its caster's "chill" stat (a speed fraction) for CHILL_TIME.
## An engine stat, not spell data: no forged spell has it.
func _chill(e: Horde.Foe) -> void:
	var c := _stat("chill")
	if c > 0.0 and multiplayer.is_server():
		e.add_status("slow", 2.0 * c / (1.0 - c), CHILL_TIME)  # Horde: speed / (1 + power / 2) = speed * (1 - c)


## The Rigor skill (Upgrades "harden"): each cone strike freezes its target
## for FREEZE_TIME with its caster's "harden" stat as chance. An engine stat,
## not spell data: no forged spell has it.
func _harden(e: Horde.Foe) -> void:
	var c := _stat("harden")
	if c > 0.0 and multiplayer.is_server() and randf() < c:
		e.add_status("freeze", 1.0, FREEZE_TIME)


## The bolt's hit damage (its on_hit "damage" amounts): the spell's own, so
## already scaled by the mage's damage, a crit, Vis Teli. The sub-skills' damage
## is a share of it.
func _hit_damage() -> float:
	var d := 0.0
	for f in body.on_hit:
		if f.type == "damage":
			d += f.amount
	return d


## The Embers skill (Upgrades "embers"): a cast bolt leaves a trail of
## burning embers, small fire zones hurting the enemies on them, its caster's
## "embers" stat (a share of the bolt's damage) a second. An engine stat, not
## spell data: no forged spell has it.
func _drop_embers(delta: float) -> void:
	var dmg := _stat("embers") * _hit_damage()
	if dmg <= 0.0:
		return
	ember_timer += delta
	if ember_timer < EMBER_EVERY:
		return
	ember_timer -= EMBER_EVERY
	var e := SpellBody.new()
	e.body = Spell._body({"shape": "zone", "speed": 0, "size": 40, "lifetime": 2.0, "tick_interval": 0.5,
		"on_tick": [{"type": "damage", "amount": dmg * 0.5}]}, 1)  # a tick every 0.5 s
	e.caster = caster
	e.spell = spell.merged({"element": "fire", "color": "#ff6a1f"}, true)  # embers burn, whatever the spell
	e.position = position
	e.depth = 1
	get_parent().add_child(e)


## The Immolatio skill (Upgrades "immolation"): a cast bolt sets what it
## strikes on fire, its caster's "immolate" stat (a share of the bolt's
## damage) a second for BURN_TIME. An engine stat, not spell data: no forged spell has it; none
## from a weakened cast (short of mana).
func _immolate(e: Horde.Foe) -> void:
	var b := _stat("immolate") * _hit_damage()
	if b > 0.0 and depth == 0 and multiplayer.is_server():
		e.add_status("burn", b, BURN_TIME)


## The Stupor skill (Upgrades "stun"): each arc strike (target and chained
## links) stuns its enemy for STUN_TIME with its caster's "stun" stat as
## chance. An engine stat, not spell data: no forged spell has it.
func _stun(e: Horde.Foe) -> void:
	var c := _stat("stun")
	if c > 0.0 and multiplayer.is_server() and randf() < c:
		e.add_status("stun", 1.0, STUN_TIME)


## The Displosio skill (Upgrades "explode"): Pila Ignea's hit also deals
## BLAST_SHARE of its damage to the other enemies within the caster's "explode" px, with a
## fireball blast that wide (SpellVfx.blast). Run on every peer for the
## blast, damage host-side. An engine stat, not spell data: no forged spell has it.
func _explode(hit: Horde.Foe) -> void:
	var r := _stat("explode")
	if r <= 0.0 or depth > 0:  # offered only with Pila Ignea (Run.base): its bolts
		return
	SpellVfx.blast(get_parent(), position, r, color)
	if not multiplayer.is_server():
		return
	for e in _targets(r, global_position, null):
		if e != hit:
			e.take_damage(_hit_damage() * BLAST_SHARE * _quad())


## Hit sparks and bone chips on the enemy's edge facing `from` (where the
## spell came from). Every peer: hits are detected on each, effects host-side.
func _bleed(e: Horde.Foe, from: Vector2) -> void:
	SpellVfx.hit(get_parent(), e.position + (from - e.position).limit_length(e.radius * 0.7), from, color, spell.get("element", ""))


## Hits along its path since the last check (swept_from), not only where it
## stands: a fast bolt does not skip an enemy between two frames. A cast bolt
## leaves the staff's crystal, off to the mage's side: its first check runs
## straight along the aim from the mage's center instead, as far, so a monster
## pressed against the mage in front of it is hit, not flown past.
func _check_hits() -> void:
	var from := swept_from
	var to := global_position
	if from_caster:
		from_caster = false
		to = from + dir * from.distance_to(to)
	swept_from = global_position
	for e in Horde.near((from + to) / 2.0, from.distance_to(to) / 2.0 + body.size + HIT_MARGIN):
		if hit_ids.has(e.get_instance_id()):
			continue
		if Geometry2D.get_closest_point_to_segment(e.position, from, to).distance_to(e.position) > body.size + e.radius + HIT_MARGIN:
			continue
		hit_ids[e.get_instance_id()] = true
		_crit(e)  # every peer: peers see the hit, not its damage
		apply_effects(body.on_hit, global_position, e)
		_bleed(e, global_position - dir * body.size)
		_immolate(e)
		_explode(e)
		if pierce_left > 0:  # on to the next enemy on its path
			pierce_left -= 1
			continue
		if bounce_left > 0:
			bounce_left -= 1
			var next := nearest_enemy(get_parent(), global_position, hit_ids)
			if next:
				dir = (next.position - global_position).normalized()
		else:
			_expire()
		return


func _expire() -> void:
	if is_queued_for_deletion():
		return
	apply_effects(body.on_expire, global_position, null)
	if body.shape == "bolt":  # its impact; a sub-cast's is smaller and unlit
		SpellVfx.burst(get_parent(), View.at(position, SpellVfx.H), color, spell.get("element", ""),
			lerpf(0.4, 1.0, modulate.a) * (1.0 if depth == 0 else 0.6), depth == 0)
	queue_free()


func apply_effects(list: Array, pos: Vector2, target: Horde.Foe) -> void:
	for f in list:
		if f.type == "knockback" and f.force > 0.0:
			_repel_shots(f.get("radius", 0.0), pos, f.force)
		if f.type != "cast" and not multiplayer.is_server():
			continue  # coop: the host applies effects, peers only draw
		match f.type:
			"heal":
				if is_instance_valid(caster):
					caster.heal(f.amount)
			"cast":
				SpellBody.cast(f.emit, pos, dir, caster, spell, get_parent(), depth + 1)
			_:
				for e in _targets(f.get("radius", 0.0), pos, target):
					match f.type:
						"damage":
							_crit(e)
							e.take_damage(f.amount * _quad())
						"status": e.add_status(f.status, f.power, f.duration)
						"knockback": e.push((e.position - pos).normalized() * f.force)


## A repelling knockback also turns enemy shots (Horde.Shot) in reach away from
## `pos`, same speed. Run on every peer: shots are local, their hits host-side.
func _repel_shots(radius: float, pos: Vector2, force: float) -> void:
	if radius <= 0.0:
		if body.shape != "zone":
			return  # a single-target hit
		radius = body.size
	for s in get_tree().get_nodes_in_group("shots"):
		var away: Vector2 = s.position - pos
		if away.length() <= radius + s.RADIUS and s.velocity.dot(away) < 0.0:
			s.velocity = away.normalized() * maxf(s.velocity.length(), force)


## A critical cast marks what it strikes: its number shows it (Foe.crit_at).
func _crit(e: Horde.Foe) -> void:
	if spell.get("crit", false):
		e.crit_at = Arena.clock


## Its caster's Quad Damage (game/pickup.gd), 1 without one.
func _quad() -> float:
	var st: Variant = caster.get("statuses") if is_instance_valid(caster) else null
	return st.quad[0] if st is Dictionary and st.has("quad") else 1.0


func _targets(radius: float, pos: Vector2, target: Horde.Foe) -> Array:
	if radius <= 0.0:
		if body.shape == "zone":
			radius = body.size  # a zone's own area
		else:
			return [target] if is_instance_valid(target) else []
	return Horde.near(pos, radius)


## The beam's arcs (paths) and the ground they light (lit): one leaving
## along the aim and bending in a circle arc onto the gripped enemy, or
## straight into the void at full reach; Catena links straight from enemy to
## enemy. SpellVfx jags them.
func _arc() -> void:
	var end: Vector2 = target.position - global_position if is_instance_valid(target) else dir * body.speed
	# Quadratic Bezier whose control point sits where the aim meets the end
	# tangent of a circle arc: tangent to the aim at the staff.
	var cos_a := maxf(0.3, cos(angle_difference(dir.angle(), end.angle())))
	var ctrl := dir * end.length() / (2.0 * cos_a)
	var n := maxi(8, int(end.length() / 12.0))
	var pts := PackedVector2Array()
	for i in n + 1:
		var u := float(i) / n
		pts.append(global_position + ctrl * 2.0 * u * (1.0 - u) + end * u * u)
	paths = [pts]
	lit.clear()
	for i in range(0, pts.size(), 2):  # every ~24 px: Arena's lights are full only within a third of their radius
		lit.append(pts[i])
	lit.append(pts[-1])
	var from := pts[-1]
	for e in links:  # along each link too, not just at its ends
		if is_instance_valid(e):
			var to: Vector2 = e.position
			paths.append(PackedVector2Array([from, to]))
			var k := maxi(1, int(from.distance_to(to) / 24.0))
			for j in k:
				lit.append(from.lerp(to, float(j + 1) / k))
			from = to

