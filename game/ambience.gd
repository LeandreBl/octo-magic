class_name Ambience
extends Node
## The graveyard's night around the local mage (one per Arena): the wind,
## gusting, louder up by the castle and sinking under a fight
## (Sfx.intensity); now and then a crow in the trees or a creak somewhere
## around (EVENTS), the castle's bell tolling from its keep, far off; the
## fire of its gateway crackling (heard near it, 3D).

const WIND_DB := -22.0  # calm, out in the middle
const FIRE_DB := -8.0
const WIND_FIGHT := 9.0  # dB it sinks at full intensity
const WIND_CASTLE := 5.0  # dB it rises right under the castle (the top edge), fading out over CASTLE_NEAR px
const CASTLE_NEAR := 900.0
const GUSTS := 3.0  # dB the gusts swell and drop
const KEEP := Vector2(771, 40) * Arena.SCALE  # world px (Map3D._castle's picture px)
const GATE := Vector2(771, 214) * Arena.SCALE
## sound -> [mean s between two, nearest and farthest px from the mage]
const EVENTS := {"crow": [11.0, 350.0, 850.0], "creak": [17.0, 250.0, 700.0]}
const BELL_EVERY := [50.0, 110.0]  # s between two tolls
const BELL_TOLLS := 3
const BELL_FAR := 2000.0  # px from the keep the bell has faded by BELL_FAR_DB
const BELL_FAR_DB := -12.0

var _wind: AudioStreamPlayer
var _t := 0.0
var _phase := randf() * 100.0  # where its gusts start
var _next := {}  # event (or "bell") -> s until it plays


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # the night heard behind the title menu too (the world paused)
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return  # nobody listens (see Sfx)
	if View.world and View.world.progress < 1.0:  # the night starts with the game ready, not under its loading
		set_process(false)
		await View.world.warmed
		set_process(true)
	_wind = AudioStreamPlayer.new()
	_wind.stream = Sfx.loop("wind")
	_wind.bus = "SFX"
	_wind.volume_db = -80.0
	add_child(_wind)
	_wind.play(randf() * _wind.stream.get_length())
	var fire := Sfx.world_player(Sfx.loop("fire"), FIRE_DB)
	fire.position = View.at(GATE, 1.5)
	fire.remove_from_group("sfx")  # a fire does not slow with the level-up
	add_child(fire)
	fire.play(randf() * fire.stream.get_length())
	for n in EVENTS:
		_next[n] = randf() * EVENTS[n][0]
	_next.bell = randf_range(8.0, 25.0)


func _process(delta: float) -> void:
	_t += delta
	var ear := View.flat(View.world.ear.global_position) if View.world else Arena.START
	var castle := clampf(1.0 - ear.y / CASTLE_NEAR, 0.0, 1.0)
	var gust := GUSTS * (0.6 * sin((_t + _phase) * 0.21) + 0.4 * sin((_t + _phase) * 0.53 + 1.3))
	var fade := clampf(_t / 3.0, 0.0, 1.0)  # in over the run's first seconds
	_wind.volume_db = WIND_DB + gust + WIND_CASTLE * castle - WIND_FIGHT * Sfx.intensity + linear_to_db(maxf(fade, 0.001))
	for n in _next:
		_next[n] -= delta
		if _next[n] > 0.0:
			continue
		if n == "bell":
			_next[n] = randf_range(BELL_EVERY[0], BELL_EVERY[1])
			_toll(ear)
			continue
		var e: Array = EVENTS[n]
		_next[n] = e[0] * randf_range(0.4, 1.6)
		if Sfx.intensity < 0.7:  # lost in a fight
			Sfx.play(n, ear + Vector2.from_angle(randf() * TAU) * randf_range(e[1], e[2]))


## The bell tolls BELL_TOLLS times, fainter the farther the mage is from the
## keep: heard across the whole graveyard, not placed (too far for HEARING).
func _toll(ear: Vector2) -> void:
	var db := BELL_FAR_DB * clampf(ear.distance_to(KEEP) / BELL_FAR, 0.0, 1.0) - 6.0 * Sfx.intensity
	for i in BELL_TOLLS:
		get_tree().create_timer(i * 2.6, false).timeout.connect(func(): Sfx.play("bell", null, db))
