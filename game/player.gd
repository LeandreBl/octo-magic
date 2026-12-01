extends Node2D
## The mage. Twin-stick: keyboard/mouse, gamepad, or touch (left half of the
## screen moves, right half aims and fires the main spell).
## Main spell: left click / right stick or RT / touch aim; secondary (an active
## augment): right click / Space / RB. `held` lets a touch UI fire them.
## Passive augments (PASSIVES): "shield" absorbs shield_max() damage (a hit it is up for, whole), comes back
## shield_time() seconds after it breaks; "potions": POTIONS (+ the "potions" stat) heals of POTION_HEAL,
## drunk below POTION_AT of the max HP; "blaze_of_glory": BLAZE bursts out of
## the mage as it dies (its kills count); "weird_eye": arrows to the grimoires
## and scrolls on the floor (shown for the local mage).
## Its look: game/mage3d.gd (the 3D octopus, its tentacles and effects).
## Every number of the mage comes from `stats` (game/stats.gd, from the loadout).
## Coop (see main.gd): the owner peer steers its mage (position, aim, firing
## are synced from it); the host owns the rest (hp, mana, loadout, statuses)
## and casts. Statuses from enemies (afflict): poison hurts every second (never below 1 hp),
## freeze slows; poisons and freezes stack (STACKING); stun roots; the owner reads them to steer.

signal died

const ZOOM := 4.0 / 3.0  # on the mage: an art pixel (Arena.SCALE 1.5) is 2 screen pixels, the arena (Arena.RECT) about 2.4x2.8 screens
const SIZE := 1.2  # the tentacles this much longer than their art (game/tentacle.gd); the hitbox `radius` stays
const STICK_RANGE := 80.0
const MISSILE_FAN := 12.0  # degrees between Plura Tela missiles, on a spell with no spread
const STILL_TIME := 3.0  # s without moving before the mage channels
const SHIELD_HP := 40.0  # times the "shield" stat (Aegis)
const SHIELD_WAIT := 8.0  # s, times the "shield_wait" stat (Renovatio)
const PASSIVES := ["shield", "potions", "blaze_of_glory", "weird_eye"]
const POTIONS := 3
const POTION_AT := 0.3
const POTION_HEAL := 0.5
## A status's tint on the mage's skin (rgb, a: strength), the first one it has wins:
## frozen white and pale blue, burning red, poisoned green.
const STATUS_FILTERS := {"quad": Color(0.7, 0.4, 1.0, 0.5), "freeze": Color(0.8, 0.92, 1.0, 0.3),
	"stun": Color(1.0, 0.95, 0.4, 0.45), "burn": Color(1.0, 0.12, 0.06, 0.72), "poison": Color(0.35, 0.95, 0.25, 0.55)}
## The HP gauge's liquid while frozen, burning or poisoned (hud.gd), as the skin's tint.
const HP_STATUS_COLORS := {"freeze": Color("#8fb6d8cc"), "burn": Color("#d01a0ccc"), "poison": Color("#4c7c16cc")}
const BURN_TIME := 0.6  # s: the burn look after the last fire damage
const BLAZE := {"name": "Blaze of glory", "element": "fire", "color": "#ff7a1f", "cooldown": 1.0,
	"emit": {"pattern": "radial", "count": 24, "body": {"shape": "bolt", "speed": 380, "size": 10, "lifetime": 0.9,
		"on_hit": [{"type": "damage", "amount": 80}, {"type": "status", "status": "burn", "power": 5, "duration": 2}]}}}
const RATIO_STEPS := 20.0  # a cast short of mana deals its share of damage in 1/20 steps
const LEVEL_UP_HEAL := 100.0  # health and mana a level-up gives back (capped at the max)
const Tentacle := preload("res://game/tentacle.gd")
const CAST_TIME := 0.4  # s: the staff strike and the crystal's flash, once per cast
const WEIRD_EYE := 96.0  # px: drops farther than this get an arrow
const LOW_HP := 0.25  # of its max hp: below, its life is low (slow motion, the HUD's pulsing vignette)

var run: Object  # spells and mana costs: a Loadout in game, a Run in tests
var peer_id := 1  # the owner's peer; 1 = host (or solo)
var firing := {}  # slot -> bool, from the owner
## Spells, stats and look as sanitized JSON (see clean_loadout), synced from
## the host to every peer.
var loadout_json := "":
	set(v):
		loadout_json = v
		var l: Variant = JSON.parse_string(v) if v else null
		if l is Dictionary:
			_apply(l)
var stats := Stats.total([])
var hp: float = stats.hp
var mana: float = stats.mana
var passives := []  # Profile.AUGMENTS passive ids, those of PASSIVES
var potions := 0  # left this run
var shield := 0.0  # hp left on the shield, synced for drawing
var shield_wait := 0.0  # seconds until a broken shield is back
var statuses := {}  # name -> [power, time_left], from the host
const STACKING := ["poison", "freeze"]  # their hits add up: one stack per hit, each with its own timer
var _stacks := {}  # STACKING status -> [[power, time_left], ...] (host): statuses holds their sum and the longest
var cooldowns := {}  # slot -> seconds left
var held := {}  # slot -> bool, from a touch UI
var _weak := {}  # slot -> [spell, ratio, its weakened version], see _spell
var aim := Vector2.RIGHT
var radius := 12.0
const SLOW_FLOOR := 0.2  # of its speed at most frozen stacks
const MOVE_RADIUS := 5.0  # against walls only: an octopus squeezes through narrow gaps; hits still take `radius`
var look := {"hat": "#3a2a99", "robe": "#6a4cff", "staff": "#8d6e63", "ring": ""}

var _angle := 0.0  # where the sprite heads: its move, else its aim (turned smoothly)
var _moving := false
var _still := 0.0  # s since the mage last moved: past STILL_TIME it channels (Meditatio skill)
var _cast_t := 0.0  # s left of the cast animation
var _channel_t := 0.0  # s left of the channel animation: renewed by each tick of a beam or cone
var _last_pos := Vector2.ZERO
var velocity := Vector2.ZERO  # px/s, from its synced position (smoothed)
var _heard_hp: float = stats.hp  # hosts and peers hear hurts on the synced hp
var _touch_move := {}  # finger index -> [start, current]
var _touch_aim := {}
var mage := Mage3D.new(Color(look.hat), SIZE)  # its look
var guide: Array = []  # world positions an arrow points to (the tutorial's targets)


## Full HP and mana with these stats, at the start of a run.
func setup(s: Dictionary) -> void:
	stats = s
	hp = s.hp
	statuses = {}
	_stacks = {}
	mana = s.mana
	cooldowns = {}
	shield_wait = 0.0


func _ready() -> void:
	add_to_group("players")
	add_child(mage)


## A player's loadout as it sends it (untrusted) -> a clean one: spells
## sanitized and priced here, stats clamped. "fresh": start of a run.
static func clean_loadout(raw: Variant) -> Dictionary:
	var l: Dictionary = raw if raw is Dictionary else {}
	var spells := {}
	var costs := {}
	var st: Dictionary = l.get("stats") if l.get("stats") is Dictionary else {}
	var stats := {}
	for k in Stats.BASE:
		stats[k] = _clamp(st.get(k), Stats.BASE[k], Stats.BOUNDS[k][0], Stats.BOUNDS[k][1])
	for slot in Spell.RUN_SLOTS:
		var s: Variant = l.get("spells", {}).get(slot) if l.get("spells") is Dictionary else null
		if s is Dictionary:
			spells[slot] = Spell.sanitize(s)
			costs[slot] = Stats.cost(Spell.mana_cost(spells[slot]), Stats.cost_mult(stats, slot))
	var look_in: Dictionary = l.get("look") if l.get("look") is Dictionary else {}
	var out_look := {}
	for k in ["hat", "robe", "staff", "ring"]:
		out_look[k] = Spell._color(look_in.get(k)) if look_in.get(k) else ""
	return {"spells": spells, "costs": costs, "look": out_look, "fresh": l.get("fresh") == true,
		"refill": l.get("refill") == true,
		"passives": (l.get("passives") if l.get("passives") is Array else []).filter(func(id): return id in PASSIVES),
		"stats": stats}


static func _clamp(v: Variant, default: float, lo: float, hi: float) -> float:
	return clampf(float(v), lo, hi) if v is float or v is int else default


func _apply(l: Dictionary) -> void:
	var lo := Loadout.new()
	lo.spells = l.spells
	lo.costs = l.costs
	run = lo
	for k in l.look:
		if l.look[k] or k == "ring":
			look[k] = l.look[k]
	if Color.html_is_valid(look.hat):
		mage.set_dye(Color(look.hat))
	for id in Mage3D.STAFFS:  # the look carries the staff's color: its item
		if Color.html_is_valid(look.staff) and Color(look.staff).is_equal_approx(Color(Profile.ITEMS[id].color)):
			mage.set_staff(id)
	if l.fresh:
		setup(l.stats)
	else:  # a skill: the extra health, mana, shield and potions come filled
		hp += maxf(0.0, l.stats.hp - stats.hp)
		mana += maxf(0.0, l.stats.mana - stats.mana)
		if shield > 0.0:
			shield += maxf(0.0, SHIELD_HP * (l.stats.shield - stats.get("shield", 1.0)))
		if "potions" in passives:
			potions += maxi(0, int(l.stats.potions) - int(stats.get("potions", 0.0)))
		stats = l.stats
	if l.refill:  # a level-up
		hp = minf(stats.hp, hp + LEVEL_UP_HEAL)
		mana = minf(stats.mana, mana + LEVEL_UP_HEAL)
		if is_inside_tree():
			mage.level_up()
	if l.passives != passives:  # a new run
		passives = l.passives
		shield = shield_max() if "shield" in passives else 0.0
		potions = POTIONS + int(stats.get("potions", 0.0)) if "potions" in passives else 0


class Loadout:
	var spells := {}
	var costs := {}

	func mana_cost(slot: String) -> float:
		return costs[slot]


func heal(amount: float) -> void:
	hp = minf(stats.hp, hp + amount)


## `fire`: fire damage (fire mages and archers, burning skeletons, fire pools), under the "fire" stat.
## `pierce`: through its shield and armor (a boss's doom).
func hurt(amount: float, fire := false, poison := false, pierce := false) -> void:
	if hp <= 0.0:
		return
	amount *= (1.0 if pierce else 1.0 - stats.armor) * (stats.fire if fire else 1.0)
	if shield > 0.0 and not pierce:  # a shield up takes the whole hit, whatever is left of it
		shield = maxf(0.0, shield - amount)
		amount = 0.0
		if shield <= 0.0:
			shield_wait = shield_time()
	if fire and amount > 0.0:  # burnt: only a filter (STATUS_FILTERS), fire hurts no longer
		afflict("burn", 0.0, BURN_TIME)
	if poison:  # poison never kills: it leaves the mage at 1 hp at worst
		amount = maxf(0.0, minf(amount, hp - 1.0))
	hp -= amount
	if hp > 0.0 and hp < stats.hp * POTION_AT and potions > 0:
		potions -= 1
		heal(stats.hp * POTION_HEAL)
	if hp <= 0.0:
		if "blaze_of_glory" in passives and is_inside_tree():
			_blaze.rpc()
		died.emit()


## Blaze of glory: cast by the host (its bodies hurt), drawn by the peers.
@rpc("authority", "call_local", "reliable")
func _blaze() -> void:
	var s := Spell.scale_damage(Spell.sanitize(BLAZE), stats.get("blaze", 1.0))  # Gloria
	SpellBody.cast(s.emit, global_position, aim, self, s, get_parent())


## Status `status` from an enemy for `duration` s (host): a STACKING one adds
## a stack, any other keeps the strongest and longest of the current one and this one.
func afflict(status: String, power: float, duration: float) -> void:
	if hp <= 0.0:
		return
	if status in STACKING:
		if not _stacks.has(status):
			_stacks[status] = []
		_stacks[status].append([power, duration])
		_sum(status)
		return
	var cur: Array = statuses.get(status, [0.0, 0.0])
	statuses[status] = [maxf(cur[0], power), maxf(cur[1], duration)]


## statuses[status] from its stacks: their summed power, the longest time left.
func _sum(status: String) -> void:
	var p := 0.0
	var t := 0.0
	for k in _stacks[status]:
		p += k[0]
		t = maxf(t, k[1])
	statuses[status] = [p, t]


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var half := get_viewport_rect().size.x / 2.0
		var slot := _touch_move if event.position.x < half else _touch_aim
		if event.pressed:
			slot[event.index] = [event.position, event.position]
		else:
			_touch_move.erase(event.index)
			_touch_aim.erase(event.index)
	elif event is InputEventScreenDrag:
		for slot in [_touch_move, _touch_aim]:
			if slot.has(event.index):
				slot[event.index][1] = event.position


func _stick(slot: Dictionary) -> Vector2:
	for k in slot:
		return ((slot[k][1] - slot[k][0]) / STICK_RANGE).limit_length(1.0)
	return Vector2.ZERO


func _physics_process(delta: float) -> void:
	var step := position - _last_pos  # from the synced position: the same on every peer
	_last_pos = position
	if delta > 0.0:  # smoothed over the synced jitter: what predicting enemies lead
		velocity = velocity.lerp(step / delta, minf(1.0, 8.0 * delta))
	_moving = step.length() > 0.5
	_still = 0.0 if _moving else _still + delta
	_cast_t -= delta
	_channel_t -= delta
	var heading := aim if _cast_t > 0.0 or _channel_t > 0.0 or not _moving else step  # casting: faces its aim
	_angle = lerp_angle(_angle, heading.angle(), minf(1.0, 12.0 * delta))
	var t := Arena.clock
	var near := []  # the enemies within a tentacle's reach: its obstacles
	for e in Horde.near(global_position, (Tentacle.ROOT + Tentacle.LENGTH) * SIZE):
		if e.position.distance_to(global_position) < (Tentacle.ROOT + Tentacle.LENGTH) * SIZE + e.radius:
			near.append([e.position, e.radius])
	_show()
	mage.step(global_position, _angle, delta, t, Arena.RECT, near, true)
	if hp < _heard_hp - 0.5:
		mage.hurt()
		if hp <= 0.0:
			Sfx.play("death", null if peer_id == multiplayer.get_unique_id() else global_position)
		elif peer_id == multiplayer.get_unique_id():
			Sfx.play("hurt")
		if peer_id == multiplayer.get_unique_id():
			_felt(_heard_hp - maxf(hp, 0.0))
	_heard_hp = hp
	if peer_id == multiplayer.get_unique_id() and hp > 0.0:
		_steer(delta)
	if not multiplayer.is_server() or hp <= 0.0:
		return
	for st in statuses.keys():
		statuses[st][1] -= delta
		if st == "poison":
			hurt(statuses[st][0] * delta * stats.poison, false, true)
		if _stacks.has(st):
			for k in _stacks[st]:
				k[1] -= delta
			_stacks[st] = _stacks[st].filter(func(k): return k[1] > 0.0)
			if _stacks[st]:
				_sum(st)
			else:
				_stacks.erase(st)
				statuses.erase(st)
		elif statuses[st][1] <= 0.0:
			statuses.erase(st)
	mana = minf(stats.mana, mana + stats.mana_regen * (stats.still_regen if channeling() else 1.0) * delta)
	hp = minf(stats.hp, hp + stats.hp_regen * delta)
	if shield_wait > 0.0:
		shield_wait -= delta
		if shield_wait <= 0.0 and "shield" in passives:
			shield = shield_max()
	for slot in Spell.RUN_SLOTS:
		cooldowns[slot] = cooldowns.get(slot, 0.0) - delta
		if firing.get(slot, false) and run and run.spells.has(slot):
			cast(slot)


## This peer's mage hurt by `amount`: its number, the camera jolted by the
## blow's share of its life, and a brief slow motion as it falls under LOW_HP
## (the HUD's red vignette follows its hp). Look only.
func _felt(amount: float) -> void:
	Feel.number(position, amount, Feel.HURT, 2.0)
	View.quake(clampf(0.18 + 1.5 * amount / stats.hp, 0.18, 0.5))
	if hp > 0.0 and hp < stats.hp * LOW_HP and hp + amount >= stats.hp * LOW_HP:
		Feel.slowmo(0.3, 0.9)


func _steer(delta: float) -> void:
	# Input actions (project.godot): rebindable keys, arrows, left stick (ui/settings.gd).
	var move := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	move = (move + _stick(_touch_move)).limit_length(1.0)
	if statuses.has("stun"):
		move = Vector2.ZERO
	elif statuses.has("freeze"):  # halved per stack, down to SLOW_FLOOR
		move *= maxf(SLOW_FLOOR, pow(0.5, statuses.freeze[0]))
	position = Arena.slide(position, move * stats.speed * delta + Arena.apart(self, get_tree().get_nodes_in_group("players")), MOVE_RADIUS).clamp(Arena.RECT.position, Arena.RECT.end)

	# Gamepad (any connected one): right stick aims and fires, RT fires
	# where the mage aims; with the right stick idle it aims where it walks.
	var fire := Input.is_action_pressed("fire")
	var pad_aim := Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down")
	var touch_aim := _stick(_touch_aim)
	if pad_aim != Vector2.ZERO:
		aim = pad_aim.normalized()
		fire = true
	elif touch_aim.length() > 0.2:
		aim = touch_aim.normalized()
		fire = true
	elif Settings.pad:
		if move.length() > 0.3:
			aim = move.normalized()
	elif _touch_aim.is_empty():
		# From the gem the spells leave from, so they fly through the cursor
		# (from the body they would fly parallel to it, off by the staff).
		var mouse := View.world.ground() if View.world else get_global_mouse_position()  # the ground under the cursor
		var from := gem() if mouse.distance_to(gem()) > radius else global_position
		aim = (mouse - from).normalized()
		fire = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)

	firing = {
		"primary": fire or held.get("primary", false),
		"secondary": Input.is_action_pressed("cast_secondary") or held.get("secondary", false),
	}


func cast(slot: String) -> bool:
	if cooldowns.get(slot, 0.0) > 0.0:
		return false
	# Short of mana it still casts, weakened, on what is left: that share of the
	# cost deals that share of the damage. Stepped by 5 % (at least 5 %) so a
	# channel's ticks keep one weakened body (SpellBody._channeled).
	var cost: float = run.mana_cost(slot)
	var ratio := clampf(ceilf(maxf(mana, 0.0) / cost * RATIO_STEPS) / RATIO_STEPS, 1.0 / RATIO_STEPS, 1.0)
	var s := _spell(slot, ratio)
	# Potentia and Vis Teli (Upgrades "damage", "potent_missiles"): the primary
	# cast hits harder; an engine stat, not spell data (no forged spell has it),
	# paid in mana by the skills' surcharge ("ether").
	# Vis Anuli: the secondary's (the ring of fire).
	var mult: float = (stats.get("potency", 1.0) if slot == "primary" else stats.get("might", 1.0)) if ratio >= 1.0 else 1.0
	var crit: bool = randf() < stats.crit
	if crit:
		mult *= Stats.CRIT_MULT
	if mult != 1.0:
		s = Spell.scale_damage(s, mult)
	if crit:  # its hits' numbers show it (Horde.Foe.crit_at)
		s.crit = true
	mana = maxf(0.0, mana - cost)
	cooldowns[slot] = s.cooldown * stats.cooldown / stats.cast_rate
	_animate_cast(s)
	SpellBody.cast(emit(slot, s), gem(), aim, self, s, get_parent())
	_cast_fx.rpc(slot, gem(), aim, ratio, crit)
	return true


## The emit `slot`'s spell `s` is cast with: the Plura Tela sub-skill
## (Upgrades "more_missiles") adds its "missiles" stat to the primary's bodies,
## fanned out over MISSILE_FAN degrees a body when the spell has no spread.
## Plures Flammae ("volley") adds its bodies to the secondary's the same way.
## An engine stat, not spell data: no forged spell has it, nor pays mana for it.
func emit(slot: String, s: Dictionary) -> Dictionary:
	var n := int(stats.get("missiles", 0.0) if slot == "primary" else stats.get("volley", 0.0))
	if n == 0 or s.has("weak"):  # no sub-skill on a cast short of mana
		return s.emit
	var e: Dictionary = s.emit.duplicate()
	e.count += n
	if e.spread == 0:
		e.spread = MISSILE_FAN * n
	return e


## The spell of `slot`, weakened (Spell.weakened) when ratio < 1 (cast
## short of mana). Kept
## while the slot's spell and ratio hold: a channel's ticks renew one body.
func _spell(slot: String, ratio: float) -> Dictionary:
	var s: Dictionary = run.spells[slot]
	if ratio >= 1.0:
		return s
	var w: Array = _weak.get(slot, [])
	if w.is_empty() or not is_same(w[0], s) or w[1] != ratio:
		w = [s, ratio, Spell.weakened(s, ratio)]
		_weak[slot] = w
	return w[2]


## Peers only draw the host's casts: their bodies apply no effects.
@rpc("authority", "call_remote", "unreliable_ordered")
func _cast_fx(slot: String, pos: Vector2, dir: Vector2, ratio := 1.0, crit := false) -> void:
	if run and run.spells.has(slot):
		var s := _spell(slot, ratio)
		if crit:
			s = s.merged({"crit": true})
		SpellBody.cast(emit(slot, s), pos, dir, self, s, get_parent())
		_animate_cast(s)


## A channeled spell (beam, cone) keeps the gem glowing while it ticks; any
## other flashes it once (not restarted before half way, for fast spells).
func _animate_cast(s: Dictionary) -> void:
	if s.emit.body.shape in ["beam", "cone"]:
		_channel_t = s.cooldown + 0.15
	elif _cast_t < CAST_TIME / 2.0:
		_cast_t = CAST_TIME


## The staff's crystal, in global coordinates, where it is now (the 3D
## crystal over the ground): spells leave from it.
func gem() -> Vector2:
	var c := Mage3D.crystal_at(_swing(), _channel_t > 0.0, mage.hand).rotated(Vector3.UP, View.yaw(_angle))
	return global_position + View.flat(c)


## The cast's staff strike: 1 as it starts, 0 at its end or while channeling.
func _swing() -> float:
	return maxf(_cast_t, 0.0) / CAST_TIME if _channel_t <= 0.0 else 0.0


## The shield's HP when up, under the Aegis skill.
func shield_max() -> float:
	return SHIELD_HP * stats.get("shield", 1.0)


## Seconds a broken shield takes to come back, under the Renovatio skill.
func shield_time() -> float:
	return SHIELD_WAIT * stats.get("shield_wait", 1.0)


## Standing still with the Meditatio skill: mana regen times stats.still_regen.
## A short wait so a frame without a synced position is not a stop.
func channeling() -> bool:
	return stats.still_regen > 1.0 and _still > STILL_TIME


## The 3D look's state, from the mage's: cast, statuses, shield, arrows.
func _show() -> void:
	mage.cast = _swing()
	mage.channel = _channel_t > 0.0
	mage.meditating = channeling()
	mage.statuses = statuses
	mage.dead = hp <= 0.0
	mage.shield = shield / shield_max()
	var tint := Color.TRANSPARENT
	for st in STATUS_FILTERS:
		if statuses.has(st):
			tint = STATUS_FILTERS[st]
			break
	mage.status_tint = tint
	mage.arrows.clear()
	for at in guide:
		if at.distance_to(position) > radius * 3.0:
			mage.arrows.append((at - position).normalized())
	if "weird_eye" in passives and peer_id == multiplayer.get_unique_id():
		for d in get_tree().get_nodes_in_group("pickups"):
			var to: Vector2 = d.position - position
			if (d.kind.begins_with("grimoire") or d.kind == "scroll") and to.length() > WEIRD_EYE:
				mage.arrows.append(to.normalized())
