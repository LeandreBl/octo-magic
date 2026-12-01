extends Node2D
## The game scene. Game state lives in the autoloads: `Run` (the current run)
## and `Profile` (kept between runs, saved). This scene spawns waves and drops;
## every screen is in ui/ (ui/ui.gd), which follows the signals below. Runs
## play offline. Blank scrolls found in a run are kept; between runs the
## player, logged in (game/online.gd), writes words on them (one word per
## scroll, several at once) and the server's forge rewrites the main spell
## with them, cancelling meaningless words (their scrolls come back). If the
## forge does not answer, the scrolls stay for later.
##
## Coop (game/net.gd: WebRTC, game/lobby.gd): the host runs the waves, enemies
## (game/horde.gd: all of them in one node), drops and damage, the drops and
## mages spawned through a MultiplayerSpawner; each peer steers
## its mage and keeps its own Run (level-ups, spells), sent to the host as a
## loadout. Kills and drops are shared. Solo is a host alone
## (OfflineMultiplayerPeer): one code path.

const POLL_SECONDS := 3.0
const SPAWN_EVERY := 0.5  # s between two monsters of a wave: it trickles in
const SPAWN_SPAN := 25.0  # s at most for a wave to come out: a horde pours in faster
const ALIVE_MAX := 3000  # no more monsters out while this many are alive (nor while the host's horde is busy: Horde.BUSY)
const LEVEL_BLAST_RADIUS := 220.0  # px around the mage leveling up
const LEVEL_BLAST_FORCE := 900.0  # knock speed: about 270 px of slide (enemy knock decays 1500/s)
const LEVEL_BLAST_TIME := 0.6  # s of game time for the halo's front to reach LEVEL_BLAST_RADIUS
const BOSS_COINS := 30  # gold pieces a boss scatters
const GRIMOIRES_PER_WAVE := 1.0  # grimoires (red or blue) the kills of a wave drop, however many they are (x luck, bosses apart)
const BOSS_GRIMOIRES := 2  # a boss rolls that many times (so at most that many grimoires)
const BOSS_GRIMOIRE_CHANCE := 0.4  # chance per roll: 36% none, 48% one, 16% two
const SCROLL_BY := 10  # a player who never found a blank scroll gets one by this wave
const QUAD_CHANCE := 0.03  # an Archfiend's imp drops Quad Damage
const DYING := 3.5  # s (real) the horde keeps flocking onto the last mage down before the run ends
const DYING_SLOW := 0.4  # the world's speed while it does
const Pickup := preload("res://game/pickup.gd")
const Player := preload("res://game/player.gd")
const ALWAYS := SceneReplicationConfig.REPLICATION_MODE_ALWAYS
const ON_CHANGE := SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE

signal run_started  # on every peer
signal run_ended  # last_run holds the result
signal net_error(message: String)  # host lost or room closed: back to solo
signal forge_started(job: Dictionary)  # the forge took the words: a job of forge_jobs
signal forged(job: Dictionary, ok: bool)  # a forge job ended: the spell came back, or the scrolls did
signal toast(text: String)  # news for the menus (ui/ui.gd shows it top right): the forge's errors and results

var spawner: MultiplayerSpawner
var horde: Horde  # every enemy
var net: Node  # game/net.gd
var spawned := 0  # names of spawned drops
var to_spawn := []  # the current wave's kinds not out yet (host)
var _spawn_in := 0.0  # s until the next one comes out
var _spawn_every := SPAWN_EVERY  # this wave's pace
var _grimoires := 0  # host: grimoires the wave's kills still have to drop (_next_wave)
var _scroll_due := false  # host: this wave's kills owe a first-ever blank scroll (_next_wave)
var map_name := "crypt"  # the run's first music track (Sfx.TRACKS), for players dropping in
## Scrolls being written, in parallel: {id, words (scrolls used), slot (of the
## improved spell, the forged one goes there), spell (the improved one), text
## (the words written), started, progress (0..1, from the server while pending)}.
var forge_jobs: Array[Dictionary] = []
var _forge_posting := false  # words sent, not taken yet: their scrolls are not counted off
var forge_note := ""  # forge news, shown in the HUD and the forge (ui/forge.gd)
var last_run := {}  # Run.finish() + "reached" achievements
## The tutorial playing (ui/tutorial.gd), solo: a run it scripts, with no
## waves, no save, no score, and the mage cannot die.
var tutorial: Node
## Coop: a mage is choosing a skill (a grimoire's cards): the world is frozen
## for every peer until each has picked (set by the host, _freeze).
var frozen := false
var _choosing := {}  # host: peer id -> true while its cards are up


func _ready() -> void:
	randomize()
	if OS.has_feature("web"):
		# The rune gate (web/godot-shell.html) opens its portal once this first
		# frame is up: the loading screen (ui/ui.gd) shows the graveyard being built.
		(func(): JavaScriptBridge.eval("window.octoGameReady && window.octoGameReady()")).call_deferred()
	spawner = MultiplayerSpawner.new()
	spawner.name = "Spawner"  # one path on every peer (a generated name may differ)
	spawner.spawn_function = _spawn
	add_child(spawner)
	spawner.spawn_path = ^".."
	horde = Horde.new()
	horde.name = "Horde"  # one path on every peer: its RPCs
	horde.killed.connect(_on_killed)
	horde.summoned.connect(_on_summoned)
	add_child(horde)
	multiplayer.peer_connected.connect(_on_peer_joined)
	multiplayer.peer_disconnected.connect(_on_peer_left)
	multiplayer.server_disconnected.connect(_go_solo, CONNECT_DEFERRED)
	multiplayer.connection_failed.connect(_go_solo, CONNECT_DEFERRED)
	net = preload("res://game/net.gd").new()
	net.process_mode = Node.PROCESS_MODE_ALWAYS
	net.joined.connect(_on_net_joined)
	net.lost.connect(_go_solo)
	add_child(net)
	Run.level_gained.connect(send_loadout.bind(false, true))
	Run.level_gained.connect(func(): _level_blast.rpc_id(1))
	Run.level_gained.connect(func(): Sfx.play("level_up"))
	visible = false  # the 2D world only plays: it is seen in 3D (game/view.gd)
	add_child(View.new())
	_reset_world()
	var ui := preload("res://ui/ui.gd").new()
	ui.name = "UI"
	ui.main = self
	add_child(ui)


func local_player() -> Node2D:
	return get_node_or_null("P%d" % multiplayer.get_unique_id())


func solo() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer


func _process(delta: float) -> void:
	if not Run.active or not local_player():
		return
	if not multiplayer.is_server() or tutorial:
		return
	if to_spawn:
		_spawn_in = maxf(_spawn_in - delta, -0.1)  # held back by ALIVE_MAX: no burst after
		while to_spawn and _spawn_in <= 0.0 and horde.foes.size() < ALIVE_MAX and horde.tick_ms < Horde.BUSY:
			_spawn_in += _spawn_every
			_spawn_enemy(to_spawn.pop_front())
	elif horde.foes.is_empty():
		_next_wave()  # the drops stay on the floor: walk to them


# --- run (the host drives it, peers follow through RPCs) ----------------------

func start_run() -> void:
	if multiplayer.is_server():
		_run_started.rpc(Sfx.TRACKS.pick_random())
		_next_wave()


## Solo: the run saved between two waves (Profile.run, in the cloud with the
## character) goes on at the wave it was left on.
func resume_run() -> void:
	var saved: Dictionary = Profile.run
	if solo() and str(saved.get("map")) in Sfx.TRACKS:
		_run_started(saved.map, saved)
		_next_wave()
	else:
		Profile.run = {}
		start_run()


## Solo, pause menu: the run stays saved as it was at the start of this wave.
func quit_run() -> void:
	tutorial = null
	Run.finish()
	leave()


## The tutorial `t` (ui/tutorial.gd) starts: a solo run of its own, on the
## profile's main spell and the ring of fire as the secondary.
func start_tutorial(t: Node) -> void:
	if not solo():
		leave_game()
	tutorial = t
	_run_started(Sfx.TRACKS.pick_random())


## Every peer starts its own Run (progression, spells) on the host's map;
## `saved`: a Profile.run to go on with (solo).
@rpc("authority", "call_local", "reliable")
func _run_started(map: String, saved := {}) -> void:
	map_name = map
	_scroll_due = false  # a run lost before its wave dropped it
	Sfx.music(map)
	horde.clear()
	for n in get_children():
		if n is Node2D and not n.is_in_group("players") and not (n is Arena):
			n.free()
	if saved.is_empty() or not Run.restore(saved):
		saved = {}
		var augments: Array = [Profile.AUGMENTS.ring_of_fire.merged({"id": "ring_of_fire"})] if tutorial else Profile.slotted_augments()
		Run.start(Profile.equipped_spells(), [] if tutorial else Profile.bonus_list(), augments,
			Profile.base_of(Profile._entry(Profile.spells.primary, "primary")))
	var p := local_player()
	if p:
		p.position = Arena.START
	ensure_map()
	frozen = false
	_choosing.clear()
	get_tree().paused = false
	send_loadout(true)
	if p and not saved.is_empty():
		p.hp = clampf(float(saved.get("hp", p.hp)), 1.0, p.stats.hp)
		p.mana = clampf(float(saved.get("mana", p.mana)), 0.0, p.stats.mana)
		p.potions = mini(int(saved.get("potions", p.potions)), p.potions)
	run_started.emit()


## This peer's skill cards (ui.gd's "levelup" screen) are up, or no longer:
## in coop the host freezes every peer while one of them chooses.
func set_choosing(on: bool) -> void:
	if not solo() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_choose.rpc_id(1, on)


@rpc("any_peer", "call_local", "reliable")
func _choose(on: bool) -> void:
	if not multiplayer.is_server():
		return
	var from := multiplayer.get_remote_sender_id()
	if on:
		_choosing[from if from else 1] = true
	else:
		_choosing.erase(from if from else 1)
	if frozen != not _choosing.is_empty():
		_freeze.rpc(not _choosing.is_empty())


@rpc("authority", "call_local", "reliable")
func _freeze(on: bool) -> void:
	frozen = on
	get_node("UI").apply_pause()


## This peer's spells, stats and look, to the host (see Player.clean_loadout).
## `refill`: a level-up, +100 health and mana.
func send_loadout(fresh: bool, refill := false) -> void:
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_offer_loadout.rpc_id(1, JSON.stringify({"fresh": fresh, "refill": refill, "spells": Run.spells, "passives": Run.passives,
		"stats": Run.stats, "look": Profile.look.merged({
			"robe": Profile.ITEMS[Profile.equipped.robe].color,
			"staff": Profile.ITEMS[Profile.equipped.staff].color,
			"ring": Profile.ITEMS[Profile.equipped.ring].color}, true)}))


## A player sends its loadout as JSON; the host cleans it and syncs it to all.
@rpc("any_peer", "call_local", "reliable")
func _offer_loadout(text: String) -> void:
	var from := multiplayer.get_remote_sender_id()
	var p := get_node_or_null("P%d" % (from if from else 1))
	if multiplayer.is_server() and p:
		p.loadout_json = JSON.stringify(Player.clean_loadout(JSON.parse_string(text)))


## A mage levels up: a halo of light spreads
## from the mage to LEVEL_BLAST_RADIUS, pushing each enemy away (and turning
## back each enemy shot) as its front reaches it.
@rpc("any_peer", "call_local", "reliable")
func _level_blast() -> void:
	var from := multiplayer.get_remote_sender_id()
	var p := get_node_or_null("P%d" % (from if from else 1))
	if not multiplayer.is_server() or not p:
		return
	var at: Vector2 = p.position
	var hit := {}
	_level_wave.rpc(at)
	create_tween().tween_method(func(r: float): _halo_front(at, r, hit), 0.0, LEVEL_BLAST_RADIUS, LEVEL_BLAST_TIME)


## The halo's front at `r` px from `at`: pushes the enemies it reaches (once, `hit`) and turns back the shots inside.
func _halo_front(at: Vector2, r: float, hit: Dictionary) -> void:
	for e in horde.foes:
		var to: Vector2 = e.position - at
		if not hit.has(e) and to.length() <= r:
			hit[e] = true
			e.push((to.normalized() if to else Vector2.RIGHT) * LEVEL_BLAST_FORCE)
	for s in get_tree().get_nodes_in_group("shots"):
		var away: Vector2 = s.position - at
		if away.length() <= r and s.velocity.dot(away) < 0.0:
			s.velocity = away.normalized() * maxf(s.velocity.length(), LEVEL_BLAST_FORCE * 0.5)


## The level-up halo seen on every peer: a golden shockwave of light on the
## ground growing from the mage to LEVEL_BLAST_RADIUS with the push front,
## motes of gold rising off it (SpellVfx.halo). Game time: in solo it crawls
## with the world under the level-up cards.
@rpc("authority", "call_local", "reliable")
func _level_wave(at: Vector2) -> void:
	Arena.flash(at, LEVEL_BLAST_RADIUS * 1.3, LEVEL_BLAST_TIME * 1.6, Color(0.8, 0.65, 0.3))
	SpellVfx.halo(self, at, LEVEL_BLAST_RADIUS, LEVEL_BLAST_TIME)
	Feel.banner(at, tr("Level %d") % Run.level)
	View.quake(0.4)


## The wave's monsters come out one by one (_process), the first at once.
## Solo, the run is saved first (Profile.run): quit, it goes on from this wave.
func _next_wave() -> void:
	var p := local_player()
	if solo() and p:
		Profile.run = Run.to_dict().merged({"map": map_name, "hp": p.hp, "mana": p.mana, "potions": p.potions})
		Profile.save()
	_wave_started.rpc(Run.wave + 1)
	to_spawn = Run.wave_plan(Run.wave)
	_spawn_every = minf(SPAWN_EVERY, SPAWN_SPAN / to_spawn.size())
	_spawn_in = 0.0
	var luck: float = get_tree().get_nodes_in_group("players").reduce(func(m, p): return maxf(m, p.stats.luck), 1.0)
	_grimoires = 0 if Run.wave_type(Run.wave) == "boss" else floori(GRIMOIRES_PER_WAVE * luck + randf())  # a boss drops its own
	if Run.wave <= SCROLL_BY and randf() * (SCROLL_BY + 1 - Run.wave) < 1.0 and _never_scrolled():
		_scroll_due = true  # its wave drawn evenly among the ones left: one by wave SCROLL_BY at the latest


## Host: no blank scroll ever found (the host's profile), nor one dropped in
## this run (taken or still on the floor).
func _never_scrolled() -> bool:
	return Profile.stats.scrolls == 0 and Profile.blank_scrolls == 0 and Run.scrolls == 0 \
		and not get_children().any(func(n): return n is Pickup and n.kind == "scroll")


## One monster of the wave, at a random spot off every mage's screen. A
## window wider or taller than this one shows more (stretch aspect
## "expand"): up to 21:9 and 4:3.
func _spawn_enemy(kind: String) -> Horde.Foe:
	var box: Rect2 = View.world.seen(Vector2.ZERO, get_viewport_rect().size) if View.world else Rect2(-get_viewport_rect().size / Player.ZOOM / 2.0, get_viewport_rect().size / Player.ZOOM)
	var view := 2.0 * Vector2(maxf(-box.position.x, box.end.x), maxf(-box.position.y, box.end.y))  # the camera leans: as far as it sees on either side
	view = Vector2(maxf(view.x, view.y * 21.0 / 9.0), maxf(view.y, view.x * 3.0 / 4.0))
	var seen := Arena.views(get_tree().get_nodes_in_group("players").map(func(p): return p.position), view)
	var stats := Run.enemy_stats(kind, Run.wave)
	return spawn_enemy_at(kind, stats, Arena.spawn_point(seen, stats.radius))


## An enemy of `kind` with `stats` (Run.enemy_stats) at `pos`, on every peer.
func spawn_enemy_at(kind: String, stats: Dictionary, pos: Vector2) -> Horde.Foe:
	return horde.spawn(kind, stats, pos)


@rpc("authority", "call_local", "reliable")
func _wave_started(w: int) -> void:
	Run.wave = w
	Run.changed.emit()
	Sfx.play("boss" if Run.wave_plan(w).any(Run.is_boss) else "wave")
	Staging.wave(Run.wave_type(w), self)


## An enemy's summon: `kind` at `pos`, at the current wave's stats, but
## worth no XP (else a summoner farms levels).
func _on_summoned(kind: String, pos: Vector2, hp: float) -> void:
	if multiplayer.is_server() and horde.foes.size() < Horde.CROWD:
		var stats := Run.enemy_stats(kind, Run.wave)
		stats.xp = 0
		stats.hp *= hp
		horde.spawn.call_deferred(kind, stats, pos.clamp(Arena.RECT.position, Arena.RECT.end))


func _on_killed(e: Horde.Foe) -> void:
	var luck: float = get_tree().get_nodes_in_group("players").reduce(func(m, p): return maxf(m, p.stats.luck), 1.0)
	var loot: bool = e.data.get("loot", false)  # the Archfiend's imps
	# Bigger waves (Run.more), each kill worth less: a wave's rewards as before, on average.
	var share := 1.0 if Run.is_boss(e.kind) or loot else Run.share(Run.wave)
	_killed.rpc(e.kind, e.xp if randf() < share else 0, e.look, e.position, e.radius, e.angle, horde.row(e))
	if Run.is_boss(e.kind):  # a shower of coins around it, half its gold split among them
		var g: int = maxi(e.gold / 2, 1)
		var n := mini(g, BOSS_COINS)
		for i in n:
			drop("gold", g / n + int(i < g % n), e.position + Vector2.from_angle(randf() * TAU) * randf_range(10, e.radius + 30))
	elif randf() < (0.5 if loot else 0.25) * share:  # half the old gold drop rate
		drop("gold", e.gold, e.position + Vector2(randf_range(-8, 8), randf_range(-8, 8)))
	if randf() < (0.075 if loot else 0.02) * share:  # halved
		drop("mana", 1, e.position + Vector2(randf_range(-10, 10), -10))
	if randf() < (0.025 if loot else 0.0025) * share:  # rarer than the rest, quartered
		drop("life", 1, e.position + Vector2(randf_range(-10, 10), 10))
	if loot and randf() < QUAD_CHANCE:
		drop("quad", 1, e.position + Vector2(randf_range(-12, 12), 16))
	if Run.is_boss(e.kind):
		for i in BOSS_GRIMOIRES:
			if randf() < BOSS_GRIMOIRE_CHANCE * luck:
				drop("grimoire_" + Upgrades.KINDS.pick_random(), 1, e.position + Vector2.from_angle(TAU * i / BOSS_GRIMOIRES) * (e.radius + 20))
	else:  # the wave's foes still to kill, this one included (the dead stay in foes until the frame's end)
		var n := grimoires_now(_grimoires, to_spawn.size() + horde.foes.size() - horde._dead.size())
		_grimoires -= n
		for i in n:
			drop("grimoire_" + Upgrades.KINDS.pick_random(), 1, e.position + Vector2(randf_range(-12, 12), -16 + 14 * i))
	var due := grimoires_now(int(_scroll_due), to_spawn.size() + horde.foes.size() - horde._dead.size())
	if due or randf() < (0.005 / 3 if Run.is_boss(e.kind) else 0.00025 / 3) * luck:  # very rare: ~1 boss in 600
		_scroll_due = false
		drop("scroll", 1, e.position + Vector2(0, 14))


## Grimoires a kill drops, `left` to drop among the `remaining` foes (this one
## included): each kill draws its share, the last one drops what is left, so a
## wave drops them all, spread over it, whatever its size.
static func grimoires_now(left: int, remaining: int) -> int:
	if left <= 0:
		return 0
	if remaining <= 1:
		return left
	return int(randf() * remaining < left)


## Kills and drops are shared: every peer counts them in its own Run.
@rpc("authority", "call_local", "reliable")
func _killed(kind: String, xp: int, look: String, pos: Vector2, radius: float, angle: float, from: float) -> void:
	Run.killed(kind)
	Run.collect("xp", xp)  # XP comes from the kill itself, no crystal to pick up
	if not Run.is_boss(kind):
		Sfx.play(Sfx.DEATHS.get(kind, "die"), pos)
		var c := Horde.Corpse.new()
		c.look = look
		c.position = pos
		c.radius = radius
		c.angle = angle
		c.from = from
		add_child(c)
		return
	var fx := BossDeath.new()  # sounds its own blasts
	fx.look = kind
	fx.position = pos
	fx.radius = radius
	fx.angle = angle
	add_child(fx)


@rpc("authority", "call_local", "reliable")
func _collected(kind: String, value: int) -> void:
	Run.collect(kind, value)
	Sfx.play("scroll" if kind.begins_with("grimoire") else kind)
	if kind == "scroll":
		forge_note = tr("Blank scroll found! You can write on it at the end of the run.")


func drop(kind: String, value: int, pos: Vector2) -> void:
	if multiplayer.is_server():
		spawned += 1
		spawner.spawn.call_deferred({"kind": "pickup", "name": "D%d" % spawned, "type": kind, "value": value, "pos": pos})


## Permadeath: the run ends when every mage is down; its gold and scrolls are
## kept. Hub. First DYING s of its death in slow motion, the monsters still
## flocking onto its body (game/horde.gd).
func _on_player_died() -> void:
	var p := local_player()
	if tutorial and p:  # the tutorial: back on its feet
		p.hp = p.stats.hp
		return
	if _all_down():
		_fallen.rpc()
		get_tree().create_timer(DYING, false, false, true).timeout.connect(func():
			if _all_down():  # not a new run started meanwhile, nor a mage joined in
				_end_run.rpc())


func _all_down() -> bool:
	return Run.active and get_tree().get_nodes_in_group("players").all(func(p): return p.hp <= 0.0)


@rpc("authority", "call_local", "reliable")
func _fallen() -> void:
	Sfx.music("")
	Staging.slow(DYING_SLOW, DYING, 0.5)


@rpc("authority", "call_local", "reliable")
func _end_run() -> void:
	if not Run.active:
		return
	last_run = Run.finish()
	Staging.release()  # its fall's slow motion (_fallen)
	Engine.time_scale = 1.0
	if solo():
		Profile.run = {}  # saved by record_run
	last_run.reached = Profile.record_run(last_run)
	get_tree().paused = true
	Sfx.music("")
	Sfx.play("game_over")
	run_ended.emit()


## Abandon (pause menu): solo ends the run; in coop this mage drops out.
func abandon_run() -> void:
	if tutorial:
		tutorial.skip()
	elif solo():
		_end_run()
	else:
		leave_game()


## Back to the title screen: the world is emptied.
func leave() -> void:
	if not solo():
		leave_game()
	_reset_world()
	get_tree().paused = true


# --- coop: spawning and connections -------------------------------------------

func _spawn(d: Dictionary) -> Node:
	var n: Node2D
	var sync := MultiplayerSynchronizer.new()
	if d.kind == "player":
		n = Player.new()
		n.peer_id = d.id
		n.died.connect(_on_player_died)
		sync.replication_config = _config({"hp": ON_CHANGE, "mana": ALWAYS, "shield": ON_CHANGE, "statuses": ALWAYS, "loadout_json": ON_CHANGE}, true)
		var own := MultiplayerSynchronizer.new()  # what the owner steers
		own.replication_config = _config({"position": ALWAYS, "aim": ALWAYS, "firing": ALWAYS}, false)
		own.set_multiplayer_authority(d.id)
		own.name = "Own"  # fixed names: peers resolve sync paths by name, auto names differ per peer
		n.add_child(own)
	else:
		n = Pickup.new()
		n.kind = d.type
		n.value = d.value
		n.add_to_group("pickups")
		n.collected.connect(func(k, v): _collected.rpc(k, v))
		sync.replication_config = _config({"position": ALWAYS}, true)
	n.name = d.name
	n.position = d.pos
	sync.name = "Sync"
	n.add_child(sync)
	return n


static func _config(props: Dictionary, spawn: bool) -> SceneReplicationConfig:
	var c := SceneReplicationConfig.new()
	for p in props:
		var path := NodePath(".:" + p)
		c.add_property(path)
		c.property_set_spawn(path, spawn)
		c.property_set_replication_mode(path, props[p])
	return c


func _spawn_player(id: int) -> void:
	spawner.spawn({"kind": "player", "name": "P%d" % id, "id": id, "pos": Arena.START})


## Fresh world for a new session: the host (or solo) spawns its mage, a
## joining peer waits for the host's spawns. The map stays: it is the title
## screen's backdrop, and the next run's.
func _reset_world() -> void:
	Sfx.music("")
	horde.clear()
	for n in get_children():
		if n is Node2D and not (n is Arena):
			n.free()
	if multiplayer.is_server():
		_spawn_player(1)


## The graveyard, built once (at launch under the loading screen, ui/ui.gd;
## then the title's backdrop and every run's map), with every monster's look
## built and its shaders compiled (View.warm, View.warmed when done), not at
## its first spawn mid-wave. False: it was already there.
func ensure_map() -> bool:
	for n in get_children():
		if n is Arena:
			return false
	if not _mapping:
		_build_map()
	return true


var _mapping := false  # _build_map under way (the web's data pack downloading)


## The graveyard and the warm-up, once its data is there (View.fetch: the
## web's second pack, behind the menus; at once elsewhere).
func _build_map() -> void:
	_mapping = true
	if View.world:
		await View.world.fetch()
	add_child(Arena.new())
	if View.world:
		View.world.warm()
	_mapping = false


func _on_peer_joined(id: int) -> void:
	if multiplayer.is_server():
		_spawn_player(id)
		if Run.active:  # drop-in: the newcomer starts its run on this map
			_run_started.rpc_id(id, map_name)
			_wave_started.rpc_id(id, Run.wave)
			horde.send_roster(id)


func _on_peer_left(id: int) -> void:
	if multiplayer.is_server() and _choosing.erase(id):
		_freeze.rpc(not _choosing.is_empty())  # its cards gone with it
	var p := get_node_or_null("P%d" % id)
	if multiplayer.is_server() and p:
		p.remove_from_group("players")
		p.queue_free()
		_on_player_died()  # the leaver may have been the last one standing


## Lobby: open a room (its code shows in the lobby once the server answers),
## or join one. Returns an error message, or "".
func host_game() -> String:
	_go_solo()
	return await net.start()


func join_game(code: String) -> String:
	_go_solo()
	return await net.start(code)


## The lobby gave this game its peer id: play through WebRTC.
func _on_net_joined() -> void:
	multiplayer.multiplayer_peer = net.rtc
	_reset_world()


func leave_game() -> void:
	net.close()
	_go_solo()


## Host lost, left the room or never reached it: back to solo.
func _go_solo() -> void:
	if not multiplayer.multiplayer_peer is WebRTCMultiplayerPeer:
		return
	net.close()
	net_error.emit(net.error)
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_reset_world()
	if Run.active:
		_end_run()


# --- forge: POST the words, then poll the job until the bundle is ready -------

func can_write() -> bool:
	return Profile.blank_scrolls > 0 and not _forge_posting


## A forge request on its own HTTPRequest (the jobs poll at once); `done` gets
## request_completed's arguments. False: not sent.
func _forge_request(path: String, headers: PackedStringArray, done: Callable,
		method := HTTPClient.METHOD_GET, body := "") -> bool:
	var http := HTTPRequest.new()
	http.timeout = 30.0
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(http)
	http.request_completed.connect(func(r, c, h, d): http.queue_free(); done.call(r, c, h, d))
	if http.request(Online.server + path, headers, method, body) != OK:
		http.queue_free()
		return false
	return true


## `words`: one word per scroll, separated by spaces or commas; `entry`: the
## equipped spell to improve (Profile.equipped_entries()), the result takes its slot.
func write_scroll(words: String, entry: Dictionary) -> void:
	var word := words.strip_edges()
	if word.is_empty() or not can_write():
		return
	_forge_posting = true
	var auth := await Online.auth_headers()
	if auth.is_empty():
		_forge_posting = false
		toast.emit(tr("Log in (main menu → Account) to write the scrolls."))
		return
	var job := {"slot": entry.slot, "spell": entry.spell, "base": Profile.base_of(entry), "who": Online.character_name(), "words": 0, "text": word}
	var body := JSON.stringify({"spell": entry.spell, "words": word,
		"scrolls": Profile.blank_scrolls, "lang": TranslationServer.get_locale()})
	if not _forge_request("/api/forge", auth + PackedStringArray(["Content-Type: application/json"]),
			_on_forge_reply.bind(job), HTTPClient.METHOD_POST, body):
		_forge_posting = false
		toast.emit(tr("The scrolls cannot be written right now. Your scrolls are kept."))


func _poll(job: Dictionary) -> void:
	var auth := await Online.auth_headers()  # a forge job can outlive the ID token
	if not _forge_request("/api/forge/" + job.id, auth, _on_forge_reply.bind(job)):
		get_tree().create_timer(POLL_SECONDS, true).timeout.connect(_poll.bind(job))


func _end_job(job: Dictionary, ok: bool) -> void:
	forge_jobs.erase(job)
	forged.emit(job, ok)


func _on_forge_reply(result: int, code: int, headers: PackedStringArray, data: PackedByteArray, job: Dictionary) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and data.slice(0, 2).get_string_from_ascii() == "PK":
		var applied: int = job.words
		for h in headers:
			if h.to_lower().begins_with("x-forge-applied:"):
				applied = h.get_slice(":", 1).strip_edges().to_int()
		_on_bundle(data, job, clampi(job.words - applied, 0, job.words))
		return
	var reply: Variant = JSON.parse_string(data.get_string_from_utf8())
	reply = reply if reply is Dictionary else {}
	if not job.has("id"):
		_forge_posting = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or reply.has("error"):
		var msg: String = tr(str(reply.get("error", tr("error %d") % code if result == HTTPRequest.RESULT_SUCCESS else tr("offline"))))
		if not job.has("id"):  # words refused or forge unreachable: scrolls kept
			toast.emit(tr("The scrolls could not be written (%s). Your scrolls are kept.") % msg)
		else:
			Profile.blank_scrolls += job.words  # the scrolls were not used up
			forge_note = tr("Writing the scrolls failed (%s). Your scrolls are given back.") % msg
			toast.emit(forge_note)
			Profile.save()
			_end_job(job, false)
		return
	if not job.has("id"):
		if not reply.has("job"):
			return
		job.id = reply.job
		job.words = maxi(1, reply.get("words", [1]).size())
		job.started = Time.get_ticks_msec()
		job.lead_in = randf_range(2.0, 5.0)  # seconds of the fake first 10% (ui/forge.gd)
		forge_jobs.append(job)
		Profile.blank_scrolls -= job.words
		Profile.save()
		forge_note = tr("%d scroll(s) being written…") % job.words
		forge_started.emit(job)
	job.progress = clampf(float(reply.get("progress", job.get("progress", 0.0))), 0.0, 1.0)
	get_tree().create_timer(POLL_SECONDS, true).timeout.connect(_poll.bind(job))


## The forged spell is kept and equipped in the improved spell's slot: the run in
## progress keeps its spells, the next one starts with it.
## cancelled: words the forge found meaningless; their scrolls come back.
func _on_bundle(data: PackedByteArray, job: Dictionary, cancelled: int) -> void:
	var path := Profile.next_bundle_path()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
	var s := Spell.load_bundle(path)
	if s.is_empty():
		Profile.blank_scrolls += job.words
		Profile.save()
		forge_note = tr("The scroll is unreadable. Your scrolls are given back.")
		toast.emit(forge_note)
		_end_job(job, false)
		return
	Profile.blank_scrolls += cancelled
	Online.push_spell(Profile.add_forged(s, path, job.slot, job.base), path)
	forge_note = tr("Scroll written: %s will be your main spell in the next run.") % s.name
	if cancelled > 0:
		forge_note += " " + tr("%d word(s) cancelled (meaningless, not in a dead language or cheating), scroll(s) given back.") % cancelled
	toast.emit(forge_note)
	_end_job(job, true)
