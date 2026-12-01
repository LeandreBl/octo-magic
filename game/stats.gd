class_name Stats
## The mage's stats, as data. Every source (shop items, permanent bonuses,
## perks, grimoire skills) is a bonus dict: "stat": n adds n, "stat%": p multiplies by
## (1 + p). Total = (BASE + every add) * every (1 + p), clamped to BOUNDS.
## Unknown stats are ignored. The host clamps them again (Player.clean_loadout).

const BASE := {
	"hp": 100.0,  # max HP
	"hp_regen": 0.2,  # HP per second (1 HP every 5 s)
	"mana": 100.0,  # max mana
	"mana_regen": 5.0,  # mana per second
	"mana_cost": 1.0,  # multiplier on Spell.mana_cost
	"cooldown": 1.0,  # multiplier on spell cooldowns
	"cast_rate": 1.0,  # casts per cooldown: spell cooldowns are divided by it
	"speed": 220.0,  # move speed, px/s
	"pickup": 90.0,  # drops closer than this fly to the mage, px
	"armor": 0.0,  # fraction of the damage taken that is removed (< 0: more is taken)
	"crit": 0.0,  # chance a cast deals CRIT_MULT times its damage
	"damage": 1.0,  # multiplier on spell damage
	"gold": 1.0,  # multiplier on gold picked up
	"xp": 1.0,  # multiplier on XP from kills
	"poison": 1.0,  # multiplier on poison damage taken
	"fire": 1.0,  # multiplier on fire damage taken (Player.hurt)
	"orbs": 1.0,  # multiplier on what mana and life orbs refill
	"luck": 1.0,  # multiplier on grimoire and scroll drop chances (the best mage's, on the host)
	"choices": 3.0,  # cards a grimoire offers
	"still_regen": 1.0,  # multiplier on mana_regen while the mage stands still (channels)
	"chain": 0.0,  # enemies a beam's arc jumps on to after its target (SpellBody, Catena)
	"gust": 0.0,  # knockback force a cone pushes the enemies it strikes away with (SpellBody, Procella)
	"ether": 1.0,  # multiplier on the primary spell's mana cost, on top of mana_cost (Aether lightens it, the other sub-skills raise it)
	"ether_secondary": 1.0,  # multiplier on the secondary spell's mana cost, on top of mana_cost (the ring of fire's skills raise it)
	"chill": 0.0,  # fraction of their speed a cone's targets lose (SpellBody, Ventus Algidus)
	"harden": 0.0,  # chance a cone strike freezes its target (SpellBody, Rigor)
	"missiles": 0.0,  # bodies added to each primary cast (Player.emit, Plura Tela)
	"stun": 0.0,  # chance an arc strike stuns its target (SpellBody, Stupor)
	"cone": 1.0,  # multiplier on a cone's reach and width (SpellBody, Conus Glaciei)
	"embers": 0.0,  # share of the bolt's damage a second dealt by the burning embers a cast bolt leaves (SpellBody, Favillae)
	"immolate": 0.0,  # share of the bolt's damage a second it burns its targets for (SpellBody, Immolatio)
	"potency": 1.0,  # multiplier on the primary cast's damage (Player.cast, Potentia and Vis Teli)
	"explode": 0.0,  # px: Pila Ignea's hit blast radius, its damage to the enemies around (SpellBody, Displosio)
	"shield": 1.0,  # multiplier on the shield passive's HP (Player.shield_max, Aegis)
	"shield_wait": 1.0,  # multiplier on the time a broken shield takes to come back (Player.shield_time, Renovatio)
	"might": 1.0,  # multiplier on the secondary cast's damage (Player.cast, Vis Anuli)
	"volley": 0.0,  # bodies added to each secondary cast (Player.emit, Plures Flammae)
	"potions": 0.0,  # potions added to the potions passive's (Player, Ampullae)
	"blaze": 1.0,  # multiplier on Blaze of glory's damage (Player._blaze, Gloria)
}
const BOUNDS := {
	"hp": [1.0, 1000.0], "hp_regen": [0.0, 50.0], "mana": [10.0, 1000.0],
	"mana_regen": [0.0, 200.0], "mana_cost": [0.0, 3.0], "cooldown": [0.4, 3.0], "cast_rate": [0.2, 5.0],
	"speed": [80.0, 660.0], "pickup": [30.0, 600.0], "armor": [-1.0, 0.75],
	"crit": [0.0, 1.0], "damage": [0.1, 20.0], "gold": [0.0, 6.0], "xp": [0.0, 6.0],
	"poison": [0.0, 1.0], "fire": [0.0, 1.0], "orbs": [0.0, 4.0], "luck": [0.0, 4.0],
	"choices": [3.0, 4.0], "still_regen": [1.0, 4.0], "chain": [0.0, 5.0], "gust": [0.0, 300.0], "ether": [0.2, 5.0], "ether_secondary": [1.0, 5.0], "chill": [0.0, 0.5], "harden": [0.0, 0.15], "missiles": [0.0, 5.0], "cone": [1.0, 3.0], "embers": [0.0, 0.5], "immolate": [0.0, 1.0], "stun": [0.0, 0.15], "potency": [1.0, 7.0], "explode": [0.0, 400.0],
	"shield": [1.0, 4.0], "shield_wait": [0.3, 1.0], "might": [1.0, 4.0], "volley": [0.0, 12.0], "potions": [0.0, 5.0], "blaze": [1.0, 4.0],
}
const CRIT_MULT := 2.0


## A spell's mana cost under the "mana_cost" multiplier: at least 1 (or its
## base, a channel's tick under 1), 0 only at 0 (free spells).
static func cost(base: float, mult: float) -> float:
	return maxf(base * mult, minf(base, 1.0)) if mult > 0.0 else 0.0


## The mana cost multiplier of run slot `slot` under `stats`: the
## sub-skills ("ether") only change the primary spell's, the ring of fire's
## skills ("ether_secondary") the secondary's.
static func cost_mult(stats: Dictionary, slot: String) -> float:
	return stats.mana_cost * (stats.ether if slot == "primary" else stats.ether_secondary)


static func total(bonuses: Array) -> Dictionary:
	var add := {}
	var mult := {}
	for b in bonuses:
		for k: String in b:
			var stat := k.trim_suffix("%")
			if k.ends_with("%"):
				mult[stat] = mult.get(stat, 1.0) * (1.0 + b[k])
			else:
				add[stat] = add.get(stat, 0.0) + b[k]
	var s := {}
	for k in BASE:
		s[k] = clampf((BASE[k] + add.get(k, 0.0)) * mult.get(k, 1.0), BOUNDS[k][0], BOUNDS[k][1])
	return s
