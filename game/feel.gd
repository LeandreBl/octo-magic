class_name Feel
## Game feel of the fights, look only (no gameplay): floating damage numbers,
## hit-stop on big hits, a brief slow motion (Staging.slow). Time effects play
## in solo only (coop keeps the shared clock), and never over another slowdown
## (the level-up's, a staged moment's). Numbers obey Settings.numbers().

enum {HIT, CRIT, DOT, HURT, LEVEL}  # kinds of numbers: a hit, a critical one, a burn or poison, the mage hurt; a level-up's banner

const HITSTOP_SCALE := 0.03  # time scale during a hit-stop (apart from the level-up's 0.05)
const HITSTOP_GAP := 0.25  # s (real) at least between two hit-stops: a crowd dying is no slideshow
const NUMBERS_MAX := 40  # numbers on screen at once; burns and poisons give way first
const NUMBER_LIFE := 0.8  # s a number floats
const STYLES := {  # kind -> [color, font size, outline color]
	HIT: [Color(1.0, 0.97, 0.9), 44, Color(0.12, 0.06, 0.02)],
	CRIT: [Color(1.0, 0.78, 0.15), 64, Color(0.45, 0.06, 0.0)],
	DOT: [Color(0.95, 0.75, 0.55), 32, Color(0.1, 0.05, 0.02)],
	HURT: [Color(1.0, 0.25, 0.2), 48, Color(0.15, 0.0, 0.0)],
	LEVEL: [Color(1.0, 0.85, 0.4), 80, Color(0.35, 0.15, 0.0)],
}
const FONT: FontFile = preload("res://assets/fonts/Fredoka.ttf")

static var _numbers := 0  # alive
static var _next_stop := 0  # ms (real) before which no hit-stop starts


## A damage number rising from world pixel `at`, `h` m up.
static func number(at: Vector2, amount: float, kind := HIT, h := 1.6) -> void:
	if not Settings.numbers() or amount < 0.5:
		return
	if _numbers >= NUMBERS_MAX or (kind == DOT and _numbers >= NUMBERS_MAX / 2):
		return
	_float(at, "%d" % roundi(amount) + ("!" if kind == CRIT else ""), kind, h)


## A level-up's banner rising over the mage at world pixel `at` (whatever
## the damage numbers setting).
static func banner(at: Vector2, text: String) -> void:
	_float(at, text, LEVEL, 2.6)


static func _float(at: Vector2, text: String, kind: int, h: float) -> void:
	if not View.world:
		return
	var st: Array = STYLES[kind]
	var l := Label3D.new()
	l.text = text
	l.font = FONT
	l.font_size = st[1]
	l.outline_size = 14 if kind in [CRIT, LEVEL] else 10
	l.modulate = st[0]
	l.outline_modulate = st[2]
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true  # as big at any distance
	l.pixel_size = 0.0008
	l.no_depth_test = true  # over the bodies and the walls
	l.render_priority = 10
	l.outline_render_priority = 9
	l.double_sided = false
	l.shaded = false
	l.position = View.at(at, h) + Vector3(randf_range(-0.3, 0.3), 0.0, 0.0)
	_numbers += 1
	l.tree_exited.connect(func(): _numbers -= 1)
	View.world.add_child(l)
	var tw := l.create_tween().set_parallel()
	var life := NUMBER_LIFE * (2.5 if kind == LEVEL else 1.0)
	if kind == LEVEL:
		l.position.x = View.at(at).x
	var rise := Vector3(0.0 if kind == LEVEL else randf_range(-0.4, 0.4), 1.2 if kind in [CRIT, LEVEL] else 0.9, 0.0)
	tw.tween_property(l, "position", l.position + rise, life).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if kind in [CRIT, LEVEL]:  # pops big, then settles
		l.scale = Vector3.ONE * 2.2
		tw.tween_property(l, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, life * 0.4).set_delay(life * 0.6)
	tw.tween_property(l, "outline_modulate:a", 0.0, life * 0.4).set_delay(life * 0.6)
	tw.chain().tween_callback(l.queue_free)


## Time all but stops for `time` s (real): the weight of a big hit.
static func hitstop(time: float) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if not _calm_time() or Time.get_ticks_msec() < _next_stop:
		return
	_next_stop = Time.get_ticks_msec() + int((time + HITSTOP_GAP) * 1000.0)
	Engine.time_scale = HITSTOP_SCALE
	tree.create_timer(time, true, false, true).timeout.connect(func():
		if Engine.time_scale == HITSTOP_SCALE:
			Engine.time_scale = 1.0)


## A brief slow motion (Staging.slow): to `scale`, eased back over `time` s (real).
static func slowmo(scale: float, time: float) -> void:
	if _calm_time():
		Staging.slow(scale, 0.0, time)


## Solo, time running at full speed: a time effect may play.
static func _calm_time() -> bool:
	var main: Node = View.world.get_parent() if View.world else null
	return main != null and main.has_method("solo") and main.solo() and Engine.time_scale == 1.0
