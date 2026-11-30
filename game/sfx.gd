class_name Sfx
extends Node
## Game sounds other than the spells (see SpellSound): short sounds
## synthesized at startup from the RECIPES below, and recordings (RECORDED,
## assets/sfx/<name>_<n>.ogg, CREDITS.md), on the SFX or UI bus; and the music
## (assets/music/<track>.ogg, CREDITS.md) on the Music bus, mixed with the
## fight (intensity): quiet when nothing is near, full in a horde, a boss's
## own track while one lives. World sounds are 3D (world_player): heard from
## the local mage, the ear of the View, turned like its camera.
## Autoload (SfxPlayer): the static calls do nothing without it (tests).
## Coop: every peer plays the sounds of the events it gets (RPCs, synced hp).

const RunState := preload("res://game/run.gd")
const RATE := 22050
## name -> wave, frequencies (slid between, or played as notes if "notes"),
## length (s), noise mix, sparkle (random high chimes per second), echo
## (repeats of a resonant tail), volume (dB), bus. Magic flavour: glassy
## bells, sparkles and echoes; enemy hits and hurts stay short and dry.
## Spells cast at -8 dB: the swarm (hits, pickups) stays well under them; enemy shots
## (cast from up to a screen away, faded by the distance) just under.
const RECIPES := {
	"hit": {"wave": "bell", "f": [880, 620], "len": 0.06, "noise": 0.3, "db": -22.0},
	"die": {"wave": "bell", "f": [700, 180], "len": 0.25, "noise": 0.2, "sparkle": 30.0, "echo": 1, "db": -16.0},
	# Deaths by family (DEATHS): a crack and rattling bones, a burst of flesh slapping down in chunks, a fading wail, a squeal.
	"die_bones": {"wave": "noise", "f": [1], "len": 0.35, "lp": 0.8, "clicks": 40.0, "db": -14.0},
	"die_flesh": {"wave": "saw", "f": [180, 55, 30], "len": 0.5, "noise": 0.7, "lp": 0.07, "wobble": 14.0, "chunks": 22.0, "db": -8.0},
	"die_ghost": {"wave": "sine", "f": [700, 1100, 250], "len": 0.7, "noise": 0.2, "lp": 0.6, "wobble": 7.0, "echo": 2, "db": -16.0},
	"die_imp": {"wave": "saw", "f": [900, 1500, 300], "len": 0.22, "noise": 0.15, "db": -18.0},
	"shot": {"wave": "bell", "f": [1100, 380], "len": 0.18, "noise": 0.2, "sparkle": 30.0, "db": -12.0},  # heard from afar (ranged enemies)
	"boss": {"wave": "saw", "f": [55, 85, 50], "len": 1.6, "noise": 0.3, "sparkle": 6.0, "echo": 2, "db": -6.0},
	"boss_die": {"wave": "bell", "f": [300, 40], "len": 1.4, "noise": 0.35, "sparkle": 25.0, "echo": 3, "db": -4.0},
	"blast": {"wave": "saw", "f": [110, 35], "len": 0.45, "noise": 0.75, "echo": 1, "db": -10.0},
	"boom": {"wave": "saw", "f": [70, 45, 18], "len": 1.8, "noise": 0.8, "echo": 3, "db": -2.0},
	"hurt": {"wave": "saw", "f": [240, 110], "len": 0.2, "noise": 0.3, "db": -10.0},
	"death": {"wave": "bell", "f": [440, 55], "len": 1.0, "noise": 0.15, "echo": 3, "db": -6.0},
	"gold": {"wave": "bell", "f": [1319, 1976], "notes": true, "len": 0.16, "echo": 1, "db": -20.0},
	"mana": {"wave": "bell", "f": [880, 1175, 1568], "notes": true, "len": 0.25, "sparkle": 15.0, "echo": 1, "db": -16.0},
	"life": {"wave": "bell", "f": [523, 659, 784], "notes": true, "len": 0.35, "echo": 2, "db": -14.0},
	"quad": {"wave": "saw", "f": [220, 330, 440, 660], "notes": true, "len": 0.6, "sparkle": 20.0, "echo": 2, "db": -10.0},
	"scroll": {"wave": "bell", "f": [523, 659, 784, 1047, 1319], "notes": true, "len": 0.6, "sparkle": 20.0, "echo": 3, "db": -10.0},
	"level_up": {"wave": "bell", "f": [392, 523, 659, 784, 1047, 1568], "notes": true, "len": 0.7, "sparkle": 25.0, "echo": 3, "db": -12.0},
	"wave": {"wave": "bell", "f": [110, 104], "len": 1.2, "sparkle": 4.0, "echo": 2, "db": -8.0},
	"game_over": {"wave": "bell", "f": [392, 330, 262, 196], "notes": true, "len": 1.6, "echo": 3, "db": -6.0},
	# The bosses' and the casters' attacks: a laser's charge and burn, a poison pool's splash, a fire pool's
	# roar and crackle, something clawing out of the ground, a shadow's whoosh; an imp's chitter (VOICES).
	"laser": {"wave": "saw", "f": [70, 150, 120], "len": 1.8, "noise": 0.3, "lp": 0.4, "wobble": 30.0, "db": -12.0},
	"splat": {"wave": "saw", "f": [150, 45], "len": 0.45, "noise": 0.75, "lp": 0.1, "chunks": 14.0, "db": -12.0},
	"flames": {"wave": "noise", "f": [1], "len": 0.8, "lp": 0.25, "clicks": 25.0, "echo": 1, "db": -12.0},
	"summon": {"wave": "sine", "f": [90, 40], "len": 1.0, "noise": 0.5, "lp": 0.05, "wobble": 6.0, "echo": 2, "db": -10.0},
	"vanish": {"wave": "sine", "f": [500, 120], "len": 0.5, "noise": 0.7, "lp": 0.2, "echo": 1, "db": -12.0},
	"imp": {"wave": "saw", "f": [1300, 1900, 900], "len": 0.2, "noise": 0.1, "wobble": 25.0, "db": -22.0},
	# The castle's bell from its keep (Ambience): a big bronze toll, its partials dying one after the other.
	"bell": {"wave": "toll", "f": [196], "len": 6.0, "noise": 0.03, "echo": 3, "db": -8.0, "steady": true},
	"click": {"wave": "bell", "f": [1400, 1250], "len": 0.05, "echo": 1, "db": -18.0, "bus": "UI"},
	"hover": {"wave": "sine", "f": [2400, 2600], "len": 0.03, "db": -28.0, "bus": "UI"},
}
## kind -> its death sound (the others, mages: "die").
const DEATHS := {
	"skeleton": "die_bones", "skeletal_warrior": "die_bones", "skeletal_knight": "die_bones", "burning_skeleton": "die_bones",
	"archer": "die_bones", "marksman": "die_bones", "putrid_archer": "die_bones", "burning_archer": "die_bones",
	"zombie": "die_flesh", "rotting_zombie": "die_flesh", "wraith": "die_ghost", "imp": "die_imp", "hell_imp": "die_imp",
}
const ECHO_DELAY := 0.11  # s between repeats of the tail
const ECHO_FEEDBACK := 0.4
const GAP := 0.04  # s: the same sound twice closer than this plays once (boss rings, swarms), deaths aside
const MUSIC_DB := -6.0
## s: a track fades in from silence over its first seconds, out to silence over
## its last ones, then the next starts; a track cut short fades out over the new one.
const MUSIC_FADE := 10.0
## assets/music: a run starts on one (the host's pick), then shuffles through the others.
const TRACKS := ["crypt", "ancient_evil", "catacombs", "apocalypse", "witch_lair", "dark_shrine", "dark_forest"]
## Played while a boss lives (crossfaded in over BOSS_FADE s), then back to TRACKS.
const BOSS_TRACKS := ["apocalypse", "ancient_evil"]
const BOSS_FADE := 3.0
## Sounds placed in the world (Sfx.play's `at`, spells) are cut this far (px)
## from the local mage, who hears them (View's ear).
const HEARING := 900.0
const HEIGHT := 1.0  # m: world sounds play this high (a body's chest)
const UNIT := 4.0  # m: a world sound this close plays at its own volume, then fades as 1/distance
## The fight's intensity: this many enemies within HEARING make a full fight
## (a boss alone does); the music goes from MUSIC_CALM_DB to MUSIC_DB with it.
const HORDE := 40
const MUSIC_CALM_DB := -14.0
const RISE := 0.5  # intensity per s it rises; it falls slower (FALL), the music lingers after a fight
const FALL := 0.06
## Recordings (assets/sfx/<name>_<n>.ogg): name -> [variants, volume dB];
## Sfx.play picks a variant at random. Sounds of the world: play them `at` a place.
const RECORDED := {
	"crow": [3, -14.0], "creak": [2, -18.0],
	"zombie": [4, -14.0], "ghost": [5, -16.0], "bones": [2, -12.0], "roar": [2, -4.0],
}
## kind -> the voice it groans now and then (Enemy, voice); bosses roar.
const VOICES := {
	"skeleton": "bones", "skeletal_warrior": "bones", "skeletal_knight": "bones", "burning_skeleton": "bones",
	"archer": "bones", "marksman": "bones", "putrid_archer": "bones", "burning_archer": "bones",
	"zombie": "zombie", "rotting_zombie": "zombie", "wraith": "ghost", "imp": "imp", "hell_imp": "imp",
}
const VOICE_GAP := 0.4  # s between two voices of the whole crowd (bosses' roars aside)
const MIN_SPEED := 0.5  # the sound follows the level-up slow motion down to this (lower turns to rumble)

static var speed := 1.0  # every sound's pitch_scale factor (works with the web's sample playback)
static var intensity := 0.0  # the fight around the local mage, eased: 0 calm .. 1 a horde or a boss (tension)

static var _node: Sfx
var _players := {}  # name -> AudioStreamPlayer
var _last := {}  # name -> msec of the last play
var _music: AudioStreamPlayer  # the one playing; _music_out the one fading out
var _music_out: AudioStreamPlayer
var _track := ""  # the one playing
var _boss := false  # a boss lives: its music plays
var _recorded := {}  # name -> its variants' streams (RECORDED)
var _sense := 0.0  # s until the next look at the fight
var _voiced := 0  # msec of the last voice
var _tick := 0  # usec of the last frame: the music's own clock (the web's sample playback gives no position)


func _enter_tree() -> void:
	if DisplayServer.get_name() == "headless":
		return  # nobody listens, and streams playing at quit leak (coop tests)
	_node = self
	process_mode = PROCESS_MODE_ALWAYS  # menus and level-ups pause the game, not the sound
	for n in RECIPES:
		var r: Dictionary = RECIPES[n]
		var p := AudioStreamPlayer.new()
		p.stream = stream(n)
		p.volume_db = r.db
		p.bus = r.get("bus", "SFX")
		p.max_polyphony = 4
		p.add_to_group("sfx")
		add_child(p)
		_players[n] = p
	for n in RECORDED:
		_recorded[n] = range(1, RECORDED[n][0] + 1).map(func(i): return load("res://assets/sfx/%s_%d.ogg" % [n, i]))
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		m.add_to_group("sfx")
		# The stream ran out before its clock (_process) faded it out: the next one.
		m.finished.connect(func(): if m == _music and _track != "": music(_next_track()))
		add_child(m)
		_music_out = _music
		_music = m
	# Every button of the UI, whoever builds it, once: a button moved to
	# another parent (remove_child, add_child) enters the tree again.
	get_tree().node_added.connect(func(n):
		if n is BaseButton and not n.has_meta("sfx"):
			n.set_meta("sfx", true)
			n.pressed.connect(play.bind("click"))
			n.mouse_entered.connect(func(): if not n.disabled: play("hover")))


## Every sound (group "sfx") slows down with the game time; world sounds
## following a 2D node (group "sfx_follow", world_player) keep up with it; the
## music follows the fight.
func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var dt := (now - _tick) / 1e6 if _tick else 0.0  # real time: the game's delta slows down with it
	_tick = now
	for p: Node3D in get_tree().get_nodes_in_group("sfx_follow"):
		p.position = View.at(p.get_parent().global_position, HEIGHT)
	_sense -= dt
	if _sense <= 0.0:
		_sense = 0.5
		_feel_fight()
	var goal := tension(_near, _boss)
	intensity = move_toward(intensity, goal, dt * (RISE if goal > intensity else FALL))
	for m: AudioStreamPlayer in [_music, _music_out]:
		if not m or not m.playing:  # none headless, or held (pause_music)
			continue
		var pos: float = m.get_meta("pos") + dt * m.pitch_scale
		var end: float = m.get_meta("end")
		m.set_meta("pos", pos)
		if pos < end:
			m.volume_db = MUSIC_DB + lerpf(MUSIC_CALM_DB, 0.0, intensity) + linear_to_db(maxf(music_gain(pos, end, m.get_meta("fade")), 0.001))
			continue
		m.stop()  # faded out (stop() does not emit finished)
		if m == _music and _track != "":
			music(_next_track())
	var s := maxf(Engine.time_scale, MIN_SPEED)
	if s == speed:
		return
	speed = s
	for p in get_tree().get_nodes_in_group("sfx"):
		p.pitch_scale = p.get_meta("pitch", 1.0) * s


func _exit_tree() -> void:
	_node = null


var _near := 0  # enemies within HEARING of the local mage, at the last look


## How many enemies are near the local mage, and whether a boss lives: a boss
## coming in brings its music (BOSS_TRACKS), its fall the calm one back.
func _feel_fight() -> void:
	var ear := View.flat(View.world.ear.global_position) if View.world else Vector2.INF
	var boss := false
	_near = 0
	for e in get_tree().get_nodes_in_group("enemies"):
		boss = boss or RunState.is_boss(e.kind)
		_near += int(e.global_position.distance_to(ear) < HEARING)
	if boss == _boss:
		return
	_boss = boss
	if _track != "":
		music(_next_track(), BOSS_FADE)


## The fight's intensity (0 .. 1) with `near` enemies around and a boss or not.
static func tension(near: int, boss: bool) -> float:
	return 1.0 if boss else clampf(float(near) / HORDE, 0.0, 1.0)


## A track to play next: a boss's while one lives, else a calm one, never the same twice.
func _next_track() -> String:
	var pool: Array = BOSS_TRACKS if _boss else TRACKS
	return pool.filter(func(t): return t != _track).pick_random()


## `kind`'s voice (VOICES; a boss's roar) at `at`, unless the crowd just spoke.
static func voice(kind: String, at: Vector2) -> void:
	var boss := RunState.is_boss(kind)
	if not _node or not (boss or kind in VOICES):
		return
	var now := Time.get_ticks_msec()
	if not boss and now - _node._voiced < VOICE_GAP * 1000.0:
		return
	_node._voiced = now
	play("roar" if boss else VOICES[kind], at)


## A recording looping (assets/sfx/<sound>_1.ogg): wind, fire (Ambience).
const LOOPS := ["wind", "fire"]


static func loop(sound: String) -> AudioStreamOggVorbis:
	var s: AudioStreamOggVorbis = load("res://assets/sfx/%s_1.ogg" % sound)
	s.loop = true
	return s


## A 3D player for a sound in the world (put it at View.at(px, HEIGHT), or in
## group "sfx_follow" under a 2D node it then follows): heard from the local
## mage, panned, fainter (1/distance past UNIT) and duller with the distance,
## cut past HEARING.
static func world_player(stream: AudioStream, db: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = db
	p.bus = "SFX"
	p.unit_size = UNIT
	p.max_db = 0.0
	p.max_distance = HEARING * View.PX
	p.pitch_scale = speed
	p.add_to_group("sfx")
	return p


## `at`: a world position, the sound is panned and fades with the distance
## to the local mage (world_player); null: heard as is (UI, waves, the mage's
## own hurt). `db`: louder or quieter than its own volume.
static func play(sound: String, at: Variant = null, db := 0.0) -> void:
	if not _node:
		return
	var now := Time.get_ticks_msec()
	# Deaths ("die*") always play, a horde falling at once is meant to stack them.
	if not sound.begins_with("die") and now - _node._last.get(sound, -100000) < GAP * 1000.0:
		return
	_node._last[sound] = now
	var p: AudioStreamPlayer = _node._players.get(sound)
	var stream: AudioStream = p.stream if p else _node._recorded[sound].pick_random()
	var vol: float = (p.volume_db if p else RECORDED[sound][1]) + db
	if at is Vector2:
		var p3 := world_player(stream, vol)
		p3.position = View.at(at, HEIGHT)  # the autoload is a plain Node: local is global
		p3.set_meta("pitch", randf_range(0.94, 1.06))
		p3.pitch_scale = p3.get_meta("pitch") * speed
		p3.finished.connect(p3.queue_free)
		_node.add_child(p3)
		p3.play()
		return
	if not p:  # a recording heard as is: a player of its own
		p = AudioStreamPlayer.new()
		p.stream = stream
		p.bus = "SFX"
		p.add_to_group("sfx")
		p.finished.connect(p.queue_free)
		_node.add_child(p)
	p.volume_db = vol
	p.set_meta("pitch", randf_range(0.94, 1.06) if p.bus == "SFX" and not RECIPES.get(sound, {}).get("steady") else 1.0)
	p.pitch_scale = p.get_meta("pitch") * speed
	p.play()


## Plays `track` to its end, then another of TRACKS at random, each fading
## in and out (over `fade` s); "" (or a track that is not there) fades the music out.
static func music(track: String, fade := MUSIC_FADE) -> void:
	if not _node:
		return
	var path := "res://assets/music/%s.ogg" % track
	if track == "" or not ResourceLoader.exists(path):
		_node._track = ""
		_node._fade_out(_node._music)
		return
	if track == _node._track and _node._music.playing:
		return
	_node._track = track
	for p in [_node._music, _node._music_out]:
		p.set_meta("held", false)  # a held track is not resumed over the new one
	var m := _node._music_out
	_node._music_out = _node._music
	_node._music = m
	_node._music_out.set_meta("fade", minf(fade, _node._music_out.get_meta("fade", fade)))
	_node._fade_out(_node._music_out)
	m.stream = load(path)
	m.set_meta("fade", fade)
	m.set_meta("pos", 0.0)
	m.set_meta("end", m.stream.get_length())
	m.volume_db = MUSIC_DB + linear_to_db(0.001)
	m.play()


## The music's volume (0 to 1) `pos` s into a track that ends at `end` s:
## rising over the first `fade` s, falling over the last ones.
static func music_gain(pos: float, end: float, fade := MUSIC_FADE) -> float:
	return clampf(minf(pos, end - pos) / fade, 0.0, 1.0)


## Ends `m` sooner: from its volume now down to silence over its fade at most.
func _fade_out(m: AudioStreamPlayer) -> void:
	if m.playing:
		var pos: float = m.get_meta("pos")
		var end: float = m.get_meta("end")
		var fade: float = m.get_meta("fade")
		m.set_meta("end", pos + fade * music_gain(pos, end, fade))


## Holds the music where it is (pause menu), or lets it go on. Stopped and
## replayed from its clock, not stream_paused: the web's sample playback
## resumes a paused track further on (by the time spent paused before, the
## slow motion), so it ended at full volume and the next one cut in.
static func pause_music(paused: bool) -> void:
	if not _node:
		return
	for m: AudioStreamPlayer in [_node._music, _node._music_out]:
		if paused and m.playing:
			m.set_meta("held", true)
			m.stop()  # stop() does not emit finished
		elif not paused and m.get_meta("held", false):
			m.set_meta("held", false)
			m.play(m.get_meta("pos"))


static func stream(sound: String) -> AudioStreamWAV:
	var r: Dictionary = RECIPES[sound]
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	var pcm := PackedByteArray()
	var s := synth(r)
	pcm.resize(s.size() * 2)
	for i in s.size():
		pcm.encode_s16(i * 2, int(clampf(s[i], -1.0, 1.0) * 32767.0))
	wav.data = pcm
	return wav


## sfxr-like: one oscillator sliding through (or stepping over) the
## frequencies, some noise, a fast attack and a decay.
static func synth(r: Dictionary) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(r)
	var f: Array = r.f
	var notes: bool = r.get("notes", false)
	var noise_mix: float = 1.0 if r.wave == "noise" else r.get("noise", 0.0)
	var length: float = r.len
	var n := int(RATE * length)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp := 0.0
	var cut: float = r.get("lp", 0.3)
	var wobble: float = r.get("wobble", 0.0)
	for i in n:
		var t := float(i) / RATE
		var k := t / length
		var hz: float
		var env := pow(1.0 - k, 2.0)
		if notes:  # each note restarts its own small decay
			var x: float = k * f.size()
			hz = f[mini(int(x), f.size() - 1)]
			env = (1.0 - k) * (1.0 - 0.6 * fmod(x, 1.0))
		else:  # piecewise linear slide
			var x: float = k * (f.size() - 1)
			var j := mini(int(x), maxi(f.size() - 2, 0))
			hz = lerpf(f[j], f[mini(j + 1, f.size() - 1)], x - j)
		phase += TAU * hz / RATE
		var s := 0.0
		match r.wave:
			"sine": s = sin(phase)
			"square": s = signf(sin(phase)) * 0.5
			"saw": s = fmod(phase / TAU, 1.0) * 1.2 - 0.6
			"bell": s = sin(phase) * 0.6 + sin(phase * 2.76) * 0.25 + sin(phase * 5.4) * 0.15 * (1.0 - k)
			"toll":  # a church bell's partials: hum, prime, minor third, fifth, nominal and above, the high ones dying first
				var d := 1.0 - k
				s = sin(phase * 0.5) * 0.3 + sin(phase) * 0.25 + sin(phase * 1.19) * 0.2 * d + sin(phase * 1.5) * 0.12 * d * d \
					+ sin(phase * 2.0) * 0.25 * pow(d, 3.0) + sin(phase * 2.52) * 0.1 * pow(d, 5.0) + sin(phase * 3.01) * 0.08 * pow(d, 8.0)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * cut  # darker noise
		s = s * (1.0 - noise_mix) + lp * 1.5 * noise_mix
		if wobble:  # gurgles, wails
			s *= 0.6 + 0.4 * sin(TAU * wobble * t)
		out[i] = s * minf(1.0, t / 0.005) * env
	# Sparkle: short high chimes scattered over the sound.
	for g in int(r.get("sparkle", 0.0) * length):
		var at := rng.randi_range(0, n - 1)
		var hz := rng.randf_range(2500.0, 5000.0)
		var amp := rng.randf_range(0.1, 0.25) * (1.0 - float(at) / n)
		for i in mini(int(RATE * 0.04), n - at):
			out[at + i] += sin(TAU * hz * i / RATE) * amp * (1.0 - i / (RATE * 0.04))
	# Clicks: dry knocks of bright noise ringing briefly (bones clattering down).
	for g in int(r.get("clicks", 0.0) * length):
		var at := rng.randi_range(0, n - 1)
		var hz := rng.randf_range(1200.0, 3200.0)
		var amp := rng.randf_range(0.3, 0.7) * (1.0 - 0.7 * float(at) / n)
		var m := int(RATE * 0.015)
		for i in mini(m, n - at):
			var d := 1.0 - float(i) / m
			out[at + i] += (sin(TAU * hz * i / RATE) * 0.6 + rng.randf_range(-0.4, 0.4)) * amp * d * d
	# Chunks: short dull thuds, a falling tone thick with dark noise (bits of flesh slapping down).
	for g in int(r.get("chunks", 0.0) * length):
		var at := rng.randi_range(0, n - 1)
		var hz := rng.randf_range(90.0, 220.0)
		var amp := rng.randf_range(0.3, 0.6) * (1.0 - 0.8 * float(at) / n)
		var m := int(RATE * rng.randf_range(0.03, 0.06))
		var ph := 0.0
		var dark := 0.0
		for i in mini(m, n - at):
			var d := 1.0 - float(i) / m
			ph += TAU * hz * (0.5 + 0.5 * d) / RATE  # the pitch sags as it fades: a slap, not a drop
			dark += (rng.randf_range(-1.0, 1.0) - dark) * 0.2
			out[at + i] += (sin(ph) * 0.6 + dark * 1.2) * amp * d * d
	# Echo: the sound repeats fainter, a resonant tail.
	var repeats: int = r.get("echo", 0)
	if repeats:
		var d := int(RATE * ECHO_DELAY)
		out.resize(n + d * repeats)
		for i in range(d, n + d * repeats):  # forwards: echoes of echoes
			out[i] += out[i - d] * ECHO_FEEDBACK
	var peak := 0.0
	for x in out:
		peak = maxf(peak, absf(x))
	if peak > 0.9:
		for i in out.size():
			out[i] *= 0.9 / peak
	return out
