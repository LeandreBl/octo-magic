extends SceneTree
## Run: godot --headless --script tests/test_game.gd  (see tests/run.sh)
## Game logic: level-ups, upgrades, waves, shop prices, save/load.

const RunState := preload("res://game/run.gd")
const ProfileState := preload("res://game/profile.gd")
const Player := preload("res://game/player.gd")
const Tentacle := preload("res://game/tentacle.gd")
const SPELL_TYPES := ["bolt", "ring", "puddle", "summon", "burst", "laser", "teleport", "doom"]

var failures := 0


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: ", what)


func _initialize() -> void:
	_test_upgrades()
	_test_run()
	_test_waves()
	_test_profile()
	_test_french()
	_test_sfx()
	_test_tentacle()
	var Forge: GDScript = load("res://ui/forge.gd")  # load: it needs the autoloads
	var now := Time.get_ticks_msec()
	check(is_equal_approx(Forge._progress({"started": now - 10000, "lead_in": 2.0, "progress": 0.5}), 0.55)
		and Forge._progress({"started": now, "lead_in": 5.0}) < 0.01
		and is_equal_approx(Forge._progress({"started": now - 10000, "lead_in": 2.0, "progress": 1.0}), 1.0),
		"forge glyphs: a fake 10% lead-in, then the forge's real progress over 90%")
	var Main: GDScript = load("res://game/main.gd")
	for size in [1, 5, 300]:
		for budget in [0, 1, 2]:
			var left: int = budget
			for k in size:
				left -= Main.grimoires_now(left, size - k)
			check(left == 0, "a wave of %d drops its %d grimoires" % [size, budget])
	await _test_play()
	var horde := Horde.new()
	root.add_child(horde)
	var small := RunState.enemy_stats("skeleton", 1).merged({"radius": 12.0}, true)
	var a := horde.spawn("skeleton", small, Vector2(500, 500))
	var b := horde.spawn("skeleton", small, Vector2(510, 500))  # radius 12 each: 14 too close
	horde._bucket()
	check(horde._apart(a.i) == Vector2(-7, 0) and horde._apart(b.i) == Vector2(7, 0), "overlapping enemies push apart")
	b.position = Vector2(530, 500)
	check(Horde.near(Vector2(560, 500), 20.0) == [b] and Horde.near(Vector2(400, 500), 50.0).is_empty()
		and Horde.near(Vector2(515, 500), 5.0).size() == 2, "near: the enemies whose circle comes within reach")
	b.position = Vector2(900, 900)
	check(Horde.near(Vector2(900, 900), 1.0) == [b], "near follows a moved enemy")
	b.position = Vector2(510, 500)
	horde._bucket()
	b.hp = 0.0
	check(horde._apart(a.i) == Vector2.ZERO, "the dead push nothing")
	horde.remove(a)
	check(not is_instance_valid(a) and horde.foes.size() == 1 and horde.foes[0] == b and b.i == 0 and horde.pos[0] == Vector2(510, 500) and horde.hp.size() == 1
		and horde.left.size() == Horde.NS, "a gone enemy's place is taken by the last one, its handle freed")
	var c := horde.spawn("skeleton", small, Vector2(900, 700))
	var peer := Horde.new()
	root.add_child(peer)
	for f in horde.foes:
		peer._add(f.id, f.kind, f.data, f.position, f.hp, false)
	c.position += Vector2(100.03, 0)
	horde.st[c.i] = 1
	for p in horde._pack():
		peer._snap(p)
	var pc: Horde.Foe = peer._by_id[c.id]
	check(peer.hp[peer._by_id[b.id].i] == 0.0 and peer.pos[pc.i].distance_to(c.position) < 0.04 and peer.st[pc.i] == 1,
		"a snapshot brings its hp, position (to 1/16 px; jumped there, far) and statuses to a peer")
	check(horde._pack().is_empty(), "nothing changed, nothing sent")
	c.position += Vector2(10, 0)
	for p in horde._pack():
		peer._snap(p)
	check(peer.goal[pc.i].distance_to(c.position) < 0.04 and peer.pos[pc.i] != peer.goal[pc.i] and peer.glide[pc.i] > 0.0,
		"a short move: the peer glides there")
	peer.free()
	horde.free()
	_test_boss_death()  # in the tree, once it runs
	await _test_intro()
	print("game tests: %s" % ("OK" if failures == 0 else "%d failure(s)" % failures))
	quit(1 if failures else 0)


## Every text of the game has its French translation (locale/fr.po): tr()
## literals in the code, and the names in the game's data.
func _test_french() -> void:
	TranslationServer.set_locale("fr")
	var texts := ["Spell"]
	var literal := RegEx.create_from_string("\\btr\\(\"((?:[^\"\\\\]|\\\\.)+)\"\\)")
	for dir in ["res://game/", "res://ui/"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				for m in literal.search_all(FileAccess.get_file_as_string(dir + f)):
					texts.append(m.get_string(1).c_unescape())
	texts += Run.ENEMIES.values().filter(func(e): return e.has("name")).map(func(e): return e.name)
	for d in [Upgrades.LIST, ProfileState.AUGMENTS, ProfileState.ITEMS, ProfileState.BONUSES, ProfileState.ACHIEVEMENTS]:
		for v in d.values():
			texts.append(v.name)
			if v.has("desc") and not v.desc.begins_with("+3 mana/s"):
				texts.append(v.desc)
	var p := ProfileState.new()
	for e in p.base_spells:
		texts += [e.spell.name, e.spell.description]
	p.free()
	for m in RegEx.create_from_string("\"[A-Z_]+\": \"([^\"]+)\"").search_all(FileAccess.get_file_as_string("res://game/online.gd")):
		texts.append(m.get_string(1))  # Online.ERRORS (the autoload needs Profile)
	texts += Settings.REBINDABLE.values().filter(func(t): return t != "Pause")
	var same := ["Scribe", "Ischys", "Parsimonia", "Epipnoia", "Tachos", "Pyrophylaxis", "Rhoe", "Akribeia", "Angeion", "Meditatio", "Antidoton", "Okytes", "Helxis", "Potentia", "Catena", "Procella", "Aether", "Ventus Algidus", "Rigor", "Stupor", "Plura Tela", "Conus Glaciei", "Displosio", "Favillae", "Immolatio", "Vis Teli", "Aigis", "Ananeosis", "Vis Anuli", "Plures Flammae", "Lekythoi", "Kleos", "Fortune", "Endurance", "Attraction", "Fulmen", "Flatus Gelidus", "Pila Ignea", "Telum Magicum", "Fragmen Glaciei", "Arcus Fulguris", "Spiculum Veneni", "Tela Arcana", "Poison", "Zone", "Projectiles", "Abomination"]
	for t in texts:
		check(t in same or TranslationServer.translate(t) != t, "French for: " + t)
	check(Spell.describe({"description": "x", "description_fr": "y"}) == "y", "forged spell described in French")
	TranslationServer.set_locale("en")
	check(Spell.describe({"description": "x", "description_fr": "y"}) == "x", "forged spell described in English")


func _damage(s: Dictionary) -> float:
	return s.emit.body.on_hit.filter(func(f): return f.type == "damage")[0].amount


## Skills for the tests (Upgrades.LIST is filled skill by skill).
const SKILLS := {
	"tough": {"name": "Tough", "desc": "+%d max health", "step": 25, "max": 4, "kind": "hero", "stat": "hp"},
	"quick": {"name": "Quick", "desc": "+%d%% move speed", "step": 10, "max": 1, "kind": "hero", "stat": "speed%", "pct": true},
	"vigor": {"name": "Vigor", "desc": "+%d max mana", "step": 50, "max": 4, "kind": "hero", "stat": "mana"},
	"magnet": {"name": "Magnet", "desc": "+%d%% pickup radius", "step": 30, "max": 5, "kind": "hero", "stat": "pickup%", "pct": true},
	"swift": {"name": "Swift", "desc": "-%d%% cooldown", "step": -10, "max": 9, "kind": "spell", "stat": "cooldown%", "pct": true},
	"thrift": {"name": "Thrift", "desc": "-%d%% mana cost", "step": -15, "max": 11, "kind": "spell", "stat": "mana_cost%", "pct": true},
}


func _test_upgrades() -> void:
	var s := Spell.base()
	# Nested casts are scaled too.
	var boom := Spell.sanitize({"emit": {"body": {"on_expire": [{"type": "cast", "emit": {"body": {
		"on_hit": [{"type": "damage", "amount": 10}]}}}]}}})
	check(Spell.scale_damage(boom, 2.0).emit.body.on_expire[0].emit.body.on_hit[0].amount == 20.0, "nested damage scaled")
	check(is_equal_approx(_damage(Spell.scale_damage(s, 1.5)), _damage(s) * 1.5), "damage scaled")
	check(["I", "II", "III", "IV", "V", "IX", "XI"] == [1, 2, 3, 4, 5, 9, 11].map(Upgrades.roman), "levels in roman numerals")
	check(Upgrades.title(Upgrades.LIST.haste, 3) == "Tachos III" and Upgrades.title(Upgrades.LIST.channeling, 1) == "Meditatio", "single-level skill has no numeral")
	check(Upgrades.describe(Upgrades.LIST.thrift) == "-15% mana cost", "thrift described")
	check(Upgrades.describe(Upgrades.LIST.damage, 3) == "+75% damage\n+24% mana cost of the spell", "a skill's total over its levels")
	var free := Stats.total([Upgrades.bonus(Upgrades.LIST.thrift, 11)])
	check(is_equal_approx(Stats.total([Upgrades.bonus(Upgrades.LIST.thrift, 2)]).mana_cost, 0.7) and free.mana_cost == 0.0, "thrift: -15% a level, down to free")
	check(Stats.cost(10, 0.01) == 1 and Stats.cost(0.5, 0.01) == 0.5 and Stats.cost(10, free.mana_cost) == 0, "free spells only at -100%")
	check(Upgrades.describe(Upgrades.LIST.toughness) == "+25 max HP" and Upgrades.LIST.toughness.max == 4, "toughness described")
	check(Stats.total([Upgrades.bonus(Upgrades.LIST.toughness, 4)]).hp == 200.0, "toughness: +25 max HP a level, up to IV")
	check(Upgrades.describe(Upgrades.LIST.reservoir) == "+50 max mana" and Stats.total([Upgrades.bonus(Upgrades.LIST.reservoir, 4)]).mana == 300.0, "reservoir: +50 max mana a level, up to IV")
	check(Upgrades.describe(Upgrades.LIST.channeling) == "+300% mana regen standing still" and Upgrades.LIST.channeling.max == 1, "channeling described")
	check(Stats.total([Upgrades.bonus(Upgrades.LIST.channeling, 1)]).still_regen == 4.0 and Stats.BASE.still_regen == 1.0, "channeling: mana regen x4 standing still")
	var mage := Player.new()
	mage.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.channeling, 1)])
	mage._still = Player.STILL_TIME + 0.1
	var still: bool = mage.channeling()
	mage._still = 0.0
	check(still and not mage.channeling(), "channeling only standing still")
	mage.free()
	check(Upgrades.LIST.fleetness.max == 8 and is_equal_approx(Stats.total([Upgrades.bonus(Upgrades.LIST.fleetness, 3)]).speed, 286.0), "fleetness: +10 % move speed a level, up to VIII")
	check(Upgrades.bonus(SKILLS.tough, 3) == {"hp": 75.0} and Upgrades.bonus(SKILLS.quick, 1) == {"speed%": 0.1}, "skills are Stats bonuses")
	var rng := RandomNumberGenerator.new()
	var offers := Upgrades.offers({}, rng, "", 3, SKILLS)
	check(offers.size() == 3 and offers.all(func(o): return o.level == 1), "3 offers, at level I")
	check(offers.map(func(o): return o.id).reduce(func(seen, id): seen[id] = 1; return seen, {}).size() == 3, "distinct offers")
	check(Upgrades.offers({}, rng, "spell", 3, SKILLS).size() == 2, "a kind offers its own skills")
	var catena: Dictionary = Upgrades.LIST.chaining
	check(catena.max == 5 and Upgrades.title(catena, 5) == "Catena V" and Stats.total([Upgrades.bonus(catena, 5)]).chain == 5.0, "Catena: +1 chained enemy a level, up to V")
	var aether: Dictionary = Upgrades.LIST.ether_charge
	check(aether.max == 5 and aether.spell == "lightning" and is_equal_approx(Stats.total([Upgrades.bonus(aether, 5)]).ether, 0.4), "Aether: -12 % Fulmen mana cost a level, up to V")
	var st := Stats.total([Upgrades.bonus(aether, 5)])
	check(Stats.cost(50, Stats.cost_mult(st, "primary")) == 20 and Stats.cost(50, Stats.cost_mult(st, "secondary")) == 50, "Aether lightens the primary spell only")
	var dear := Stats.total([Upgrades.bonus(Upgrades.LIST.stun, 5), Upgrades.bonus(Upgrades.LIST.chaining, 5)])
	check(is_equal_approx(Stats.total([Upgrades.bonus(Upgrades.LIST.damage, 7)]).ether, 1.56), "7 levels at 8 %: +56 % mana cost")
	check(is_equal_approx(Stats.cost(50, Stats.cost_mult(dear, "primary")), 90.0) and Stats.cost(50, Stats.cost_mult(dear, "secondary")) == 50
		and "\n" in Upgrades.describe(Upgrades.LIST.stun) and not "\n" in Upgrades.describe(aether), "a sub-skill makes its spell dearer, +8 % a level")
	var sharp := Stats.total([Upgrades.bonus(Upgrades.LIST.precision, 5)])
	check(is_equal_approx(Stats.cost(50, Stats.cost_mult(sharp, "primary")), 70.0) and is_equal_approx(Stats.cost(50, Stats.cost_mult(sharp, "secondary")), 70.0)
		and Upgrades.describe(Upgrades.LIST.precision) == "+20% critical chance\n+8% mana cost of the spells", "crits make every spell dearer, +8 % a level")
	check(is_equal_approx(Stats.total([Upgrades.bonus(Upgrades.LIST.haste, 3)]).mana_cost, 1.24), "a faster cast rate makes every spell dearer, +8 % a level")
	var ring := Stats.total([Upgrades.bonus(Upgrades.LIST.ring_might, 2), Upgrades.bonus(Upgrades.LIST.ring_volley, 3)])
	check(is_equal_approx(Stats.cost(50, Stats.cost_mult(ring, "secondary")), 70.0) and Stats.cost(50, Stats.cost_mult(ring, "primary")) == 50, "the ring of fire's skills make it dearer, the primary untouched")
	var rigor: Dictionary = Upgrades.LIST.harden
	check(rigor.max == 5 and rigor.spell == "frost_jet" and is_equal_approx(Stats.total([Upgrades.bonus(rigor, 5)]).harden, 0.15), "Rigor: +3 % freeze chance a level, up to V, for Flatus Gelidus")
	var stupor: Dictionary = Upgrades.LIST.stun
	check(stupor.max == 5 and stupor.spell == "lightning" and is_equal_approx(Stats.total([Upgrades.bonus(stupor, 5)]).stun, 0.15), "Stupor: +3 % stun chance a level, up to V, for Fulmen")
	var tela: Dictionary = Upgrades.LIST.more_missiles
	check(tela.max == 5 and tela.spell == "magic_missile" and Stats.total([Upgrades.bonus(tela, 5)]).missiles == 5.0, "Plura Tela: +1 missile a level, up to V, for Telum Magicum")
	var mm := Player.new()
	mm.stats = Stats.total([Upgrades.bonus(tela, 2)])
	var mms := {"emit": {"count": 1, "spread": 0}}
	check(mm.emit("primary", mms).count == 3 and mm.emit("primary", mms).spread > 0 and mm.emit("secondary", mms).count == 1 and mms.emit.count == 1, "Plura Tela adds missiles to the primary cast only, never to the spell data")
	mm.free()
	var vis: Dictionary = Upgrades.LIST.potent_missiles
	check(vis.max == 5 and vis.spell == "magic_missile" and is_equal_approx(Stats.total([Upgrades.bonus(vis, 5)]).potency, 2.0), "Vis Teli: +20 % Telum Magicum damage a level, up to V")
	var sub := {"chaining": catena}
	check(Upgrades.offers({}, rng, "spell", 3, sub).is_empty() and Upgrades.offers({}, rng, "spell", 3, sub, "fireball").is_empty()
		and Upgrades.offers({}, rng, "spell", 3, sub, "lightning").size() == 1, "a sub-skill only for its base spell (Fulmen), never a forged one")
	var procella: Dictionary = Upgrades.LIST.hurricane
	check(procella.max == 5 and Upgrades.title(procella, 5) == "Procella V" and procella.spell == "frost_jet"
		and Stats.total([Upgrades.bonus(procella, 5)]).gust == 300.0, "Procella: a Flatus Gelidus sub-skill, up to V")
	var chill: Dictionary = Upgrades.LIST.chill_wind
	check(chill.max == 5 and chill.spell == "frost_jet" and is_equal_approx(Stats.total([Upgrades.bonus(chill, 5)]).chill, 0.5), "Ventus Algidus: Flatus Gelidus slows 10 % more a level, up to V")
	var conus := {"cone_of_ice": Upgrades.LIST.cone_of_ice}
	check(Upgrades.offers({}, rng, "spell", 3, conus, "frost_jet").size() == 1 and Upgrades.offers({}, rng, "spell", 3, conus, "lightning").is_empty()
		and Upgrades.title(conus.cone_of_ice, 5) == "Conus Glaciei V", "Conus Glaciei: for Flatus Gelidus only, up to V")
	var favillae: Dictionary = Upgrades.LIST.embers
	check(favillae.max == 5 and favillae.spell == "fireball" and Upgrades.title(favillae, 5) == "Favillae V"
		and is_equal_approx(Stats.total([Upgrades.bonus(favillae, 5)]).embers, 0.5) and not Spell.sanitize({"embers": 5}).has("embers"),
		"Favillae: embers +10 % of the damage a second a level, up to V, only for Pila Ignea, never spell data")
	var immo: Dictionary = Upgrades.LIST.immolation
	check(immo.max == 5 and immo.spell == "fireball" and is_equal_approx(Stats.total([Upgrades.bonus(immo, 5)]).immolate, 1.0), "Immolatio: Pila Ignea burns 20 % more of its damage a second a level, up to V")
	var displosio: Dictionary = Upgrades.LIST.explode
	check(displosio.max == 5 and Upgrades.title(displosio, 5) == "Displosio V" and Stats.total([Upgrades.bonus(displosio, 5)]).explode == 250.0 and not "px" in Upgrades.describe(displosio)
		and Upgrades.offers({}, rng, "spell", 3, {"explode": displosio}, "lightning").is_empty()
		and Upgrades.offers({}, rng, "spell", 3, {"explode": displosio}, "fireball").size() == 1, "Displosio: +50 px of blast a level (not shown), up to V, only for Pila Ignea")
	check(Upgrades.offers({"tough": 2}, rng, "hero", 4, SKILLS).any(func(o): return o == {"id": "tough", "level": 3}), "the next level offered")
	check(Upgrades.offers({"tough": 4, "quick": 1, "vigor": 4, "magnet": 5}, rng, "hero", 3, SKILLS).is_empty(), "maxed skills not offered")
	var haste: Dictionary = Upgrades.LIST.haste
	check(haste.max == 9 and is_equal_approx(Stats.total([Upgrades.bonus(haste, 3)]).cast_rate, 1.3), "Haste: +10 % cast rate per level, 9 levels")
	var fireproof: Dictionary = Upgrades.LIST.fireproof
	check(fireproof.max == 9 and is_equal_approx(Stats.total([Upgrades.bonus(fireproof, 3)]).fire, 0.7), "Fireproof: +10 % fire resistance per level, 9 levels")
	var burnt := Player.new()
	burnt.stats = Stats.total([Upgrades.bonus(fireproof, 5)])
	burnt.hp = 100.0
	burnt.hurt(10.0, true)
	burnt.hurt(10.0)
	check(is_equal_approx(burnt.hp, 85.0), "Fireproof cuts fire damage only")
	burnt.free()
	check(RunState.ENEMIES.fire_mage.get("fire") and RunState.ENEMIES.burning_archer.get("fire") and not RunState.ENEMIES.archer.has("fire"), "fire enemies marked")
	var flow: Dictionary = Upgrades.LIST.flow
	check(flow.max == 9 and is_equal_approx(Stats.total([Upgrades.bonus(flow, 2)]).mana_regen, Stats.BASE.mana_regen * 1.7), "Flow: +35 % mana regeneration per level, 9 levels")
	var precision: Dictionary = Upgrades.LIST.precision
	check(precision.max == 5 and is_equal_approx(Stats.total([Upgrades.bonus(precision, 2)]).crit, Stats.BASE.crit + 0.4) and Stats.total([Upgrades.bonus(precision, 5)]).crit == 1.0, "Precision: +20 % critical chance per level, 100 % at level 5")
	var power: Dictionary = Upgrades.LIST.damage
	var pst := Stats.total([Upgrades.bonus(power, 3)])
	check(power.max == 9 and is_equal_approx(pst.potency, 1.75) and is_equal_approx(pst.ether, 1.24)
		and is_equal_approx(Stats.total([Upgrades.bonus(power, 9), Upgrades.bonus(Upgrades.LIST.potent_missiles, 5)]).potency, 6.5),
		"Power: +25 % primary cast damage per level, 9 levels, +8 % mana cost a level")
	var antidote: Dictionary = Upgrades.LIST.antidote
	check(antidote.max == 9 and is_equal_approx(Stats.total([Upgrades.bonus(antidote, 3)]).poison, 0.7), "Antidote: +10 % poison resistance per level, 9 levels")
	var magnetism: Dictionary = Upgrades.LIST.magnetism
	check(magnetism.max == 5 and is_equal_approx(Stats.total([Upgrades.bonus(magnetism, 2)]).pickup, Stats.BASE.pickup * 1.6), "Magnetism: +30 % pickup radius per level, 5 levels")


func _test_run() -> void:
	var run := RunState.new()
	var p := ProfileState.new()
	run.start(p.equipped_spells(), [{"damage%": 0.5}])
	check(run.spells.keys() == ["primary"], "one spell, no secondary or ultimate")
	check(is_equal_approx(_damage(run.spells.primary), _damage(p.equipped_spells().primary) * 1.5), "damage bonus applied")
	var got := []
	run.offered.connect(func(o): got.append(o))
	var gained := [0]
	run.level_gained.connect(func(): gained[0] += 1)
	run.add_xp(RunState.xp_to_next(1) - 1)
	check(run.level == 1 and gained[0] == 0, "no level-up before the threshold")
	run.add_xp(1 + RunState.xp_to_next(2))  # two level-ups at once
	check(run.level == 3 and gained[0] == 1, "one refill for the levels gained at once")
	check(got.is_empty() and run.offers.is_empty(), "a level-up offers no upgrade")
	run.list = {}
	run.collect("grimoire_hero", 1)
	check(run.pending.is_empty() and run.offers.is_empty(), "a grimoire with no skill to offer is lost")
	run.list = SKILLS
	run.collect("grimoire_hero", 1)
	run.collect("grimoire_spell", 1)  # two grimoires queue
	check(run.pending == ["hero", "spell"] and got.size() == 1 and run.offers.size() == 3, "grimoires queue")
	check(run.offers.all(func(o): return SKILLS[o.id].kind == "hero"), "a red grimoire offers hero skills")
	run.offers = [{"id": "tough", "level": 1}]
	var hp: float = run.stats.hp
	check(run.choose(0), "a second choice waits")
	check(run.stats.hp == hp + 25.0 and run.levels == {"tough": 1}, "skill taken at level I")
	check(run.offers.all(func(o): return SKILLS[o.id].kind == "spell"), "a blue grimoire offers spell skills")
	var cost := run.mana_cost("primary")
	run.offers = [{"id": "thrift", "level": 1}]
	check(not run.choose(0) and run.pending.is_empty() and run.offers.is_empty(), "all choices made")
	check(run.mana_cost("primary") < cost, "spell skill applied")
	run.pending = ["hero"]
	run.offers = [{"id": "tough", "level": 2}]
	run.choose(0)
	check(run.stats.hp == hp + 50.0 and run.levels.tough == 2, "taken again: level II")
	run.start(p.equipped_spells())
	check(run.levels.is_empty() and run.stats.hp == Stats.BASE.hp, "a new run starts with no skill")
	_test_inspiration(run)
	run.list = Upgrades.LIST
	run.start(p.equipped_spells(), [{"gold%": 0.5}, {"mana_cost%": -0.5}])
	check(is_equal_approx(run.mana_cost("primary"), Spell.mana_cost(run.spells.primary) * 0.5), "mana cost stat")
	run.collect("gold", 10)
	check(run.gold == 15, "gold bonus")
	_test_augments(run, p)
	run.wave = 6
	run.killed("boss")
	var kills := run.kills
	run.killed("grave_maw")
	check(run.kills == kills + 401, "a boss monster adds its kills")
	run.pending = ["spell"]
	run.list = SKILLS
	run.levels = {"tough": 2}
	run.base = "lightning"
	run._restat()
	var snap: Dictionary = JSON.parse_string(JSON.stringify(run.to_dict()))  # as saved in the profile
	var back := RunState.new()
	back.list = SKILLS
	check(back.restore(snap) and back.wave == 6 and back.kills == run.kills and back.level == run.level
		and back.spells.primary == run.spells.primary and back.stats == run.stats and back.levels == run.levels
		and back.pending == ["spell"] and back.base == "lightning" and is_equal_approx(back.mana_cost("primary"), run.mana_cost("primary")),
		"a saved run comes back as it was")
	check(not back.restore({}) and not back.restore({"spells": "x"}), "no run in a broken save")
	run.list = Upgrades.LIST
	back.free()
	p.run = snap
	var p2 := ProfileState.new()
	p2.apply(p.to_dict())
	check(p2.run.wave == 6, "the saved run is part of the profile (and its cloud copy)")
	p2.free()
	p.run = {}
	var r := run.finish()
	check(not run.active and r.bosses == 2 and r.score == run.score(), "run result")
	run.free()
	p.free()


## Augments: bought once in the shop and kept, the slotted ones start every run.
func _test_augments(run: Object, p: Object) -> void:
	p.path = "user://test_augments.json"
	var in_cats := []
	for ids in ProfileState.AUGMENT_CATS.values():
		in_cats += ids
	in_cats.sort()
	var all: Array = ProfileState.AUGMENTS.keys()
	all.sort()
	check(in_cats == all, "every augment in one shop category")
	p.gold = 0
	check(not p.buy_augment("ring_of_fire") and p.augments.is_empty(), "too poor for the ring")
	p.gold = 3000
	check(p.buy_augment("ring_of_fire") and p.gold == 1500 and p.slotted == ["ring_of_fire"], "ring bought and slotted")
	check(not p.buy_augment("ring_of_fire") and p.gold == 1500, "bought once")
	check(p.buy_augment("shield") and p.slotted == ["ring_of_fire", "shield"], "shield bought and slotted")
	p.slotted = ["a", "b", "c"]  # full
	check(not p.can_slot("shield"), "no more than SLOTS")
	p.slotted = ["ring_of_fire"]
	check(p.toggle_augment("shield") and p.toggle_augment("ring_of_fire") and p.slotted == ["shield"], "slot and unslot")
	p.toggle_augment("ring_of_fire")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(p.to_dict()))
	saved.slotted.append("god_mode")
	p.apply(saved)
	check(p.augments.size() == 2 and p.slotted == ["shield", "ring_of_fire"], "augments saved, unknown dropped")
	run.start(p.equipped_spells(), [], p.slotted_augments())
	check(run.spells.secondary.emit.pattern == "radial" and run.passives == ["shield"], "a run starts with the slotted augments")
	run.start(p.equipped_spells(), [], [ProfileState.AUGMENTS.initiate.merged({"id": "initiate"}),
		ProfileState.AUGMENTS.adept.merged({"id": "adept"})], "lightning")
	check(run.levels == {"stun": 2, "chaining": 2, "ether_charge": 2}, "Adept: the base spell's sub-skills start at II")
	run.start(p.equipped_spells(), [], [ProfileState.AUGMENTS.grand_master.merged({"id": "grand_master"})], "")
	check(run.levels.is_empty(), "no sub-skills for a spell without a base")
	run.start(p.equipped_spells(), [], p.slotted_augments())
	var l := Player.clean_loadout(JSON.parse_string(JSON.stringify({"spells": run.spells, "passives": run.passives})))
	check(l.spells.has("secondary") and l.passives == ["shield"], "loadout keeps the augments")
	check(Player.clean_loadout({"passives": ["god_mode", "potions"]}).passives == ["potions"], "unknown passive dropped")
	var st: Dictionary = Player.clean_loadout({"stats": {"armor": 5, "hp": "x", "god": 1}}).stats
	check(st.armor == Stats.BOUNDS.armor[1] and st.hp == Stats.BASE.hp and st.keys() == Stats.BASE.keys(), "loadout stats clamped")
	var me := Player.new()
	me.loadout_json = JSON.stringify(l)
	me.hurt(10.0, false, false, true)
	check(me.hp == me.stats.hp - 10.0 and me.shield == Player.SHIELD_HP, "a doom goes through the shield")
	me.hp = me.stats.hp
	me.hurt(30.0)
	check(me.hp == me.stats.hp and me.shield == Player.SHIELD_HP - 30.0, "shield absorbs")
	me.hurt(30.0)
	check(me.hp == me.stats.hp and me.shield == 0.0 and me.shield_wait == Player.SHIELD_WAIT, "shield takes the whole hit, then breaks")
	# Its skills (Upgrades "augment"): offered only with it slotted; Aigis tops up a shield that is up.
	var rng := RandomNumberGenerator.new()
	var mine := func(ids: Array) -> Array:
		var got := {}
		for i in 50:
			for o in Upgrades.offers({}, rng, "", 40, Upgrades.LIST, "", ids):
				got[o.id] = 1
		return got.keys().filter(func(id): return Upgrades.LIST[id].has("augment"))
	check(mine.call([]).is_empty() and mine.call(["shield"]).all(func(id): return Upgrades.LIST[id].augment == "shield") \
		and "aegis" in mine.call(["shield"]) and "ring_volley" in mine.call(["ring_of_fire"]), "an augment's skills only with it slotted")
	run.start(p.equipped_spells(), [], p.slotted_augments())
	check(run.augments == ["shield", "ring_of_fire"] and run.to_dict().augments == run.augments, "a run knows its augments")
	var sh := Player.new()
	sh.loadout_json = JSON.stringify(l.merged({"fresh": true}))
	var up := l.duplicate(true)
	up.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.aegis, 2), Upgrades.bonus(Upgrades.LIST.renewal, 5)])
	sh.loadout_json = JSON.stringify(up)
	check(sh.shield == Player.SHIELD_HP * 1.5 and sh.shield_max() == sh.shield and is_equal_approx(sh.shield_time(), Player.SHIELD_WAIT * 0.4), "Aigis and Ananeosis")
	check(sh.emit("secondary", Spell.sanitize(ProfileState.RING_OF_FIRE)).count == 12, "no volley without Plures Flammae")
	sh.stats = Stats.total([Upgrades.bonus(Upgrades.LIST.ring_volley, 2)])
	check(sh.emit("secondary", Spell.sanitize(ProfileState.RING_OF_FIRE)).count == 16, "Plures Flammae: +2 fireballs a level")
	sh.free()
	l.passives = ["potions"]
	me.loadout_json = JSON.stringify(l)
	check(me.shield == 0.0 and me.potions == Player.POTIONS, "no shield without the passive, potions with theirs")
	me.hp = me.stats.hp
	me.hurt(me.stats.hp * 0.8)
	check(me.hp == me.stats.hp * 0.7 and me.potions == Player.POTIONS - 1, "a potion is drunk below 30% HP")
	me.hp = me.stats.hp - 20.0
	var orb := preload("res://game/pickup.gd").new()
	me.mana = 0.0
	orb.kind = "mana"
	orb.give(me)
	check(me.mana == me.stats.mana * orb.REFILL, "mana orb refills")
	me.mana = 0.0
	orb.left = orb.EXPIRE / 2.0
	orb.give(me)
	check(is_equal_approx(me.mana, me.stats.mana * orb.REFILL / 2.0), "a mana orb halfway to expiring refills half")
	orb.left = orb.EXPIRE
	me.mana = me.stats.mana * orb.REFILL
	orb.kind = "life"
	orb.give(me)
	check(me.hp == me.stats.hp, "life orb heals, capped")
	check(not orb.wants(me), "a life orb is left alone at full health")
	orb.kind = "mana"
	check(orb.wants(me), "a mana orb is wanted below full mana")
	me.mana = me.stats.mana
	check(not orb.wants(me), "a mana orb is left alone at full mana")
	orb.kind = "life"
	me.hurt(30.0)
	me.mana = 0.0
	l.refill = true
	me.loadout_json = JSON.stringify(Player.clean_loadout(JSON.parse_string(JSON.stringify(l))))
	check(me.hp == me.stats.hp and me.mana == minf(me.stats.mana, Player.LEVEL_UP_HEAL), "a level-up gives 100 health and mana, capped")
	orb.kind = "gold"
	var floor := Node2D.new()
	floor.add_child(orb)
	orb._process(0.1)
	check(orb._hop().x > 0.0, "gold pops up when dropped")
	orb._process(1.0)
	check(orb._hop() == Vector2.ZERO and floor.get_child_count() == 2, "gold lands and glints once")
	orb._process(1.0)
	check(floor.get_child_count() == 2, "a single glint")
	check(orb.gold_tier(1)[1] != orb.gold_tier(2)[1] and orb.gold_tier(3)[1] == orb.gold_tier(9)[1]
		and orb.gold_tier(40)[2] > orb.gold_tier(1)[2], "a gold heap looks as rich as it is")
	floor.free()
	me.free()
	run.start({}, [])
	check(run.passives.is_empty() and run.spells.is_empty(), "no augment slotted, none in the run")
	_test_perks(run, p)
	DirAccess.remove_absolute(p.path)


## Inspiration: a 4th card per grimoire, once; not stacked with Creativity.
func _test_inspiration(run: Object) -> void:
	run.list = SKILLS.merged({"inspiration": Upgrades.LIST.inspiration})
	var ids := func(): return run.offers.map(func(o): return o.id)
	for c in [[3, {}, 3, true], [3, {"inspiration": 1}, 4, false], [4, {}, 4, false]]:
		run.bonuses = [{"choices": c[0] - 3.0}]
		run.levels = c[1]
		run._restat()
		run.pending = ["hero"]
		run.offers = []
		run._offer()
		check(run.offers.size() == c[2] and (c[3] or not "inspiration" in ids.call()),
			"inspiration: %d cards with perk %d, skill %s" % [c[2], c[0], c[1]])
	run.bonuses = []
	run.levels = {}
	run.pending = []
	run.offers = []
	run._restat()
	# Rare: in a grimoire's draw at its chance only (task #614).
	var rng := RandomNumberGenerator.new()
	rng.seed = 614
	var seen := 0
	for i in 1000:
		seen += Upgrades.offers({}, rng, "hero", 99).filter(func(o): return o.id == "inspiration").size()
	check(seen > 100 and seen < 200, "inspiration rare: %d draws in 1000" % seen)
	seen = 0  # Meditatio rarer still (task #620)
	for i in 1000:
		seen += Upgrades.offers({}, rng, "spell", 99).filter(func(o): return o.id == "channeling").size()
	check(seen > 20 and seen < 90, "meditation rare: %d draws in 1000" % seen)


## Perks: passive augments with Stats bonuses, run rules, extra slots.
func _test_perks(run: Object, p: Object) -> void:
	p.gold = 100000
	p.slotted = []
	p.bonuses = {}
	for id in ["life_up", "creativity", "head_start", "hardcore"]:
		check(p.buy_augment(id), "%s bought" % id)
	check(p.slotted == ["life_up", "creativity", "head_start"], "three slots")
	check(p.bonus_price("slots") == 2500 and p.buy_bonus("slots") and p.bonus_price("slots") == 20000, "a fourth slot, the fifth far dearer")
	check(p.toggle_augment("hardcore") and p.slots() == 4, "fourth slot used")
	var s := Stats.total(p.bonus_list())
	check(s.hp == Stats.BASE.hp + 25.0 and s.armor == -1.0 and s.damage == 2.0, "perk bonuses in the stats")
	run.start(p.equipped_spells(), p.bonus_list(), p.slotted_augments())
	check(run.stats.choices == 4 and run.pending == Upgrades.KINDS, "4 choices, a red and a blue grimoire to open")
	run.list = SKILLS
	run._offer()
	check(run.offers.size() == 4, "a grimoire offers 4 cards")
	run.list = Upgrades.LIST
	var me := Player.new()
	me.loadout_json = JSON.stringify(Player.clean_loadout({"stats": run.stats, "fresh": true}))
	me.hurt(10.0)
	check(me.hp == me.stats.hp - 20.0, "hardcore: double damage taken")
	me.free()
	p.slotted = []
	p.bonuses = {}


## Every monster has a 3D look moving for each of its spells and dying;
## bosses die in a show of their own: blasts, then gone.
func _test_boss_death() -> void:
	for k in RunState.ENEMIES:
		var e: Dictionary = RunState.ENEMIES[k]
		var looks := [k] + ([k + "_" + e.variant[0]] if e.has("variant") else [])
		var anims: Array = e.get("spells", []).filter(func(sp): return Horde.SPELL_ANIM.has(sp.type)).map(func(sp): return Horde.SPELL_ANIM[sp.type][0])
		anims.append("attack")
		for look in looks:
			check(Monster3D.LOOKS.has(look), "%s has a 3D look" % look)
			var still: bool = Monster3D.LOOKS.get(look, {}).get("eye", false)  # the Blight Eye floats, no moves
			for a in anims + ["walk", "death"]:
				var anim := Monster3D.move_anim(look, Monster3D.act_move(look, a) if a in anims else a)
				check(still or anim != "", "%s moves for %s" % [look, a])
	var horde := Horde.new()
	root.add_child(horde)
	var m := horde.spawn("skeleton", RunState.enemy_stats("skeleton", 1).merged({"look": "skeletal_warrior_helmet"}, true), Vector2(300, 300))
	var crowd: MonsterCrowd = m.crowd
	check(crowd != null and m.body == null and crowd.clips.has(Monster3D.move_anim(m.look, "walk")), "a monster's body has its moves, baked in its look's crowd")
	check(crowd.multimesh.mesh.get_surface_count() == 2, "its parts and weapons merged in one mesh, its eyes apart")
	horde.moving[m.i] = 1
	horde._pose(m, m.i, 0.05, MonsterCrowd.seen(null))
	var pose := MonsterCrowd.pose(m.clip, horde.b_t[m.i], horde.b_from[m.i], horde.b_blend[m.i], 0.0)
	check(m.move == "walk" and pose.r == crowd.clips[Monster3D.move_anim(m.look, "walk")][0] and pose.g > 0.0 and pose.a > 0.0, "it walks, blending from its idle")
	check(crowd._k == 1 and is_equal_approx(crowd._buf[16], pose.r) and is_equal_approx(crowd._buf[3], View.at(m.position).x), "drawn by its look's crowd, where it stands")
	crowd._process(0.0)
	check(crowd.multimesh.visible_instance_count == 1 and crowd._k == 0, "its crowd draws what was put this frame")
	paused = true
	crowd._process(0.0)
	check(crowd.multimesh.visible_instance_count == 1, "paused, the bodies stay drawn, frozen")
	paused = false
	MonsterCrowd._frame = -1
	MonsterCrowd._drawn = MonsterCrowd.SHADOWS_OFF + 1
	crowd._process(0.0)
	check(crowd.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "a big crowd casts no shadow")
	MonsterCrowd._frame = -1
	MonsterCrowd._drawn = MonsterCrowd.SHADOWS_ON - 1
	crowd._process(0.0)
	check(crowd.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "a small one casts again")
	m.add_status("freeze", 1.0, 1.0)
	horde._pose(m, m.i, 0.05, MonsterCrowd.seen(null))
	check(m.effects.has("status_freeze") and is_equal_approx(crowd._buf[15], Monster3D.tint(Monster3D.FREEZE, false).a), "a frozen one wears its ice, tinted")
	var boss := horde.spawn("boss", RunState.enemy_stats("boss", 1), Vector2(600, 300))
	check(boss.crowd == null and boss.body.anim != null and boss.body.anim.has_animation(Monster3D.move_anim("boss", "walk")), "a boss keeps its skeleton and its moves")
	horde.free()
	var fx := BossDeath.new()
	root.add_child(fx)
	check(fx._blasts.size() == BossDeath.BLASTS + BossDeath.RING, "blasts planned")
	fx._process(BossDeath.AGONY + 0.1)
	check(fx._flash.color.a > 0.5, "the big blast flashes the screen")
	fx._process(10.0)
	check(fx.is_queued_for_deletion(), "gone once it blew up")
	fx.free()
	# every other monster falls in its death move, then burns away
	var c := Horde.Corpse.new()
	root.add_child(c)
	check(not c.is_queued_for_deletion(), "a corpse plays its death")
	c._process(10.0)
	check(c.is_queued_for_deletion(), "a corpse fades out")
	c.free()


func _test_waves() -> void:
	check(RunState.wave_plan(1).all(func(k): return k == "skeleton"), "wave 1 is skeletons only")
	var w4 := RunState.wave_plan(4)
	check("imp" in w4 and w4.all(func(k): return RunState.ENEMIES[k].from <= 4), "kinds join wave after wave")
	check(RunState.wave_plan(4) == w4, "the same plan on every peer")
	var w12 := {}
	for k in RunState.wave_plan(12):
		w12[k] = true
	check(w12.size() >= 6, "late waves mix many kinds (%d)" % w12.size())
	for w in range(RunState.BOSS_EVERY, 100, RunState.BOSS_EVERY):
		var plan := RunState.wave_plan(w)
		check(RunState.is_boss(plan[0]) and plan.count(plan[0]) == 1, "boss wave")
		check(plan[0] == RunState.BOSSES[mini(w, RunState.BOSSES.keys().max())], "the boss of wave %d" % w)
	var w50 := RunState.wave_plan(50)
	check(w50.size() == 1001 and w50.count("skeleton") == 1000 and RunState.is_boss(w50[0]), "wave 50: its boss and 1000 skeletons")
	var attacks := []
	for k in ["bone_herald", "pyre_lord", "blight_eye"]:  # each one adds an attack
		var types: Array = RunState.ENEMIES[k].spells.map(func(sp): return sp.type)
		check(types.slice(0, attacks.size()) == attacks and types.size() == attacks.size() + 1, "%s stacks the attacks" % k)
		attacks = types
	var imps := func(w): return RunState.enemy_stats("archfiend", w).spells.filter(func(sp): return sp.has("imps"))[0].imps
	check(RunState.enemy_stats("grave_maw", 50).spells[0].every < RunState.ENEMIES.grave_maw.spells[0].every, "bosses cast faster")
	check(imps.call(70) > imps.call(60) and imps.call(80) > imps.call(70), "more imps every time the last boss comes back")
	for k in RunState.ENEMIES:
		for sp in RunState.ENEMIES[k].get("spells", []):
			check(sp.type in SPELL_TYPES, "%s casts a known spell" % k)
		var summons: Array = RunState.ENEMIES[k].get("spells", []).filter(func(sp): return sp.type == "summon")
		for other in summons.map(func(sp): return sp.kind):
			check(RunState.ENEMIES.has(other), "%s summons a known kind" % k)
		var e: Array = RunState.ENEMIES[k].get("effect", [])
		check(not e or e[0] in ["poison", "freeze", "stun"], "%s puts a known status" % k)
		check(not RunState.ENEMIES[k].has("gunk") or e and e[0] == "poison", "%s gunk is poison" % k)
	check(RunState.wave_plan(19).size() > RunState.wave_plan(4).size(), "waves grow")
	var gained := {}  # levels a wave brings -> how many waves bring that many
	var xp := 0.0
	var lvl := 1
	for w in range(1, 31):
		var before := lvl
		for k in RunState.wave_plan(w):
			xp += RunState.enemy_stats(k, w).xp * RunState.share(w)  # a kill gives its XP at that chance (main.gd)
		while xp >= RunState.xp_to_next(lvl):
			xp -= RunState.xp_to_next(lvl)
			lvl += 1
		gained[lvl - before] = gained.get(lvl - before, 0) + 1
	check(gained.get(0, 0) >= 3 and gained.get(2, 0) >= 3, "a wave brings no level, one or several: not one each %s" % gained)
	# Waves spawn out of every mage's view: tests/test_arena.gd (Arena.spawn_point).
	var sk := func(w): return RunState.enemy_stats("skeleton", w)
	var thin := func(w): return sqrt(RunState.share(w))  # more of them, each one weaker
	check(is_equal_approx(sk.call(30).hp / thin.call(30), 2.0 * sk.call(1).hp / thin.call(1)) and is_equal_approx(sk.call(30).damage / thin.call(30), 2.0 * sk.call(1).damage / thin.call(1)), "monsters x2 by wave 30")
	check(range(50, 60).any(func(w): return RunState.wave_plan(w).size() > 2000) and RunState.share(60) < 0.2, "late horde waves: thousands, each kill worth a share")
	check(is_equal_approx(sk.call(30).speed, Stats.BASE.speed) and sk.call(15).speed > sk.call(1).speed, "monsters as fast as a mage by wave 30")
	check(is_equal_approx(sk.call(200).speed, Stats.BASE.speed * RunState.SPEED_MAX) and RunState.enemy_stats("imp", 1).speed == RunState.ENEMIES.imp.speed, "at most SPEED_MAX of it")
	var lich := func(w): return RunState.enemy_stats("boss", w)
	check(lich.call(20).hp / lich.call(10).hp > sk.call(20).hp / sk.call(10).hp and lich.call(20).damage > lich.call(10).damage, "bosses scale harder")
	check(lich.call(30).hp - lich.call(20).hp > lich.call(20).hp - lich.call(10).hp, "faster and faster")
	var doom: Array = RunState.enemy_stats("grave_maw", 50).spells.filter(func(sp): return sp.type == "doom")
	check(doom and doom[0].every == 10.0 and not RunState.ENEMIES.blight_eye.spells.any(func(sp): return sp.type == "doom"), "the fifth boss dooms every 10 s")
	var types := {}
	for w in range(1, 60):
		var t := RunState.wave_type(w)
		types[t] = true
		var plan := RunState.wave_plan(w)
		match t:
			"elite": check(plan.all(func(k): return RunState.ENEMIES[k].hp >= RunState.TANKY), "elite wave %d is tanky" % w)
			"zombies": check(plan.all(func(k): return k in RunState.ZOMBIES), "zombie wave %d" % w)
			"horde": check(plan.size() >= 100 and plan.all(func(k): return k in RunState.SKELETONS), "skeleton horde %d" % w)
			"swarm": check(plan.count(plan[0]) == plan.size(), "swarm %d is of one kind" % w)
	check(types.size() == 6, "every wave type comes up (%s)" % [types.keys()])
	check(RunState.wave_type(3) == "mix" and RunState.ENEMIES.skeletal_knight.from > 10, "tanky kinds come late")
	check(RunState.ENEMIES.skeletal_knight.xp > RunState.ENEMIES.skeleton.xp and RunState.ENEMIES.skeleton.xp > RunState.ENEMIES.imp.xp, "harder kinds give more XP")
	var shielded := RunState.enemy_stats("poison_mage", 1)
	while shielded.look == "poison_mage":
		shielded = RunState.enemy_stats("poison_mage", 1)
	check(shielded.xp == 2 * RunState.ENEMIES.poison_mage.xp, "a shield doubles its hp and its XP")
	var looks := {}
	for i in 60:
		var st := RunState.enemy_stats("fire_mage", 1)
		looks[st.look] = st.hp
	check(looks.get("fire_mage_shield", 0.0) > looks.get("fire_mage", INF), "some mages wear a shield, tougher")


func _test_profile() -> void:
	# Menus pause the tree: a paused Online never finishes creating a character.
	check(root.get_node("Online").process_mode == Node.PROCESS_MODE_ALWAYS,"Online's requests run while menus pause the game")
	var online := root.get_node("Online")
	check(online.logged_in() or online.can_play(), "native builds play without an account (offline)")
	var path := "user://test_profile.json"
	DirAccess.remove_absolute(path)
	var p := ProfileState.new()
	p.load_profile(path)
	check(p.gold == 0 and p.spells.primary == "fireball", "fresh profile")
	check(p.available_spells("primary").size() == 4, "the base spells")
	# Bonus prices grow, and stop at max.
	check(p.bonus_price("vitality") == 50 and not p.buy_bonus("vitality"), "too poor")
	p.gold = 1000
	check(p.buy_bonus("vitality") and p.bonus_price("vitality") == 75 and p.gold == 950, "bonus bought, price grows")
	p.bonuses.focus = Profile_max("focus")
	check(p.bonus_price("focus") == -1 and not p.buy_bonus("focus"), "maxed bonus")
	check(p.buy_item("robe_warden") and p.equipped.robe == "robe_warden" and p.gold == 830, "item bought and equipped")
	check(not p.buy_item("robe_warden"), "item bought once")
	check(p.equip_item("robe_novice") and p.equip_item("robe_warden"), "re-equip owned")
	check(not p.equip_item("staff_crystal"), "cannot equip unowned")
	var st := Stats.total(p.bonus_list())
	check(st.hp == 100.0 + 30.0 + 10.0 and st.mana_regen == 5.0 + 3.0 * Profile_max("focus"), "stats sum items and bonuses")
	check(is_equal_approx(st.armor, 0.05), "robe armor")
	# End of run: gold kept, scores sorted, achievements reached.
	var reached := p.record_run({"score": 300, "wave": 10, "level": 4, "kills": 120, "bosses": 1, "gold": 70, "scrolls": 1})
	p.record_run({"score": 900, "wave": 3, "level": 2, "kills": 5, "bosses": 0, "gold": 5, "scrolls": 0})
	check(p.gold == 905 and p.blank_scrolls == 1, "gold and scrolls kept")
	check(p.scores[0].score == 900 and p.scores.size() == 2, "scores sorted")
	check("hunter" in reached and "boss" in reached and "wave10" in reached, "achievements reached")
	check(p.equip_spell("primary", "lightning") and not p.equip_spell("primary", "spark"), "equip known spells only")
	check(p.add_forged(Spell.base(), "user://spells/forged_1.spell") == "forged_1", "forged spell kept")
	check(p.base_of(p.forged[0]) == "fireball", "a forged spell of unknown origin gets its element's base spell's sub-skills")
	check(p.base_of(p.forged[0].merged({"base": "lightning"}, true)) == "lightning" and p.base_of(p.base_spells[1]) == "lightning",
		"a forged spell keeps its base spell's sub-skills")
	var owned := p.equipped_entries()
	check(owned.size() == 1 and owned[0].id == "forged_1", "forge picks among the equipped spells only")
	owned = p.available_spells("primary")
	var Forge: GDScript = load("res://ui/forge.gd")
	check(Forge.step(owned, "forged_1", 1) == owned[0].id and Forge.step(owned, owned[0].id, -1) == "forged_1",
		"forge spell picker wraps around")
	var forge: Control = Forge.new()
	var rows: Array = forge.stats(Spell.base())
	check(rows[0] == ["Mana cost", Spell.cost_text(Spell.base(), Spell.mana_cost(Spell.base()))]
		and rows.any(func(r): return r[0] == "Damage" and r[1] != "0"), "forge spell view shows the cost and damage")
	forge.free()
	p.set_look("hat", "#123456")
	p.set_look("hat", "not a color")
	# Save -> load round trip.
	var q := ProfileState.new()
	q.load_profile(path)
	for k in ["gold", "blank_scrolls", "owned", "equipped", "bonuses", "look", "stats", "spells", "scores"]:
		check(q.get(k) == p.get(k), "%s saved" % k)
	check(q.achievements == p.achievements, "achievements saved")
	check(q.equipped_spells().primary.name == Spell.base().name, "forged spell restored from its JSON")
	# The server's copy replaces the profile, nothing doubled.
	q.apply(p.to_dict())
	check(q.scores.size() == 2 and q.forged.size() == 1 and q.gold == p.gold, "profile replaced by a copy")
	q.apply({})
	check(q.gold == 0 and q.scores.is_empty() and q.spells.primary == "fireball", "empty copy resets")
	# Both sides' progress since their common copy is kept, nothing doubled or lost.
	var base := {"gold": 100, "stats": {"kills": 10, "best_wave": 5}, "owned": {"staff_oak": true},
		"equipped": {"staff": "staff_oak"}, "scores": [{"score": 1}], "achievements": {"boss": 50}}
	var mine := {"gold": 130, "stats": {"kills": 15, "best_wave": 9}, "owned": {"staff_oak": true, "ring_gold": true},
		"equipped": {"staff": "staff_ember"}, "scores": [{"score": 1}, {"score": 7}], "achievements": {"boss": 40}}
	var theirs := {"gold": 90, "stats": {"kills": 13, "best_wave": 6}, "owned": {"staff_oak": true, "robe_wind": true},
		"equipped": {"staff": "staff_oak"}, "scores": [{"score": 1}, {"score": 3}], "achievements": {"boss": 50}}
	var m := ProfileState.merge(base, mine, theirs)
	check(m.gold == 120 and m.stats.kills == 18 and m.stats.best_wave == 9, "merge adds both sides' gains")
	check(m.owned.has("ring_gold") and m.owned.has("robe_wind") and m.equipped.staff == "staff_ember", "merge keeps both purchases and the changed choice")
	check(m.scores.size() == 3 and m.scores[0].score == 7 and m.achievements.boss == 40, "merge unions scores, earliest achievement")
	var full := p.to_dict()
	var later := ProfileState.norm(full)
	later.gold += 50
	later.owned.robe_wind = true
	check(ProfileState.merge(full, full, later) == later, "nothing played locally: the server's copy")
	# A corrupt save is ignored, not fatal.
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string('{"gold": "lots", "equipped": {"robe": "robe_archmage"}, "bonuses": {"power": 99}, "spells": {"primary": "nope"}}')
	f.close()
	var c := ProfileState.new()
	c.load_profile(path)
	check(c.gold == 0 and c.equipped.robe == "robe_novice" and c.bonuses.power == 10 and c.spells.primary == "fireball", "corrupt save sanitized")
	for x in [p, q, c]:
		x.free()


func Profile_max(id: String) -> int:
	return ProfileState.BONUSES[id].max


## Every base spell and enemy kind runs in a real scene.
## A tentacle keeps its length and stays at the body while it walks: its tip
## steps after it.
func _test_tentacle() -> void:
	var t := Tentacle.new(0.0, 0)
	var center := Vector2.ZERO
	var far := 0.0
	for i in 600:  # 10 s at 60 fps, 120 px/s to the right
		center.x += 2.0
		t.follow(center, 0.0, 1.0 / 60.0, i / 60.0)
		var length := 0.0
		for k in t.chain.size() - 1:
			length += t.chain[k].distance_to(t.chain[k + 1])
		check(absf(length - Tentacle.LENGTH) < Tentacle.LENGTH * 0.2, "tentacle keeps its length: %s" % length)
		far = maxf(far, t.foot.distance_to(center))
	check(far < Tentacle.LENGTH * 1.5, "tentacle steps after the body: %s" % far)
	check(t.chain[0].distance_to(center) < Tentacle.ROOT + 1.0, "tentacle base on the body")
	# At running speed the arms keep walking around the body: the front ones reach ahead.
	var ahead := 0
	for d in 8:
		var w := Tentacle.new((d + 0.5) * TAU / 8, d % 2)
		for i in 120:  # 2 s at 220 px/s to the right, the mage's base speed
			w.follow(Vector2(i * 220.0 / 60.0, 0.0), 0.0, 1.0 / 60.0, i / 60.0)
		if w.chain[Tentacle.POINTS - 1].x > 119 * 220.0 / 60.0:
			ahead += 1
	check(ahead >= 2, "running tentacles reach ahead, not all trailing: %d of 8" % ahead)
	# Against a wall and an enemy: no point goes through either.
	var walls := Rect2(0, 0, 400, 400)
	var enemy := [Vector2(40, 200), 12.0]
	for d in 8:
		var w := Tentacle.new(d * TAU / 8, d % 2)
		for i in 300:  # rubs along the left wall, then stands by the enemy
			w.follow(Vector2(Tentacle.ROOT + 1.0, 100.0 + minf(i, 100)), PI / 2, 1.0 / 60.0, i / 60.0, walls, [enemy])
		for p in w.chain.slice(1):
			check(walls.grow(-Tentacle.THICK + 0.01).has_point(p), "tentacle inside the walls: %s" % p)
			check(p.distance_to(enemy[0]) >= enemy[1] + Tentacle.THICK - 0.01, "tentacle out of the enemy: %s" % p)
	# Walking into the map's walls (as the body does, sliding): no point ends in one.
	var inside := 0
	for d in 8:
		var w := Tentacle.new(d * TAU / 8, d % 2)
		var body := Arena.START
		var go := Vector2.from_angle(d * TAU / 8)
		for i in 400:
			body = Arena.slide(body, go * 3.0, Player.MOVE_RADIUS)
			w.follow(body, go.angle(), 1.0 / 60.0, i / 60.0, Arena.RECT, [], true)
			for p in w.chain.slice(1):
				if range(Arena.polygons.size()).any(func(j):  # in its box first: is_point_in_polygon misfires far out
						return Arena.boxes[j].has_point(p) and Geometry2D.is_point_in_polygon(p, Arena.polygons[j])):
					inside += 1
	check(inside == 0, "tentacles stay out of the map's walls: %d points in" % inside)


func _test_sfx() -> void:
	for n in Sfx.RECIPES:
		var s := Sfx.synth(Sfx.RECIPES[n])
		var peak := 0.0
		for x in s:
			peak = maxf(peak, absf(x))
		check(s.size() > 0 and peak > 0.05 and peak <= 1.0, "sound %s is audible and does not clip (peak %.2f)" % [n, peak])
	for k in Sfx.DEATHS:
		check(k in Run.ENEMIES and (Sfx.DEATHS[k] in Sfx.RECIPES or Sfx.DEATHS[k] in Sfx.RECORDED), "death sound of " + k)
	check(Sfx.stream("hit").data.size() == Sfx.synth(Sfx.RECIPES.hit).size() * 2, "16-bit sound data")
	check(Sfx.music_gain(0.0, 120.0) == 0.0 and Sfx.music_gain(5.0, 120.0) == 0.5 and Sfx.music_gain(60.0, 120.0) == 1.0 \
			and Sfx.music_gain(115.0, 120.0) == 0.5 and Sfx.music_gain(120.0, 120.0) == 0.0, "music fades in over its first 10 s, out over its last 10 s")
	check(Sfx.music_gain(1.5, 120.0, Sfx.BOSS_FADE) == 0.5, "a boss's music comes in faster")
	check(Sfx.tension(0, false) == 0.0 and Sfx.tension(Sfx.HORDE / 2, false) == 0.5 and Sfx.tension(999, false) == 1.0 \
			and Sfx.tension(0, true) == 1.0, "the fight's intensity grows with the crowd, full with a boss")
	var sfx_credits := FileAccess.get_file_as_string("res://assets/sfx/CREDITS.md")
	for n in Sfx.RECORDED:
		for i in range(1, Sfx.RECORDED[n][0] + 1):
			var f := "%s_%d.ogg" % [n, i]
			check(ResourceLoader.exists("res://assets/sfx/" + f) and (f in sfx_credits or ("%s_1.ogg" % n) in sfx_credits), "recording and its credits: " + f)
	for n in Sfx.LOOPS:
		check(Sfx.loop(n).loop and ("%s_1.ogg" % n) in sfx_credits, "looping recording: " + n)
	for k in Sfx.VOICES:
		check(k in Run.ENEMIES and (Sfx.VOICES[k] in Sfx.RECORDED or Sfx.VOICES[k] in Sfx.RECIPES), "voice of " + k)
	for fx in Horde.Zone.SOUNDS:
		check(Horde.Zone.SOUNDS[fx] in Sfx.RECIPES, "sound of a zone: " + fx)
	Sfx.voice("zombie", Vector2.ZERO)
	Sfx.play("hit")  # no autoload in tests: a no-op, not a crash
	var credits := FileAccess.get_file_as_string("res://assets/music/CREDITS.md")
	for t in Sfx.TRACKS:
		check(ResourceLoader.exists("res://assets/music/%s.ogg" % t) and (t + ".ogg") in credits, "music track and its credits: " + t)


func _test_play() -> void:
	var world := Node2D.new()
	root.add_child(world)
	var run := RunState.new()
	var p := ProfileState.new()
	var spells := {}
	for e in p.base_spells:
		spells[e.id] = e.spell
	run.start(spells)
	var player := Player.new()
	player.run = run
	player.position = Vector2(640, 360)
	world.add_child(player)
	player.set_physics_process(false)
	var horde := Horde.new()
	world.add_child(horde)
	await process_frame  # the tree runs: the horde's RPCs reach it
	var summons := []
	horde.summoned.connect(func(k, _pos, _hp): summons.append(k))
	for kind in RunState.ENEMIES:
		var e := horde.spawn(kind, RunState.enemy_stats(kind, 1), player.position + Vector2(150, 0).rotated(randf() * TAU))
		e.hp = 1e6
		e.max_hp = 1e6
		e.target = player
	await physics_frame
	var hp_before := 0.0
	for e in horde.foes:
		hp_before += e.hp
	var cast := {}
	for e in horde.foes:  # every spell, where it fits
		for sp in e.data.get("spells", []):
			e.hp = e.max_hp * 0.5
			if e.cast(sp, Vector2(40.0, 0.0)):
				cast[sp.type] = true
			e.hp = e.max_hp
		e.windup = 0.0
	check(cast.size() == SPELL_TYPES.size(), "every enemy spell casts: %s" % str(cast.keys()))
	var archer: Horde.Foe = horde.foes.filter(func(e): return e.kind == "archer")[0]
	var far := Vector2(Horde.VIEW.x + 100.0, 0.0)
	var spot := archer.position
	archer.position = Vector2(-500, -500)
	check(not archer.cast(archer.data.spells[0], far), "no enemy spell from off screen, off the map")
	check(archer.steer(far) != Vector2.ZERO and archer.steer(Vector2(100, 0)) == Vector2.ZERO, "a still one off the map walks in until on screen")
	archer.position = Arena.START
	check(archer.cast(archer.data.spells[0], Vector2(5000, 0)) and archer.steer(far) == Vector2.ZERO, "on the map, a shooter shoots from anywhere")
	archer.position = spot
	player.velocity = Vector2(0, 100)
	archer.predicts = false
	check(archer.lead(Vector2(260, 0), 260.0) == Vector2(260, 0), "a non-predicting one aims at the mage")
	var straight := archer.steer(far)
	archer.predicts = true
	var led := archer.lead(Vector2(260, 0), 260.0)
	check(led.y > 90.0 and led.y < 110.0 and led.x == 260.0, "a predicting one aims where the mage will be: %s" % led)
	check(archer.steer(far).y > straight.y or straight.dot(far.normalized()) <= 0.9, "a predicting one walks to cut the mage off (in the open)")
	check(archer.ahead(0.5) == player.position + Vector2(0, 50), "a predicting one drops its ground attacks ahead of the mage")
	archer.predicts = false
	check(archer.ahead(0.5) == player.position, "a non-predicting one drops them on the mage")
	player.velocity = Vector2.ZERO
	var lich: Horde.Foe = horde.foes.filter(func(e): return e.kind == "boss")[0]
	check(lich.body.rise == Staging.RISE, "a boss climbs out slowly, on stage")
	check(lich.walk_speed(far) > player.stats.speed and lich.walk_speed(Vector2(100, 0)) == lich.speed, "a boss outruns the mage until in cast range")
	for i in 90:  # the delayed parts: missile volleys, bites, imps hatching (the mage kept standing)
		player.hp = player.stats.hp
		await physics_frame
	check("skeleton" in summons and "hell_imp" in summons, "summons asked from main")
	var maw: Horde.Foe = horde.foes.filter(func(e): return e.kind == "grave_maw")[0]
	maw.position = player.position + Vector2(300, 0)
	maw.windup = 0.0
	player.hp = player.stats.hp
	maw.cast(maw.data.spells.filter(func(sp): return sp.type == "doom")[0], player.position - maw.position)
	for i in 45:  # the mage kept standing
		player.hp = player.stats.hp
		await physics_frame
	check(maw.position.distance_to(player.position) < maw.radius + player.radius + 20.0 and maw.lunge <= 0.0, "the doom flies onto the mage")
	check(root.find_children("*", "Node2D", true, false).any(func(n): return n is Horde.Beam), "the laser fires")
	var zones := root.find_children("*", "Node2D", true, false).filter(func(n): return n is Horde.Zone)
	check(zones.size() >= 4, "spells leave zones")
	await physics_frame
	hp_before = 0.0
	for e in horde.foes:
		hp_before += e.hp
	for id in spells:
		player.mana = 1000.0
		player.cooldowns = {}
		check(player.cast(id), "%s casts" % id)
		for i in 20:
			await physics_frame
	var id0: String = spells.keys()[0]
	var cost: float = run.mana_cost(id0)
	player.mana = cost * 0.5  # short of mana: all of it for half the damage
	player.cooldowns = {}
	check(player.cast(id0) and player.mana == 0.0, "a spell short of mana casts on what is left")
	var weak := player._spell(id0, 0.5)
	check(weak.weak == 0.5 and is_same(weak, player._spell(id0, 0.5)) and absf(_damage(weak) - _damage(spells[id0]) * 0.5) < 0.01,
		"weakened, it deals the share of damage, kept between casts")
	player.cooldowns = {}
	check(player.cast(id0) and player._weak[id0][1] == 1.0 / Player.RATIO_STEPS, "without mana it still casts, at the weakest")
	var rich := Spell.weakened(Spell.sanitize({"emit": {"body": {"on_hit": [{"type": "damage", "amount": 10},
		{"type": "status", "status": "slow", "power": 0.5, "duration": 1}]}}}), 0.5)
	check(rich.emit.body.on_hit.size() == 1 and rich.emit.body.on_hit[0].amount == 5.0, "the failsafe's hits only damage")
	player.stats.mana = Stats.BASE.mana
	for i in 120:
		await physics_frame
	var hp_after := 0.0
	for e in horde.foes:
		hp_after += e.hp
	check(hp_after < hp_before, "base spells damage enemies")
	horde.clear()
	for s in get_nodes_in_group("shots"):  # shots fly until they leave the map
		s.queue_free()
	await process_frame  # gone before the mage stands up again: they stand on its body (horde.gd fallen)
	# walks up, poisons the mage, leaves gunk when it dies
	var zombie := horde.spawn("rotting_zombie", RunState.enemy_stats("rotting_zombie", 1), player.position + Vector2(20, 0))
	player.hp = player.stats.hp
	player.shield = 0.0
	for i in 30:
		await physics_frame
	check(player.statuses.has("poison"), "rotting zombie poisons the mage")
	var hp := player.hp
	player.statuses.poison[1] = 5.0
	player._physics_process(1.0)
	check(player.hp < hp, "poison hurts over time")
	player.hp = 2.0
	player._physics_process(1.0)
	player.hurt(1e9, false, true)
	check(is_equal_approx(player.hp, 1.0), "poison never kills: it leaves the mage at 1 hp")
	player.setup(player.stats)
	player.afflict("poison", 2.0, 1.0)
	player.afflict("poison", 3.0, 3.0)
	player.afflict("freeze", 1.0, 2.0)
	player.afflict("freeze", 1.0, 2.0)
	check(is_equal_approx(player.statuses.poison[0], 5.0) and is_equal_approx(player.statuses.freeze[0], 2.0), "poisons and slows add up")
	player._physics_process(1.5)
	check(is_equal_approx(player.statuses.poison[0], 3.0) and is_equal_approx(player.statuses.poison[1], 1.5), "each stack wears off on its own")
	player.setup(player.stats)
	player.afflict("stun", 1.0, 1.0)
	var at := player.position
	player._steer(0.5)
	check(player.position == at, "a stunned mage does not move")
	player.statuses = {}
	player.hp = player.stats.hp
	player.hurt(1.0, true)
	await process_frame
	check(player.statuses.has("burn") and player.mage.skin.get_shader_parameter("status") == Player.STATUS_FILTERS.burn
		and player.mage.fx.burn.emitting, "fire damage burns the mage: its skin takes the burn tint, flames rise")
	player.statuses = {}
	zombie.take_damage(1e9)
	check(root.find_children("*", "Node2D", true, false).any(func(n): return n is Horde.Zone and n.fx == "poison" and n.dps > 0.0),
		"rotting zombie leaves gunk")
	check(player.hp < player.stats.hp, "enemies hurt the player")
	var mob := horde.spawn("skeleton", RunState.enemy_stats("skeleton", 1), player.position + Vector2(200, 0))  # the mage down: the horde still flocks onto its body
	player.hp = 0.0
	for i in 20:
		await physics_frame
	check(mob.position.distance_to(player.position + Vector2(200, 0)) > 20.0 and player.hp == 0.0, "monsters keep walking onto a fallen mage (around the walls), unhurt")
	horde.remove(mob)
	await _test_feel(world, horde)
	_test_gamepad(player)
	world.free()
	run.free()
	p.free()


## Damage numbers float over the hits (a critical one marked), the killing
## blow's too, none once turned off in the options.
func _test_feel(world: Node2D, horde: Horde) -> void:
	var view := View.new()
	world.add_child(view)
	var e := horde.spawn("skeleton", RunState.enemy_stats("skeleton", 1), Vector2(300, 300))
	await physics_frame
	var shown := func(text: String) -> bool:
		return view.find_children("*", "Label3D", false, false).any(func(l): return l.text == text)
	e.crit_at = Arena.clock
	e.take_damage(5.0)
	await physics_frame
	check(shown.call("5!"), "a critical hit floats its number, marked")
	e.crit_at = -1.0
	e.take_damage(e.hp - 3.0)
	await physics_frame
	check(shown.call("%d" % roundi(e.max_hp - 8.0)), "a hit floats its number")
	var before := view.find_children("*", "Label3D", false, false).size()  # by count: the last one may read "1" too (a variant's hp)
	Settings.set_value("feel", "numbers", false)
	e.take_damage(1.0)
	await physics_frame
	check(view.find_children("*", "Label3D", false, false).size() <= before, "no numbers once turned off")
	Settings.set_value("feel", "numbers", true)
	e.take_damage(1e9)
	await process_frame
	check(shown.call("2"), "the killing blow floats its number")
	view.free()


## Gamepad: right stick aims and fires, RT fires where the mage walks; the
## device in use switches on input events.
func _test_gamepad(player: Node2D) -> void:
	var b := InputEventJoypadButton.new()
	b.pressed = true
	check(Settings.track_device(b) and Settings.pad, "a gamepad button switches to gamepad")
	Input.action_press("aim_up")
	player._steer(0.0)
	check(player.aim.is_equal_approx(Vector2.UP) and player.firing.primary, "right stick aims and fires")
	Input.action_release("aim_up")
	Input.action_press("move_left")
	player._steer(0.0)
	check(player.aim.is_equal_approx(Vector2.LEFT) and not player.firing.primary, "idle stick: aims where it walks")
	Input.action_press("fire")
	player._steer(0.0)
	check(player.firing.primary, "RT fires")
	Input.action_release("fire")
	Input.action_release("move_left")
	check(Settings.track_device(InputEventKey.new()) and not Settings.pad, "a key switches back to keyboard")


## The intro film: its shots one after the other, each long enough for its
## line (voiced in both languages); the mage walks in and stops, the dead are
## all out and around it by its last word; skipping it ends it.
func _test_intro() -> void:
	var Film: GDScript = load("res://game/intro.gd")  # load: it needs the autoloads
	var film: Node = Film.new()
	root.add_child(film)
	film.set_process(false)
	var at := 0.0
	for id in film.SHOTS:
		check(is_equal_approx(film.starts[id], at) and film.ends[id] - at >= film.MIN[id], "intro: shot %s follows the last one" % id)
		for lang in ["en", "fr"]:
			check(ResourceLoader.exists("res://assets/intro/%s/%s.mp3" % [lang, id]), "intro: %s line of %s voiced" % [lang, id])
		var v: AudioStream = film._voices[id]
		check(film.ends[id] - film.starts[id] >= v.get_length() + film.VOICE_AT, "intro: line of %s heard whole" % id)
		at = film.ends[id]
	check(is_equal_approx(film.length, at) and film.length < 60.0, "intro: about a minute at most")
	var s := 0.0
	while s < film.length:
		film.at_time(s, 0.1)
		s += 0.1
	check(View.flat(film.mage.position).distance_to(film.STOP) < 1.0, "intro: the mage stops where it was going")
	var around: bool = film.dead.all(func(d): return d[0].position.y > -0.01 \
		and View.flat(d[0].position).distance_to(film.STOP) <= minf(d[1].distance_to(film.STOP), film.CLOSE + 100.0))
	check(around, "intro: the dead are out of their tombs, toward the mage")
	var ended := [false]
	film.finished.connect(func(): ended[0] = true)
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_SPACE
	film._input(key)
	await process_frame
	check(ended[0] and not is_instance_valid(film), "intro: a key skips it")
