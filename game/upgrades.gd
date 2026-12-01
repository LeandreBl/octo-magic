class_name Upgrades
## Grimoire skills, with levels: each pick raises the skill one level (shown
## Skill I, II, III..., no numeral for a single-level skill), up to its "max"; a maxed skill is no longer offered.
## Every skill is a Stats bonus on the mage (Run.levels, see game/stats.gd):
## "step" of "stat" per level ("pct": a percentage, step 10 = +10 %). "desc"
## formats the per-level value. "kind": the grimoire that offers it, "hero"
## (red, named in Ancient Greek) or "spell" (blue, named in Latin). One entry
## per skill (tasks #309 to #320, names #622).
## "spell": a sub-skill, an augment of that base spell (game/spells.json id),
## offered only when the run's primary spell is it (Run.base). Its stat is
## read by the engine only, never part of the spell format: the forge cannot
## write it on a spell (tasks #369 and on).
## "augment": a skill of that Profile.AUGMENTS id, offered only when it is
## slotted (Run.augments): the shield, the ring of fire... (task #585).
## "icon": its icon when it has none of its own ("up_" + id).
## "chance": a rare skill, in a grimoire's draw only this often (Epipnoia:
## ~5 % of the red grimoires instead of ~30 %, task #614; Meditatio 5 % a draw,
## task #620).

const LIST := {
	"toughness": {"name": "Ischys", "desc": "+%d max HP", "step": 25, "max": 4, "kind": "hero", "stat": "hp"},
	"thrift": {"name": "Parsimonia", "desc": "-%d%% mana cost", "step": -15, "max": 11, "kind": "spell", "stat": "mana_cost%", "pct": true},
	"inspiration": {"name": "Epipnoia", "desc": "+%d choice per grimoire", "step": 1, "max": 1, "kind": "hero", "stat": "choices", "chance": 0.15},
	"haste": {"name": "Tachos", "desc": "+%d%% cast rate", "step": 10, "max": 9, "kind": "hero", "stat": "cast_rate%", "pct": true},
	"fireproof": {"name": "Pyrophylaxis", "desc": "+%d%% fire resistance", "step": -10, "max": 9, "kind": "hero", "stat": "fire%", "pct": true},
	"flow": {"name": "Rhoe", "desc": "+%d%% mana regeneration", "step": 35, "max": 9, "kind": "hero", "stat": "mana_regen%", "pct": true},
	"precision": {"name": "Akribeia", "desc": "+%d%% critical chance", "step": 20, "max": 5, "kind": "hero", "stat": "crit", "pct": true},
	"reservoir": {"name": "Angeion", "desc": "+%d max mana", "step": 50, "max": 4, "kind": "hero", "stat": "mana"},
	"channeling": {"name": "Meditatio", "desc": "+%d%% mana regen standing still", "step": 300, "max": 1, "kind": "spell", "stat": "still_regen%", "pct": true, "chance": 0.05},
	"antidote": {"name": "Antidoton", "desc": "+%d%% poison resistance", "step": -10, "max": 9, "kind": "hero", "stat": "poison%", "pct": true},
	"fleetness": {"name": "Okytes", "desc": "+%d%% move speed", "step": 10, "max": 8, "kind": "hero", "stat": "speed%", "pct": true},
	"magnetism": {"name": "Helxis", "desc": "+%d%% pickup radius", "step": 30, "max": 5, "kind": "hero", "stat": "pickup%", "pct": true},
	"damage": {"name": "Potentia", "desc": "+%d%% damage", "step": 25, "max": 9, "kind": "spell", "stat": "potency%", "pct": true},
	"harden": {"name": "Rigor", "desc": "Flatus Gelidus freezes its targets %d%% of the time", "step": 3, "max": 5, "kind": "spell", "stat": "harden", "pct": true, "spell": "frost_jet"},
	"potent_missiles": {"name": "Vis Teli", "desc": "+%d%% Telum Magicum damage", "step": 20, "max": 5, "kind": "spell", "stat": "potency%", "pct": true, "spell": "magic_missile"},
	"more_missiles": {"name": "Plura Tela", "desc": "Telum Magicum fires +%d missile", "step": 1, "max": 5, "kind": "spell", "stat": "missiles", "spell": "magic_missile"},
	"stun": {"name": "Stupor", "desc": "Fulmen stuns its targets %d%% of the time", "step": 3, "max": 5, "kind": "spell", "stat": "stun", "pct": true, "spell": "lightning"},
	"chaining": {"name": "Catena", "desc": "Fulmen's arc jumps on to +%d enemy", "step": 1, "max": 5, "kind": "spell", "stat": "chain", "spell": "lightning"},
	"hurricane": {"name": "Procella", "desc": "Flatus Gelidus pushes enemies back (+%d force)", "step": 60, "max": 5, "kind": "spell", "stat": "gust", "spell": "frost_jet"},
	"ether_charge": {"name": "Aether", "desc": "-%d%% Fulmen mana cost", "step": -12, "max": 5, "kind": "spell", "stat": "ether%", "pct": true, "spell": "lightning"},
	"chill_wind": {"name": "Ventus Algidus", "desc": "Flatus Gelidus slows its targets by %d%%", "step": 10, "max": 5, "kind": "spell", "stat": "chill", "pct": true, "spell": "frost_jet"},
	"cone_of_ice": {"name": "Conus Glaciei", "desc": "+%d%% Flatus Gelidus cone size", "step": 15, "max": 5, "kind": "spell", "stat": "cone%", "pct": true, "spell": "frost_jet"},
	"embers": {"name": "Favillae", "desc": "Pila Ignea leaves burning embers: +%d%% of its damage a second", "step": 10, "max": 5, "kind": "spell", "stat": "embers", "pct": true, "spell": "fireball"},
	"immolation": {"name": "Immolatio", "desc": "Pila Ignea sets its targets on fire (+%d%% of its damage a second)", "step": 20, "max": 5, "kind": "spell", "stat": "immolate", "pct": true, "spell": "fireball"},
	"explode": {"name": "Displosio", "desc": "Pila Ignea explodes on hit: 30% of its damage to the enemies around", "step": 50, "max": 5, "kind": "spell", "stat": "explode", "spell": "fireball"},
	"aegis": {"name": "Aigis", "desc": "+%d%% shield HP", "step": 25, "max": 5, "kind": "hero", "stat": "shield%", "pct": true, "augment": "shield", "icon": "shield"},
	"renewal": {"name": "Ananeosis", "desc": "The shield comes back %d%% sooner", "step": -12, "max": 5, "kind": "hero", "stat": "shield_wait%", "pct": true, "augment": "shield", "icon": "up_cooldown"},
	"ring_might": {"name": "Vis Anuli", "desc": "+%d%% Ring of fire damage", "step": 25, "max": 5, "kind": "spell", "stat": "might%", "pct": true, "augment": "ring_of_fire", "icon": "up_damage"},
	"ring_volley": {"name": "Plures Flammae", "desc": "The Ring of fire throws +%d fireballs", "step": 2, "max": 5, "kind": "spell", "stat": "volley", "augment": "ring_of_fire", "icon": "up_more_missiles"},
	"more_potions": {"name": "Lekythoi", "desc": "Potions: +%d", "step": 1, "max": 3, "kind": "hero", "stat": "potions", "augment": "potions", "icon": "up_toughness"},
	"glory": {"name": "Kleos", "desc": "+%d%% Blaze of glory damage", "step": 40, "max": 5, "kind": "hero", "stat": "blaze%", "pct": true, "augment": "blaze_of_glory", "icon": "up_explode"},
}
const KINDS := ["hero", "spell"]
## Each level of a skill that raises the damage dealt makes the spells it
## strengthens this much dearer: + SURCHARGE x level of the base cost.
## A sub-skill (but Aether, which lightens it) or Potentia: the primary's
## ("ether", added across skills: 7 levels = +56 %); a ring of fire skill: the
## secondary's ("ether_secondary"); Akribeia (crits) and Tachos (cast
## rate): every spell's ("mana_cost%").
const SURCHARGE := 0.08
const SURCHARGE_DESC := "+%d%% mana cost of the spell"
const SURCHARGE_ALL_DESC := "+%d%% mana cost of the spells"
const ROMAN := [[10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]]


## `n` in roman numerals (the skill levels, 1 to 39).
static func roman(n: int) -> String:
	var out := ""
	for r in ROMAN:
		while n >= r[0]:
			out += r[1]
			n -= r[0]
	return out


## Skill `u`'s name at `level`, translated: "Tachos III"; a single-level skill
## has no numeral.
static func title(u: Dictionary, level: int) -> String:
	var name := TranslationServer.translate(u.name)
	return name if u.max == 1 else "%s %s" % [name, roman(level)]


## Skill `u`'s text: its value over `level` levels (1: what one level gives),
## translated; none in a text without %d (an internal value: Displosio's blast px).
static func describe(u: Dictionary, level := 1) -> String:
	var text := TranslationServer.translate(u.desc)
	text = text % abs(u.step * level) if "%d" in text else text  # the sign is in the text
	var stat := _surcharge(u)
	if stat:
		text += "\n" + TranslationServer.translate(SURCHARGE_ALL_DESC if stat == "mana_cost%" else SURCHARGE_DESC) % roundi(SURCHARGE * 100 * level)
	return text


## Skill `u` at `level` as a Stats bonus; a damage skill also raises its spells' cost.
static func bonus(u: Dictionary, level: int) -> Dictionary:
	var b := {u.stat: u.step * level * (0.01 if u.get("pct") else 1.0)}
	var stat := _surcharge(u)
	if stat:
		b[stat] = SURCHARGE * level
	return b


## The cost stat skill `u` raises (SURCHARGE), "" for none.
static func _surcharge(u: Dictionary) -> String:
	if u.stat in ["crit", "cast_rate%"]:
		return "mana_cost%"
	if u.get("augment") == "ring_of_fire":
		return "ether_secondary"
	if (u.has("spell") or u.stat == "potency%") and u.stat != "ether%":
		return "ether"
	return ""


## Up to `n` distinct {id, level} offers (level: the one it would reach) among
## the skills of `list` of `kind` (KINDS, "" for both) below their max at
## `levels` (id -> level taken); a sub-skill only for its `base` spell, an
## augment's skill only with that augment among `augments`, a rare one only at its "chance".
static func offers(levels: Dictionary, rng: RandomNumberGenerator, kind := "", n := 3, list := LIST, base := "", augments := []) -> Array:
	var pool := list.keys().filter(func(id): return kind in ["", list[id].kind] and levels.get(id, 0) < list[id].max \
		and list[id].get("spell", base) == base and list[id].get("augment", "") in [""] + augments \
		and (not list[id].has("chance") or rng.randf() < list[id].chance))
	for i in range(pool.size() - 1, 0, -1):  # Fisher-Yates with the run's rng
		var j := rng.randi_range(0, i)
		var t = pool[i]
		pool[i] = pool[j]
		pool[j] = t
	return pool.slice(0, n).map(func(id): return {"id": id, "level": levels.get(id, 0) + 1})
