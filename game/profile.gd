extends Node
## Autoload `Profile`: everything kept between runs, saved in user:// as JSON.
## Gold, shop (items, permanent bonuses and augments), the mage's look, achievements,
## local scores, blank scrolls and the player's spells.
## The UI reads these fields and calls the methods; logic stays here.

signal changed
signal saved  # written to disk (game/online.gd pushes it to the server)

const PATH := "user://profile.json"
const MAX_SCORES := 10
## What is saved, locally and on the server.
const FIELDS := ["gold", "blank_scrolls", "owned", "equipped", "bonuses", "look", "stats",
	"achievements", "scores", "spells", "forged", "augments", "slotted", "run"]

## Items and permanent bonuses carry Stats bonuses (see game/stats.gd).
## Names and descriptions are English, translated where shown (locale/fr.po).
const ITEMS := {
	"staff_oak": {"kind": "staff", "name": "Oak staff", "price": 0, "color": "#8d6e63", "bonus": {}},
	"staff_ember": {"kind": "staff", "name": "Ember staff", "price": 150, "color": "#ff7043", "bonus": {"damage%": 0.15}},
	"staff_willow": {"kind": "staff", "name": "Willow staff", "price": 200, "color": "#a5d6a7", "bonus": {"mana_cost%": -0.15, "mana_regen": 5.0}},
	"staff_crystal": {"kind": "staff", "name": "Crystal staff", "price": 450, "color": "#80deea", "bonus": {"damage%": 0.3, "cooldown%": -0.1}},
	"robe_novice": {"kind": "robe", "name": "Novice robe", "price": 0, "color": "#6a4cff", "bonus": {}},
	"robe_warden": {"kind": "robe", "name": "Warden robe", "price": 120, "color": "#2e7d32", "bonus": {"hp": 30.0, "armor": 0.05}},
	"robe_wind": {"kind": "robe", "name": "Wind robe", "price": 200, "color": "#b0bec5", "bonus": {"speed%": 0.12, "pickup%": 0.3}},
	"robe_archmage": {"kind": "robe", "name": "Archmage robe", "price": 500, "color": "#b71c1c", "bonus": {"hp": 60.0, "mana": 20.0, "hp_regen": 1.0}},
	"ring_none": {"kind": "ring", "name": "No ring", "price": 0, "color": "", "bonus": {}},
	"ring_copper": {"kind": "ring", "name": "Copper ring", "price": 100, "color": "#d08b4b", "bonus": {"mana_regen": 5.0}},
	"ring_gold": {"kind": "ring", "name": "Ring of fortune", "price": 250, "color": "#ffd54f", "bonus": {"gold%": 0.25}},
	"ring_ruby": {"kind": "ring", "name": "Ruby ring", "price": 300, "color": "#e53935", "bonus": {"crit": 0.1}},
	"ring_sapphire": {"kind": "ring", "name": "Sapphire ring", "price": 350, "color": "#448aff", "bonus": {"mana": 30.0, "mana_regen": 5.0}},
}

## Augments (perks): bought once and kept, a run starts with the ones put in
## the slots (slots()): "active" (the secondary spell, right click: one at
## most) or "passive": "bonus" (Stats bonuses, in bonus_list), "grimoires" (that many red and blue ones opened at
## the start, see Run.start), "skills" (the primary spell's sub-skills, Upgrades
## "spell", start at that level: the highest slotted counts, see Run.start),
## the rest played by game/player.gd (PASSIVES).
const SLOTS := 3
const RING_OF_FIRE := {"name": "Ring of fire", "element": "fire", "color": "#ff7a1f", "cooldown": 3.0,
	"emit": {"pattern": "radial", "count": 12, "body": {"shape": "bolt", "speed": 320, "size": 8, "lifetime": 0.9,
		"on_hit": [{"type": "damage", "amount": 14}, {"type": "status", "status": "burn", "power": 3, "duration": 2}]}}}
const AUGMENTS := {
	"ring_of_fire": {"name": "Ring of fire", "desc": "Fireballs burst out all around you",
		"price": 1500, "kind": "active", "spell": RING_OF_FIRE},
	"shield": {"name": "Shield", "desc": "Absorbs 40 damage, back 8 s after it breaks",
		"price": 1000, "kind": "passive"},
	"life_up": {"name": "Life up", "desc": "+25 max HP", "price": 250, "kind": "passive", "bonus": {"hp": 25.0}},
	"mana_up": {"name": "Mana up", "desc": "+50 max mana", "price": 250, "kind": "passive", "bonus": {"mana": 50.0}},
	"quick_feet": {"name": "Quick feet", "desc": "+10% move speed", "price": 250, "kind": "passive", "bonus": {"speed%": 0.1}},
	"creativity": {"name": "Creativity", "desc": "4 choices per grimoire instead of 3", "price": 300, "kind": "passive", "bonus": {"choices": 1.0}},
	"poison_ward": {"name": "Poison ward", "desc": "-10% poison damage taken", "price": 500, "kind": "passive", "bonus": {"poison%": -0.1}},
	"telekinesis": {"name": "Telekinesis", "desc": "Pick up drops from 4x farther", "price": 750, "kind": "passive", "bonus": {"pickup%": 3.0}},
	"battle_mage": {"name": "Battle mage", "desc": "-15% mana cost", "price": 1000, "kind": "passive", "bonus": {"mana_cost%": -0.15}},
	"scavenger": {"name": "Scavenger", "desc": "Mana and life orbs refill twice as much", "price": 1000, "kind": "passive", "bonus": {"orbs%": 1.0}},
	"blaze_of_glory": {"name": "Blaze of glory", "desc": "When you die, you explode and take the monsters around with you", "price": 1000, "kind": "passive"},
	"fast_caster": {"name": "Fast caster", "desc": "-10% cooldown", "price": 1500, "kind": "passive", "bonus": {"cooldown%": -0.1}},
	"potions": {"name": "Potions", "desc": "3 potions, drunk by themselves below 30% HP: +50% HP", "price": 2000, "kind": "passive"},
	"gold_rush": {"name": "Gold rush", "desc": "+50% gold", "price": 2500, "kind": "passive", "bonus": {"gold%": 0.5}},
	"head_start": {"name": "Head start", "desc": "Start with a red and a blue grimoire", "price": 2500, "kind": "passive", "grimoires": 1},
	"weird_eye": {"name": "Weird eye", "desc": "Arrows point to the grimoires and scrolls", "price": 5000, "kind": "passive"},
	"great_start": {"name": "Great start", "desc": "Start with two red and two blue grimoires", "price": 5000, "kind": "passive", "grimoires": 2},
	"lucky_drops": {"name": "Lucky drops", "desc": "Grimoires and scrolls drop twice as often", "price": 10000, "kind": "passive", "bonus": {"luck%": 1.0}},
	"initiate": {"name": "Initiate", "desc": "Your spell's own skills start at level 1", "price": 1500, "kind": "passive", "skills": 1},
	"adept": {"name": "Adept", "desc": "Your spell's own skills start at level 2", "price": 3000, "kind": "passive", "skills": 2},
	"expert": {"name": "Virtuoso", "desc": "Your spell's own skills start at level 3", "price": 6000, "kind": "passive", "skills": 3},
	"master": {"name": "Master", "desc": "Your spell's own skills start at level 4", "price": 12000, "kind": "passive", "skills": 4},
	"grand_master": {"name": "Grand master", "desc": "Your spell's own skills start at level 5", "price": 24000, "kind": "passive", "skills": 5},
	"hardcore": {"name": "Hardcore", "desc": "Deal and take double damage", "price": 10000, "kind": "passive", "bonus": {"damage%": 1.0, "armor": -1.0}},
}

## The shop's Augments tab shows one of these categories at a time (too many
## for one grid); every augment is in one.
const AUGMENT_CATS := {"Active": ["ring_of_fire"],
	"Survival": ["shield", "life_up", "quick_feet", "poison_ward", "potions", "blaze_of_glory"],
	"Magic": ["mana_up", "battle_mage", "fast_caster"],
	"Mastery": ["initiate", "adept", "expert", "master", "grand_master"],
	"Harvest": ["telekinesis", "scavenger", "gold_rush", "weird_eye", "lucky_drops"],
	"Grimoires": ["creativity", "head_start", "great_start"],
	"Challenge": ["hardcore"]}

## Permanent bonuses: level n costs price * GROWTH^n (or its own "growth").
## "slots": one more augment slot per level.
const GROWTH := 1.5
const BONUSES := {
	"vitality": {"name": "Vitality", "desc": "+10 HP", "price": 50, "max": 10, "bonus": {"hp": 10.0}},
	"power": {"name": "Power", "desc": "+5% damage", "price": 80, "max": 10, "bonus": {"damage%": 0.05}},
	"focus": {"name": "Focus", "desc": "+3 mana/s", "price": 60, "max": 5, "bonus": {"mana_regen": 3.0}},
	"swiftness": {"name": "Swiftness", "desc": "+5% speed", "price": 70, "max": 5, "bonus": {"speed%": 0.05}},
	"frugality": {"name": "Frugality", "desc": "-4% mana cost", "price": 90, "max": 5, "bonus": {"mana_cost%": -0.04}},
	"endurance": {"name": "Endurance", "desc": "-3% damage taken", "price": 90, "max": 5, "bonus": {"armor": 0.03}},
	"keen_eye": {"name": "Keen eye", "desc": "+2% critical chance", "price": 80, "max": 5, "bonus": {"crit": 0.02}},
	"attraction": {"name": "Attraction", "desc": "+15% pickup radius", "price": 40, "max": 5, "bonus": {"pickup%": 0.15}},
	"greed": {"name": "Greed", "desc": "+10% gold", "price": 60, "max": 5, "bonus": {"gold%": 0.1}},
	"wisdom": {"name": "Wisdom", "desc": "+10% XP", "price": 60, "max": 5, "bonus": {"xp%": 0.1}},
	"slots": {"name": "Feeling perky", "desc": "+1 augment slot", "price": 2500, "growth": 8.0, "max": 2, "bonus": {}},
}

## Achievements: reached when stats[stat] >= goal.
const ACHIEVEMENTS := {
	"first_blood": {"name": "First blood", "desc": "Defeat an enemy", "stat": "kills", "goal": 1},
	"hunter": {"name": "Hunter", "desc": "Defeat 100 enemies", "stat": "kills", "goal": 100},
	"slayer": {"name": "Scourge", "desc": "Defeat 1000 enemies", "stat": "kills", "goal": 1000},
	"boss": {"name": "Giant slayer", "desc": "Defeat a boss", "stat": "bosses", "goal": 1},
	"boss3": {"name": "Giant hunter", "desc": "Defeat 3 bosses", "stat": "bosses", "goal": 3},
	"boss10": {"name": "Bane of giants", "desc": "Defeat 10 bosses", "stat": "bosses", "goal": 10},
	"wave10": {"name": "Enduring", "desc": "Reach wave 10", "stat": "best_wave", "goal": 10},
	"wave20": {"name": "Unstoppable", "desc": "Reach wave 20", "stat": "best_wave", "goal": 20},
	"level10": {"name": "Scholar", "desc": "Reach level 10 in one run", "stat": "best_level", "goal": 10},
	"level20": {"name": "Archmage", "desc": "Reach level 20 in one run", "stat": "best_level", "goal": 20},
	"rich": {"name": "Wealthy", "desc": "Earn 1000 gold in total", "stat": "gold_total", "goal": 1000},
	"scribe": {"name": "Scribe", "desc": "Find 5 blank scrolls", "stat": "scrolls", "goal": 5},
	"veteran": {"name": "Veteran", "desc": "Play 10 runs", "stat": "runs", "goal": 10},
}

const COLORS := ["#3a2a99", "#6a1b9a", "#1565c0", "#00838f", "#2e7d32", "#f9a825", "#c62828", "#37474f", "#eceff1"]

var path := PATH
var gold := 0
var blank_scrolls := 0
var owned := {"staff_oak": true, "robe_novice": true, "ring_none": true}
var equipped := {"staff": "staff_oak", "robe": "robe_novice", "ring": "ring_none"}
var bonuses := {}  # id -> level
var look := {"hat": COLORS[0]}
var stats := {"kills": 0, "bosses": 0, "best_wave": 0, "best_level": 0, "gold_total": 0, "scrolls": 0, "runs": 0}
var achievements := {}  # id -> unix time reached
var scores := []  # best first: {score, wave, level, kills, time}
var spells := {}  # slot -> spell id equipped
var forged := []  # spells from the forge: {id, slot, file, spell, base}: base, the base spell it came from (base_of)
var augments := {}  # AUGMENTS id -> true, bought
var slotted := []  # AUGMENTS ids in the slots, SLOTS at most
var run := {}  # the solo run left between two waves (Run.to_dict() + map, hp, mana, potions), {} if none
var base_spells := []  # game/spells.json: {id, slot, spell}


func _init() -> void:
	for d in JSON.parse_string(FileAccess.get_file_as_string("res://game/spells.json")):
		base_spells.append({"id": d.id, "slot": d.slot, "spell": Spell.sanitize(d)})
	for slot in Spell.SLOTS:
		spells[slot] = available_spells(slot)[0].id


func _ready() -> void:
	load_profile()


# --- save --------------------------------------------------------------------

func load_profile(p := PATH) -> void:
	path = p
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if d is Dictionary:
		apply(d)


## Replaces the whole profile with `d` (a save, or the server's copy), sanitized.
func apply(d: Dictionary) -> void:
	var fresh: Node = get_script().new()
	for k in FIELDS:
		set(k, fresh.get(k))
	fresh.free()
	gold = maxi(0, int(d.get("gold", 0)))
	blank_scrolls = maxi(0, int(d.get("blank_scrolls", 0)))
	for id in _dict(d.get("owned")):
		if ITEMS.has(id):
			owned[id] = true
	for kind in _dict(d.get("equipped")):
		var id = d.equipped[kind]
		if owned.has(id) and ITEMS[id].kind == kind:
			equipped[kind] = id
	for id in _dict(d.get("bonuses")):
		if BONUSES.has(id):
			bonuses[id] = clampi(int(d.bonuses[id]), 0, BONUSES[id].max)
	for k in _dict(d.get("look")):
		if look.has(k) and Color.html_is_valid(str(d.look[k])):
			look[k] = str(d.look[k])
	for k in _dict(d.get("stats")):
		if stats.has(k):
			stats[k] = maxi(0, int(d.stats[k]))
	for id in _dict(d.get("achievements")):
		if ACHIEVEMENTS.has(id):
			achievements[id] = int(d.achievements[id])
	for s in _arr(d.get("scores")):
		if s is Dictionary:
			scores.append({"score": int(s.get("score", 0)), "wave": int(s.get("wave", 0)),
				"level": int(s.get("level", 0)), "kills": int(s.get("kills", 0)), "time": int(s.get("time", 0))})
	for f in _arr(d.get("forged")):
		if f is Dictionary and str(f.get("slot")) in Spell.SLOTS:
			var file := str(f.get("file", ""))
			var s := Spell.load_bundle(file) if file.begins_with("user://") else {}
			forged.append({"id": str(f.get("id")), "slot": f.slot, "file": file, "base": str(f.get("base", "")),
				"spell": s if not s.is_empty() else Spell.sanitize(f.get("spell"))})
	for id in _dict(d.get("augments")):
		if AUGMENTS.has(id):
			augments[id] = true
	for id in _arr(d.get("slotted")):
		if can_slot(str(id)):
			slotted.append(str(id))
	for slot in _dict(d.get("spells")):
		if slot in Spell.SLOTS and _entry(str(d.spells[slot]), slot):
			spells[slot] = str(d.spells[slot])
	run = _dict(d.get("run"))  # checked by Run.restore
	changed.emit()


func to_dict() -> Dictionary:
	var d := {"version": 1}
	for k in FIELDS:
		d[k] = get(k)
	return d


func save() -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict(), " "))
	saved.emit()


## Three-way merge of profiles (to_dict() form, then apply()): what `local` and
## `remote` each did since `base` (their last common copy; {} for a guest's
## progress), both kept. Counters add both gains, bests and purchases take
## the max or the union; a choice (equipment, look, spells, slots, the saved
## run) is local's when local changed it, else remote's.
static func merge(base: Dictionary, local: Dictionary, remote: Dictionary) -> Dictionary:
	base = norm(base)
	local = norm(local)
	remote = norm(remote)
	var m := remote.duplicate(true)
	for k in ["gold", "blank_scrolls"]:
		m[k] = maxf(0.0, float(remote.get(k, 0)) + float(local.get(k, 0)) - float(base.get(k, 0)))
	var st := _dict(remote.get("stats")).duplicate()
	var ls := _dict(local.get("stats"))
	var bs := _dict(base.get("stats"))
	for k in ls:
		var r := float(st.get(k, 0))
		st[k] = maxf(r, float(ls[k])) if k.begins_with("best_") else r + float(ls[k]) - float(bs.get(k, 0))
	m.stats = st
	for k in ["owned", "augments", "bonuses"]:
		var d := _dict(remote.get(k)).duplicate()
		var l := _dict(local.get(k))
		for id in l:
			d[id] = maxf(float(d.get(id, 0)), float(l[id])) if k == "bonuses" else l[id]
		m[k] = d
	var ach := _dict(remote.get("achievements")).duplicate()
	var la := _dict(local.get("achievements"))
	for id in la:
		ach[id] = minf(float(ach.get(id, INF)), float(la[id]))
	m.achievements = ach
	var sc := _arr(remote.get("scores")).duplicate()
	for x in _arr(local.get("scores")):
		if not x in sc:
			sc.append(x)
	sc.sort_custom(func(a, b): return float(_dict(a).get("score", 0)) > float(_dict(b).get("score", 0)))
	m.scores = sc.slice(0, MAX_SCORES)
	var fo := _arr(remote.get("forged")).duplicate()
	var ids := fo.map(func(f): return _dict(f).get("id"))
	for f in _arr(local.get("forged")):
		if not _dict(f).get("id") in ids:
			fo.append(f)
	m.forged = fo
	for k in ["equipped", "look", "spells", "slotted", "run"]:
		if local.get(k) != base.get(k):
			m[k] = local.get(k)
	return m


## `d` through JSON, as saved: numbers are floats, so copies compare equal.
static func norm(d: Dictionary) -> Dictionary:
	return _dict(JSON.parse_string(JSON.stringify(d)))


static func _dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}


static func _arr(v: Variant) -> Array:
	return v if v is Array else []


# --- stats -------------------------------------------------------------------

## Stats bonuses of the equipped items, permanent bonuses (one per level) and
## slotted augments.
func bonus_list() -> Array:
	var out := slotted.map(func(id): return AUGMENTS[id].get("bonus", {}))
	for kind in equipped:
		out.append(ITEMS[equipped[kind]].bonus)
	for id in bonuses:
		for i in bonuses[id]:
			out.append(BONUSES[id].bonus)
	return out


# --- shop --------------------------------------------------------------------

func buy_item(id: String) -> bool:
	if not ITEMS.has(id) or owned.has(id) or gold < ITEMS[id].price:
		return false
	gold -= ITEMS[id].price
	owned[id] = true
	equipped[ITEMS[id].kind] = id
	_saved()
	return true


func equip_item(id: String) -> bool:
	if not owned.has(id):
		return false
	equipped[ITEMS[id].kind] = id
	_saved()
	return true


## Price of the next level of bonus `id`, -1 when maxed.
func bonus_price(id: String) -> int:
	var lvl: int = bonuses.get(id, 0)
	return -1 if lvl >= BONUSES[id].max else int(BONUSES[id].price * pow(BONUSES[id].get("growth", GROWTH), lvl))


func buy_bonus(id: String) -> bool:
	var price := bonus_price(id) if BONUSES.has(id) else -1
	if price < 0 or gold < price:
		return false
	gold -= price
	bonuses[id] = bonuses.get(id, 0) + 1
	_saved()
	return true


func buy_augment(id: String) -> bool:
	if not AUGMENTS.has(id) or augments.has(id) or gold < AUGMENTS[id].price:
		return false
	gold -= AUGMENTS[id].price
	augments[id] = true
	if can_slot(id):
		slotted.append(id)
	_saved()
	return true


## Augment slots: SLOTS, plus the "slots" bonus.
func slots() -> int:
	return SLOTS + bonuses.get("slots", 0)


## Owned, not slotted, a slot free, and no second active.
func can_slot(id: String) -> bool:
	return augments.has(id) and id not in slotted and slotted.size() < slots() \
		and not (AUGMENTS[id].kind == "active" and slotted.any(func(s): return AUGMENTS[s].kind == "active"))


## Puts augment `id` in a slot, or takes it out.
func toggle_augment(id: String) -> bool:
	if id in slotted:
		slotted.erase(id)
	elif can_slot(id):
		slotted.append(id)
	else:
		return false
	_saved()
	return true


## The slotted augments, what the next run starts with.
func slotted_augments() -> Array:
	return slotted.map(func(id): return AUGMENTS[id].merged({"id": id}))


func set_look(key: String, color: String) -> void:
	if look.has(key) and Color.html_is_valid(color):
		look[key] = color
		_saved()


func _saved() -> void:
	save()
	changed.emit()


# --- spells ------------------------------------------------------------------

## Spells the player can equip in `slot`: base spells, then forged.
func available_spells(slot: String) -> Array:
	return (base_spells + forged).filter(func(e): return e.slot == slot)


## The spells equipped in the slots, as entries: the only ones the forge improves.
func equipped_entries() -> Array:
	return Spell.SLOTS.map(func(slot): return _entry(spells[slot], slot)).filter(func(e): return not e.is_empty())


func _entry(id: String, slot: String) -> Dictionary:
	for e in available_spells(slot):
		if e.id == id:
			return e
	return {}


func equip_spell(slot: String, id: String) -> bool:
	if _entry(id, slot).is_empty():
		return false
	spells[slot] = id
	_saved()
	return true


## The base spell (game/spells.json id) entry `e` comes from, for its
## sub-skills (Run.base): itself, the one a forged spell was improved from, or
## for a spell forged before that was kept, the first base spell of its element.
func base_of(e: Dictionary) -> String:
	if base_spells.any(func(b): return b.id == e.get("id")):
		return e.id
	if e.get("base", "") != "":
		return e.base
	for b in base_spells:
		if b.slot == e.get("slot") and b.spell.get("element") == e.get("spell", {}).get("element"):
			return b.id
	return ""


## slot -> spell, what the next run starts with.
func equipped_spells() -> Dictionary:
	var out := {}
	for slot in Spell.SLOTS:
		out[slot] = _entry(spells[slot], slot).spell
	return out


## A spell written by the forge (bundle saved at `file`): kept, and equipped
## in `slot` for the next run.
## `base`: the base spell it came from (base_of the improved one).
func add_forged(spell: Dictionary, file: String, slot := "primary", base := "") -> String:
	var id := file.get_file().get_basename()  # unique: see next_bundle_path
	forged.append({"id": id, "slot": slot, "file": file, "spell": spell, "base": base})
	spells[slot] = id
	_saved()
	return id


## Where the next forged bundle is saved. Its name is the spell's id, unique
## across the account's characters (the server keeps bundles per account).
func next_bundle_path() -> String:
	DirAccess.make_dir_recursive_absolute("user://spells")
	return "user://spells/forged_%d.spell" % int(Time.get_unix_time_from_system() * 1000)


# --- end of run --------------------------------------------------------------

## Permadeath: the run is over, its gold and scrolls are kept. Updates stats,
## scores and achievements, saves. Returns the achievement ids just reached.
func record_run(r: Dictionary) -> Array:
	gold += r.gold
	blank_scrolls += r.scrolls
	stats.runs += 1
	stats.kills += r.kills
	stats.bosses += r.bosses
	stats.gold_total += r.gold
	stats.scrolls += r.scrolls
	stats.best_wave = maxi(stats.best_wave, r.wave)
	stats.best_level = maxi(stats.best_level, r.level)
	scores.append({"score": r.score, "wave": r.wave, "level": r.level, "kills": r.kills,
		"time": int(Time.get_unix_time_from_system())})
	scores.sort_custom(func(a, b): return a.score > b.score)
	scores = scores.slice(0, MAX_SCORES)
	var reached := []
	for id in ACHIEVEMENTS:
		if not achievements.has(id) and stats[ACHIEVEMENTS[id].stat] >= ACHIEVEMENTS[id].goal:
			achievements[id] = int(Time.get_unix_time_from_system())
			reached.append(id)
	_saved()
	return reached
