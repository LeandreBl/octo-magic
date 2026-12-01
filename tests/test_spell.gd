extends SceneTree
## Run: godot --headless --script tests/test_spell.gd  (see tests/run.sh)

const Player := preload("res://game/player.gd")
const RunState := preload("res://game/run.gd")

var failures := 0


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: ", what)


## A skeleton of the horde at `at` (an enemy of the old defaults: 12 px, `hp`), standing still.
func _foe(horde: Horde, at: Vector2, hp := 20.0) -> Horde.Foe:
	return horde.spawn("skeleton", RunState.enemy_stats("skeleton", 1).merged({"hp": hp, "radius": 12.0, "speed": 0.0}, true), at)


func _initialize() -> void:
	# Garbage in -> valid spell out.
	var s := Spell.sanitize({"name": 42, "cooldown": -5, "color": "nope",
		"emit": {"count": 999, "pattern": "laser", "body": {"speed": "fast", "on_hit": [
			{"type": "damage", "amount": 1e9}, {"type": "explode"}, "junk"]}}})
	check(s.cooldown == 0.08, "cooldown clamped")
	check(s.color == "#ffffff", "bad color replaced")
	check(s.emit.count == 16, "count clamped")
	check(s.emit.pattern == "aim", "unknown pattern -> default")
	check(s.emit.body.speed == 400.0, "non-number -> default")
	check(s.emit.body.on_hit.size() == 1 and s.emit.body.on_hit[0].amount == 500.0, "effects filtered and clamped")
	check(Spell.sanitize(null).emit.body.shape == "bolt", "null -> default spell")
	check(Spell.sanitize(s) == s, "sanitize is idempotent")

	# The look's knobs (vfx) are clamped; none: the defaults.
	var look := Spell.sanitize({"vfx": {"color2": "#00ff00", "trail": 9, "particles": -1, "glow": "big"}})
	check(look.vfx == {"color2": "#00ff00", "trail": 2.0, "particles": 0.0, "glow": 1.0}, "vfx knobs clamped")
	check(Spell.sanitize({"vfx": {"color2": "nope"}}).vfx.color2 == "", "bad second color dropped")
	check(not Spell.sanitize({"palette": ["#ff0000"], "icon": ["0"]}).has("palette"), "old pixel art dropped")

	# Bundles: a zip with the manifest; an old one's PNG sheets and icon are ignored (docs/spells.md).
	var zp := ZIPPacker.new()
	zp.open("user://test.spell")
	zp.start_file("manifest.json")
	zp.write_file(JSON.stringify({"format": 1, "name": "B", "icon_file": "icon.png", "emit": {"body": {
		"size": 9, "sheet": {"file": "body0.png", "size": 8, "frames": 2, "fps": 12, "loop": true}}}}).to_utf8_buffer())
	zp.close_file()
	zp.start_file("body0.png")
	zp.write_file(Image.create_empty(16, 8, false, Image.FORMAT_RGBA8).save_png_to_buffer())
	zp.close_file()
	zp.close()
	var b := Spell.load_bundle("user://test.spell")
	check(b.name == "B" and b.emit.body.size == 9.0 and not b.emit.body.has("sheet") and not b.has("icon_file"), "old bundle loaded, its art ignored")
	check(Spell.load_bundle("user://missing.spell").is_empty(), "missing bundle -> {}")

	# Recursion is depth-limited.
	var nested := {"type": "cast", "emit": {"body": {"on_expire": []}}}
	for i in 10:
		nested = {"type": "cast", "emit": {"body": {"on_expire": [nested]}}}
	var deep := Spell.sanitize({"emit": {"body": {"on_expire": [nested]}}})
	var depth := 0
	var body: Dictionary = deep.emit.body
	while not body.on_expire.is_empty():
		depth += 1
		body = body.on_expire[0].emit.body
	check(depth == Spell.MAX_DEPTH, "cast depth limited to MAX_DEPTH (got %d)" % depth)

	# Stronger spells cost more mana.
	var base := Spell.base()
	var big := base.duplicate(true)
	big.emit.count = 5
	check(Spell.mana_cost(big) > Spell.mana_cost(base), "more projectiles cost more mana")
	var boom := base.duplicate(true)
	boom.emit.body.on_expire = [{"type": "cast", "emit": base.emit}]
	check(Spell.power(Spell.sanitize(boom)) > Spell.power(base), "sub-casts add power")

	# Sounds: synthesized from the data, a loop for continuous bodies.
	for el in Spell.ELEMENTS:
		var w := SpellSound.cast_stream(el, base.emit.body, 0)
		check(w.data.count(0) < w.data.size() / 2 and w.loop_mode == AudioStreamWAV.LOOP_DISABLED, "%s cast sound" % el)
		var l := SpellSound.loop_stream(el, base.emit.body, 1)
		check(l.data.count(0) < l.data.size() / 2 and l.loop_mode == AudioStreamWAV.LOOP_FORWARD, "%s loop sound" % el)
	check(SpellSound.is_continuous(Spell.sanitize({"emit": {"body": {"shape": "zone"}}}).emit.body), "zones loop")
	check(not SpellSound.is_continuous(base.emit.body), "bolts play once")
	check(SpellSound.is_continuous(Spell.sanitize({"emit": {"body": {"shape": "cone"}}}).emit.body), "cones breathe, not one chime per tick")
	check(SpellSound.is_continuous(Spell.sanitize({"emit": {"body": {"shape": "beam"}}}).emit.body), "beams buzz, not one zap per tick")
	for d in JSON.parse_string(FileAccess.get_file_as_string("res://game/spells.json")):
		if d.id in ["lightning", "frost_jet"]:  # recorded loops (assets/spells/SOUNDS.md)
			var sp := Spell.sanitize(d)
			var rec := SpellSound._recorded(sp, sp.emit.body)
			check(rec is AudioStreamOggVorbis and rec.loop, "%s plays its recorded loop" % d.id)
			var forged := sp.duplicate(true)  # a forge bundle: in user://, no `sound`
			forged.bundle = "user://spells/forged_1"
			forged.emit.body.erase("sound")
			check(SpellSound._recorded(forged, forged.emit.body) == rec, "a forged %s keeps its base recording" % d.id)
	check(SpellSound.cast_stream("fire", base.emit.body, 0) !=SpellSound.cast_stream("fire", base.emit.body, 1), "sub-casts sound different")

	await _check_homing_lifetime()
	await _check_pressed_hit()
	await _check_channel()
	await _check_loop_once()
	await _check_repel_shots()

	# Every example spell in the docs is valid and runs without crashing.
	var examples: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://spell/examples.json"))
	check(examples is Array and examples.size() > 0, "example spells load")
	_run_examples(examples if examples is Array else [])


## A repelling zone turns incoming enemy shots away, same speed.
func _check_repel_shots() -> void:
	var world := Node2D.new()
	root.add_child(world)
	var spell := Spell.sanitize({"emit": {"body": {"shape": "zone", "size": 60,
		"on_tick": [{"type": "knockback", "force": 200}]}}})
	SpellBody.cast(spell.emit, Vector2(100, 100), Vector2.RIGHT, null, spell, world)
	var zone: SpellBody = world.get_child(0)
	var shot := Horde.Shot.new()
	shot.position = Vector2(140, 100)
	shot.velocity = Vector2(-300, 0)  # flying into the zone
	world.add_child(shot)
	var far := Horde.Shot.new()
	far.position = Vector2(400, 100)
	far.velocity = Vector2(-300, 0)
	world.add_child(far)
	zone.apply_effects(zone.body.on_tick, zone.global_position, null)
	check(shot.velocity.x > 0.0 and is_equal_approx(shot.velocity.length(), 300.0), "repel turns a shot away")
	check(far.velocity == Vector2(-300, 0), "shots out of reach untouched")
	world.free()


## Overlapping zones of one spell play their loop once; a survivor takes it over.
func _check_loop_once() -> void:
	await process_frame  # the root in the tree: bodies leaving it hand the loop over
	var zone := Spell.sanitize({"emit": {"body": {"shape": "zone"}}})
	var sw := Node2D.new()
	root.add_child(sw)
	var za := Node2D.new()
	var zb := Node2D.new()
	sw.add_child(za)
	sw.add_child(zb)
	SpellSound.play(zone, zone.emit.body, 0, za, sw)
	SpellSound.play(zone, zone.emit.body, 0, zb, sw)
	SpellSound.play(zone, zone.emit.body, 0, za, sw)  # a channel tick on the same body
	check(za.get_child_count() == 1 and zb.get_child_count() == 0, "one loop for overlapping zones")
	za.free()
	check(zb.get_child_count() == 1, "the surviving zone takes the loop over")
	var bolt := Spell.sanitize({"emit": {"body": {}}})
	SpellSound.play(Spell.weakened(bolt, 0.5), bolt.emit.body, 0, zb, sw)
	var shot: AudioStreamPlayer3D = sw.get_child(sw.get_child_count() - 1)
	check(is_equal_approx(shot.volume_db, SpellSound.CAST_DB + linear_to_db(0.5)), "half the damage, half the sound")
	sw.free()


## Auto-aim bolts outlive their lifetime; out of the map they die only once
## no enemy is left.
func _check_homing_lifetime() -> void:
	var world := Node2D.new()
	root.add_child(world)
	var spell := Spell.sanitize({"emit": {"body": {"speed": 0, "lifetime": 0.05,
		"motion": [{"type": "homing", "strength": 1}]}}})
	SpellBody.cast(spell.emit, Vector2(100, 100), Vector2.RIGHT, null, spell, world)
	for i in 10:
		await physics_frame
	var bolt: SpellBody = world.get_child(0)
	check(is_instance_valid(bolt), "homing bolt outlives its lifetime")
	var horde := Horde.new()
	world.add_child(horde)
	var e := _foe(horde, Vector2(-500, -500))
	bolt.position = Vector2(-3000, 100)  # far off-screen, an enemy still there
	await physics_frame
	await physics_frame
	check(is_instance_valid(bolt), "far homing bolt kept while enemies remain")
	horde.remove(e)
	await physics_frame
	await physics_frame
	check(not is_instance_valid(bolt), "far homing bolt freed once no enemy is left")

	# A fast bolt passing beside its target turns tight enough to reach it.
	var fast := Spell.sanitize({"emit": {"body": {"speed": 900,
		"motion": [{"type": "homing", "strength": 1}]}}})
	SpellBody.cast(fast.emit, Vector2(0, 0), Vector2.RIGHT, null, fast, world)
	var fb: SpellBody = world.get_children().filter(func(c): return c is SpellBody)[-1]
	fb.set_physics_process(false)
	var target := _foe(horde, Vector2(0, 120))
	horde.set_physics_process(false)
	var closest := INF
	for i in 120:
		fb._move(1.0 / 60.0)
		closest = minf(closest, fb.global_position.distance_to(target.position))
	check(closest < 20.0, "fast homing bolt reaches a target beside it (closest %.0f)" % closest)
	world.free()


## A bolt cast from the staff's crystal, off to the mage's side, still hits a
## monster pressed against the mage in front of it (it used to fly past).
func _check_pressed_hit() -> void:
	var world := Node2D.new()
	root.add_child(world)
	var mage := Node2D.new()
	mage.position = Vector2(100, 100)
	world.add_child(mage)
	var horde := Horde.new()
	world.add_child(horde)
	horde.set_physics_process(false)  # held there
	var e := _foe(horde, Vector2(128, 100), 1000.0)  # touching the mage, ahead
	var spell := Spell.sanitize({"emit": {"body": {"speed": 300, "on_hit": [{"type": "damage", "amount": 10}]}}})
	SpellBody.cast(spell.emit, Vector2(100, 73), Vector2.RIGHT, mage, spell, world)  # the crystal, 27 px aside
	for i in 3:
		await physics_frame
	check(e.hp < 1000.0, "a bolt from the staff hits a monster pressed against the mage")
	world.free()


## Beam: grips the nearest, most centered enemy within its wide angle, once
## per cast, picked again each cast. Cone: hits every enemy within its short reach and angle.
func _check_channel() -> void:
	var world := Node2D.new()
	root.add_child(world)
	var spells := {}
	for d in JSON.parse_string(FileAccess.get_file_as_string("res://game/spells.json")):
		spells[d.id] = Spell.sanitize(d)
	var horde := Horde.new()
	world.add_child(horde)
	horde.set_physics_process(false)  # held there, not slid off the map's obstacles; statuses not ticking down
	var at := func(pos: Vector2) -> Horde.Foe:
		return _foe(horde, pos, 1000.0)
	var near_behind: Horde.Foe = at.call(Vector2(60, 100))  # nearest, but behind the aim
	var wide: Horde.Foe = at.call(Vector2(150, 120))  # 22 degrees off the aim (within its 30), nearest ahead
	var aimed: Horde.Foe = at.call(Vector2(300, 100))
	var far: Horde.Foe = at.call(Vector2(380, 110))
	SpellBody.cast(spells.lightning.emit, Vector2(100, 100), Vector2.RIGHT, null, spells.lightning, world)
	for i in 3:
		await physics_frame
	check(wide.hp < 1000.0 and near_behind.hp == 1000.0 and aimed.hp == 1000.0 and far.hp == 1000.0,
		"beam grips the nearest enemy within its wide angle")
	var wide_hp: float = wide.hp
	for i in 3:
		await physics_frame
	check(wide.hp == wide_hp, "beam strikes once per cast")
	SpellBody.cast(spells.frost_jet.emit, Vector2(210, 100), Vector2.RIGHT, null, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	check(aimed.hp < 1000.0 and near_behind.hp == 1000.0 and wide.hp == wide_hp and far.hp == 1000.0, "cone hits in reach and angle only")
	far.position = Vector2(190, 100)  # centered, a bit farther than the off-center one
	SpellBody.cast(spells.lightning.emit, Vector2(100, 100), Vector2.RIGHT, null, spells.lightning, world)
	for i in 3:
		await physics_frame
	check(far.hp < 1000.0 and wide.hp == wide_hp, "beam prefers a centered enemy to a slightly nearer off-center one")
	var far_hp: float = far.hp
	var hp: float = aimed.hp
	aimed.position = Vector2(140, 100)  # now nearer than the last target
	SpellBody.cast(spells.lightning.emit, Vector2(100, 100), Vector2.RIGHT, null, spells.lightning, world)
	for i in 3:
		await physics_frame
	check(aimed.hp < hp and wide.hp == wide_hp, "beam retargets the nearest enemy each cast")
	check(far.hp == far_hp, "beam drops its last target for a better one")
	var mage := Player.new()
	mage.position = Vector2(100, 100)
	world.add_child(mage)
	mage.set_physics_process(false)  # aim set by hand, not by the mouse
	# Catena II: the arc jumps from its target to the 2 next ones within reach, never back.
	for e in [near_behind, wide, far]:
		e.position = Vector2(-900, -900)
	aimed.position = Vector2(200, 100)
	var hops: Array = [at.call(Vector2(300, 100)), at.call(Vector2(400, 100)), at.call(Vector2(500, 100))]
	var hops_hp: Array = hops.map(func(e): return e.hp)
	hp = aimed.hp
	SpellBody.cast(spells.lightning.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.lightning, world)
	for i in 3:
		await physics_frame
	check(aimed.hp < hp and hops[0].hp == hops_hp[0] and hops[1].hp == hops_hp[1], "no Catena: the arc strikes its target only")
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.chaining, 2)])
	hp = aimed.hp
	SpellBody.cast(spells.lightning.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.lightning, world)
	for i in 3:
		await physics_frame
	check(aimed.hp < hp and hops[0].hp < hops_hp[0] and hops[1].hp < hops_hp[1] and hops[2].hp == hops_hp[2],
		"Catena II: the arc chains on to 2 more enemies")
	check(is_equal_approx(hops_hp[0] - hops[0].hp, (hp - aimed.hp) * 0.9) and is_equal_approx(hops_hp[1] - hops[1].hp, (hp - aimed.hp) * 0.81),
		"Catena: each jump deals 90 % of the strike before")
	hops[1].position = Vector2(300 + SpellBody.CHAIN_REACH + 40, 300)
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	hops_hp = hops.map(func(e): return e.hp)
	SpellBody.cast(spells.lightning.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.lightning, world)
	for i in 3:
		await physics_frame
	check(hops[0].hp < hops_hp[0] and hops[1].hp == hops_hp[1], "a chained arc only jumps within reach")
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	hp = aimed.hp
	hops_hp = hops.map(func(e): return e.hp)
	var weak := Spell.weakened(spells.lightning, 0.5)
	SpellBody.cast(weak.emit, Vector2(100, 100), Vector2.RIGHT, mage, weak, world)
	for i in 3:
		await physics_frame
	check(aimed.hp < hp and hops[0].hp == hops_hp[0], "short of mana: no Catena, the arc strikes its target only")
	# Stupor: an arc strike stuns its target with the caster's "stun" chance.
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	aimed.clear_status("stun")
	mage.stats = Stats.total([])
	SpellBody.cast(spells.lightning.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.lightning, world)
	for i in 3:
		await physics_frame
	check(not aimed.statuses.has("stun"), "no Stupor: the arc never stuns")
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.stun, 5)])
	mage.stats.stun = 1.0  # a sure stun, for the test
	SpellBody.cast(spells.lightning.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.lightning, world)
	for i in 3:
		await physics_frame
	check(aimed.statuses.has("stun") and aimed.statuses.stun[1] > 0.0, "Stupor: the arc stuns its target")
	aimed.clear_status("stun")
	mage.stats = Stats.total([])
	for e in hops:
		horde.remove(e)
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	# Procella: the cone pushes the enemies it strikes away from the caster.
	aimed.position = mage.gem() + Vector2(80, 0)
	SpellBody.cast(spells.frost_jet.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	check(aimed.knock == Vector2.ZERO, "no Procella: the cone does not push")
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.hurricane, 5)])
	var arrow := Horde.Shot.new()
	arrow.position = mage.gem() + Vector2(60, 0)
	arrow.velocity = Vector2(-300, 0)  # flying at the mage
	world.add_child(arrow)
	SpellBody.cast(spells.frost_jet.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	check(aimed.knock.x > 0.0 and is_zero_approx(aimed.knock.y), "Procella V: the cone pushes the enemy back")
	check(not is_instance_valid(arrow) or arrow.velocity.x > 0.0, "Procella V: the cone turns an arrow back")
	if is_instance_valid(arrow):
		arrow.free()
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	aimed.knock = Vector2.ZERO
	# Ventus Algidus III: the cone slows what it strikes by 30 %, none without it.
	aimed.position = Vector2(-900, -900)
	var chilled: Horde.Foe = at.call(Vector2(220, 110))
	SpellBody.cast(spells.frost_jet.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	check(chilled.hp < 1000.0 and not chilled.statuses.has("slow"), "no Ventus Algidus: the cone does not slow")
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.chill_wind, 3)])
	SpellBody.cast(spells.frost_jet.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	var slow: Array = chilled.statuses.get("slow", [0.0, 0.0])
	check(is_equal_approx(1.0 / (1.0 + slow[0] * 0.5), 0.7) and slow[1] > 0.0, "Ventus Algidus III: the cone slows its targets by 30 %")
	horde.remove(chilled)
	# Rigor: a cone strike freezes its target with the caster's "harden" chance.
	var cold: Horde.Foe = at.call(Vector2(200, 100))
	mage.aim = Vector2.RIGHT
	mage.stats = Stats.total([])
	SpellBody.cast(spells.frost_jet.emit, Vector2(110, 100), Vector2.RIGHT, mage, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	check(not cold.statuses.has("freeze"), "no Rigor: the cone never freezes")
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.harden, 5)])
	mage.stats.harden = 1.0  # a sure freeze, for the test
	SpellBody.cast(spells.frost_jet.emit, Vector2(110, 100), Vector2.RIGHT, mage, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	check(cold.statuses.has("freeze") and is_equal_approx(cold.statuses.freeze[1], SpellBody.FREEZE_TIME), "Rigor: the cone freezes its target")
	horde.remove(cold)
	# Favillae: a cast fireball leaves burning embers (fire zones) on its path; none without the skill.
	var embers := func() -> Array:
		return world.get_children().filter(func(n): return n is SpellBody and n.body.shape == "zone")
	SpellBody.cast(spells.fireball.emit, Vector2(100, 600), Vector2.RIGHT, mage, spells.fireball, world)
	for i in 20:
		await physics_frame
	check(embers.call().is_empty(), "no Favillae: a fireball leaves no embers")
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.embers, 3)])
	SpellBody.cast(spells.fireball.emit, Vector2(100, 600), Vector2.RIGHT, mage, spells.fireball, world)
	for i in 20:
		await physics_frame
	var trail: Array = embers.call()
	check(trail.size() >= 2 and trail.all(func(z): return is_equal_approx(z.body.on_tick[0].amount, 40.0 * 0.3 * 0.5) and z.spell.element == "fire" and z.position.y == 600.0),
		"Favillae III: the fireball leaves a trail of embers, 30 % of its damage a second, drawn as fire")
	var ember_at: Vector2 = trail[0].position
	var burnt: Horde.Foe = at.call(ember_at)
	for i in 40:
		await physics_frame
	check(burnt.hp < 1000.0, "an ember burns the enemy standing on it")
	check(not is_instance_valid(trail[0]) or trail[0].position == ember_at, "an ember stays where it fell")
	horde.remove(burnt)
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	# Conus Glaciei V: the frost cone reaches an enemy out of its base reach.
	mage.stats = Stats.total([])
	mage.aim = Vector2.RIGHT
	aimed.position = Vector2(300, 100)
	hp = aimed.hp
	SpellBody.cast(spells.frost_jet.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	check(aimed.hp == hp, "no Conus Glaciei: the cone stops at its reach")
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	var conus: Dictionary = Upgrades.LIST.cone_of_ice
	mage.stats = Stats.total([Upgrades.bonus(conus, 5)])
	SpellBody.cast(spells.frost_jet.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.frost_jet, world)
	for i in 3:
		await physics_frame
	check(conus.max == 5 and is_equal_approx(mage.stats.cone, 1.75) and aimed.hp < hp, "Conus Glaciei V: the cone 75 % longer reaches it")
	# Immolatio II: the fireball sets what it strikes on fire, 40 % of its damage a second; none without it.
	var aflame: Horde.Foe = at.call(Vector2(130, 100))
	mage.stats = Stats.total([])
	SpellBody.cast(spells.fireball.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.fireball, world)
	for i in 6:
		await physics_frame
	check(aflame.hp < 1000.0 and not aflame.statuses.has("burn"), "no Immolatio: the fireball does not burn")
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.immolation, 2)])
	SpellBody.cast(spells.fireball.emit, Vector2(100, 100), Vector2.RIGHT, mage, spells.fireball, world)
	for i in 6:
		await physics_frame
	var burn: Array = aflame.statuses.get("burn", [0.0, 0.0])
	check(is_equal_approx(burn[0], 40.0 * 0.4) and burn[1] > 0.0, "Immolatio II: the fireball burns its targets 40 % of its damage a second")
	horde.remove(aflame)
	for n in world.get_children():
		if n is SpellBody:
			n.free()
	# Displosio II: a fireball hit also burns the enemies 100 px around, not farther.
	aimed.position = Vector2(-900, -900)  # off the cast's first sweep, from the mage along the aim
	var blast: Array = [at.call(Vector2(600, 600)), at.call(Vector2(640, 600)), at.call(Vector2(800, 600))]
	var blast_hp: Array = blast.map(func(e): return e.hp)
	SpellBody.cast(spells.fireball.emit, Vector2(560, 600), Vector2.RIGHT, mage, spells.fireball, world)
	for i in 30:
		await physics_frame
	check(blast[0].hp < blast_hp[0] and blast[1].hp == blast_hp[1], "no Displosio: the fireball hits one enemy")
	blast_hp = blast.map(func(e): return e.hp)
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.explode, 2)])
	SpellBody.cast(spells.fireball.emit, Vector2(560, 600), Vector2.RIGHT, mage, spells.fireball, world)
	for i in 30:
		await physics_frame
	check(blast[0].hp < blast_hp[0] and is_equal_approx(blast[1].hp, blast_hp[1] - 40.0 * SpellBody.BLAST_SHARE) and blast[2].hp == blast_hp[2],
		"Displosio II: the fireball's hit blasts the enemies around, within reach, 30 % of its damage")
	for e in blast:
		horde.remove(e)
	mage.stats = Stats.total([])
	mage.aim = Vector2.RIGHT
	mage.firing = {"primary": true}
	SpellBody.cast(spells.lightning.emit, Vector2(110, 100), Vector2.RIGHT, mage, spells.lightning, world)
	await physics_frame
	mage.aim = Vector2.DOWN
	await physics_frame
	SpellBody.cast(spells.lightning.emit, Vector2(110, 100), Vector2.RIGHT, mage, spells.lightning, world)
	var arcs := world.get_children().filter(func(n): return n is SpellBody and n.caster == mage)
	check(arcs.size() == 1, "held beam renews its arc instead of stacking a new one each tick")
	var arc: SpellBody = arcs[0]
	await physics_frame
	check(arc.dir == Vector2.DOWN and arc.position.is_equal_approx(mage.gem()) and mage.gem() != mage.position,
		"beam follows the caster's aim and gem every frame")
	mage.firing = {"primary": false}
	await physics_frame
	check(not is_instance_valid(arc) or arc.is_queued_for_deletion(),"released beam stops at once")
	mage.firing = {"primary": true}
	SpellBody.cast(spells.lightning.emit, Vector2(110, 100), Vector2.RIGHT, mage, spells.lightning, world)
	await physics_frame
	var crit := Spell.scale_damage(spells.lightning, Stats.CRIT_MULT)
	SpellBody.cast(crit.emit, Vector2(110, 100), Vector2.RIGHT, mage, crit, world)
	arcs = world.get_children().filter(func(n): return n is SpellBody and n.caster == mage and not n.is_queued_for_deletion())
	check(arcs.size() == 1 and is_same(arcs[0].body, crit.emit.body), "a crit tick (a scaled copy) renews the arc, no second one")
	mage.firing = {"primary": false}
	await physics_frame
	var twin: Dictionary = spells.lightning.duplicate(true)
	twin.emit.merge({"count": 2, "pattern": "spread", "spread": 40.0}, true)
	mage.firing = {"primary": true}
	mage.aim = Vector2.RIGHT
	for i in 2:
		SpellBody.cast(twin.emit, Vector2(110, 100), Vector2.RIGHT, mage, twin, world)
		await physics_frame
	arcs = world.get_children().filter(func(n): return n is SpellBody and n.caster == mage and not n.is_queued_for_deletion())
	check(arcs.size() == 2 and arcs[0].dir.is_equal_approx(Vector2.RIGHT.rotated(deg_to_rad(-20)))
		and arcs[1].dir.is_equal_approx(Vector2.RIGHT.rotated(deg_to_rad(20))),
		"a count 2 beam keeps two arcs, each at its own spread angle")
	mage.free()
	check(Spell.mana_cost(spells.fireball) == 26 and Spell.mana_cost(spells.magic_missile) == 12, "a fireball costs 26 mana (mana_mult), a missile 12")
	check(Spell.cost_text(spells.frost_jet, Spell.mana_cost(spells.frost_jet)) == "10/s", "frost jet drains 10 mana a second")
	check(Spell.cost_text(spells.lightning, Spell.mana_cost(spells.lightning)) == "13/s", "Fulmen drains 13 mana a second (mana_mult)")
	check(Spell.cost_text(spells.lightning, 2) == "%d/s" % roundi(2 / spells.lightning.cooldown), "a channeled cost is shown per second")
	check(Spell.cost_text(spells.fireball, 7) == "7", "a cast cost is shown per cast")
	world.free()


func _run_examples(examples: Array) -> void:
	var world := Node2D.new()
	root.add_child(world)
	var p := Player.new()
	p.position = Vector2(640, 360)
	world.add_child(p)
	p.set_process(false)
	p.set_physics_process(false)
	var horde := Horde.new()
	world.add_child(horde)
	for ex in examples:
		var spell := Spell.sanitize(ex)
		check(Spell.sanitize(ex).hash() == Spell.sanitize(spell).hash(), "%s stable" % spell.name)
		var hp_before := 0.0
		for i in 8:
			var e := _foe(horde, p.position + Vector2.from_angle(TAU * i / 8) * 120.0, 1e6)
			e.target = p
			hp_before += e.hp
		for frame in 180:
			if frame % 20 == 0:
				SpellBody.cast(spell.emit, p.position, Vector2.RIGHT, p, spell, world)
			await physics_frame
		var hp_after := 0.0
		for e in horde.foes:
			hp_after += e.hp
		horde.clear()
		check(hp_after < hp_before, "%s damages enemies" % spell.name)
		for c in world.get_children():
			if c is SpellBody:
				c.free()
	print("tests: %s" % ("OK" if failures == 0 else "%d failure(s)" % failures))
	quit(1 if failures else 0)
