class_name Staging
extends CanvasLayer
## The game's big moments put on stage, on every peer (each one sees it as it
## happens there): a boss's entrance (Staging.boss: the camera turns to it
## while it climbs out of the ground under a quake, the world slowed, its name
## in large), a special wave's (Staging.wave: its name, a shorter quake and
## slowdown) and a boss's fall (BossDeath: the camera on it, slowed at the big
## blast, "Vanquished!"). The player never loses the controls: time slows, it
## never stops (coop shares the clock: every peer slows at once, the same way).

const FONT: FontFile = preload("res://assets/fonts/UncialAntiqua-Regular.ttf")  # ui/theme.gd's "Header"
const GOLD := Color("#ffc94a")  # ui/theme.gd's
const INK := Color("#05080f")  # its OUTLINE
const RISE := 1.0  # s of game time a boss takes to climb out of the ground
const SLOW := 0.3  # the world's speed while a boss comes in
const LOOK := 0.5  # s (real) the camera takes to turn to it, and as much back
const HOLD := 1.6  # s (real) the camera stays on it
const QUAKE := 0.4  # m of camera shake while it climbs out (calibration knob)
const WAVE_SLOW := 0.55  # a special wave: lighter, shorter
const WAVE_QUAKE := 0.25
const WAVES := {"elite": ["Elite wave!", "#ff7043"], "zombies": ["Zombie wave!", "#9ccc65"],
	"horde": ["Skeleton horde!", "#e0dccb"], "swarm": ["Swarm!", "#ba68c8"]}
const DIRT := [Color(0.42, 0.33, 0.24, 1.0), Color(0.2, 0.16, 0.12, 0.0)]

static var _time: Tween  # the slowdown under way, if any

var _boss: Horde.Foe  # coming in: quaking while it climbs out


## A boss `e` (Horde.Foe) comes in: it climbs out of the ground slowly, the
## earth bursting around it under a quake, the camera turned to it and the
## world slowed, its name in large. Its music comes on its own (Sfx).
## `parent`: the world (main.gd).
static func boss(e: Horde.Foe, parent: Node) -> void:
	e.body.rise = RISE
	e.windup = RISE  # it walks once out (host)
	var s := Staging.new()
	s._boss = e
	parent.add_child(s)
	s._title(tr_of(e.data.name), tr_of("Wave %d") % parent.get_node("/root/Run").wave, Color(e.data.get("color", "#ffc94a")), HOLD)
	var r: float = e.radius * View.PX
	MonsterFx.burst(parent, View.at(e.position, 0.1), 40, 1.6, r, r * 4.0, DIRT, r * 0.18, 9.0, 50.0)
	var crack := MonsterFx.ground_glow(r * 1.8, Color(e.data.get("color", "#ffc94a")), 2.5)
	crack.position = View.at(e.position, 0.05)
	s.add_child(crack)
	crack.create_tween().tween_property(crack, "scale", Vector3.ZERO, RISE * 2.5).set_ease(Tween.EASE_IN)
	Arena.flash(e.position, e.radius * 6.0, 1.5, Color(e.data.get("color", "#ffc94a")))
	Sfx.play("blast", e.position)
	View.turn_to(e.position, LOOK, HOLD)
	slow(SLOW, LOOK + HOLD, LOOK)


## A special wave (Run.WAVE_TYPES) starts: its name, a shorter quake and slowdown.
static func wave(type: String, parent: Node) -> void:
	if not WAVES.has(type):
		return
	var s := Staging.new()
	parent.add_child(s)
	s._title(tr_of(WAVES[type][0]), "", Color(WAVES[type][1]), 1.2)
	View.quake(WAVE_QUAKE)
	slow(WAVE_SLOW, 0.5, 0.6)


## A boss's fall (BossDeath): the camera on it, its name and "Vanquished!".
static func fall(name: String, at: Vector2, parent: Node, agony: float) -> void:
	var s := Staging.new()
	parent.add_child(s)
	s._title(tr_of(name), tr_of("Vanquished!"), GOLD, agony + 1.5)
	View.turn_to(at, LOOK, agony + 1.0)


static func tr_of(text: String) -> String:
	return TranslationServer.translate(text)


## The world slows to `scale` over a moment, stays `hold` s (real), eases
## back over `back` s. Left alone when time already runs otherwise (the
## level-up's crawl, a test's speed); ui.gd's own slowdowns call release().
static func slow(scale: float, hold: float, back: float) -> void:
	if Engine.time_scale != 1.0 and not (_time and _time.is_valid()):
		return
	release()
	var tree := Engine.get_main_loop() as SceneTree
	_time = tree.create_tween().set_ignore_time_scale()
	_time.tween_property(Engine, "time_scale", scale, 0.2).set_ease(Tween.EASE_OUT)
	_time.tween_interval(hold)
	_time.tween_property(Engine, "time_scale", 1.0, back).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


## Stops the slowdown where it is (ui.gd takes the clock: a level-up, a menu).
static func release() -> void:
	if _time and _time.is_valid():
		_time.kill()
	_time = null


func _process(_delta: float) -> void:
	if is_instance_valid(_boss) and _boss.body.age < RISE:
		View.quake(QUAKE * (1.0 - _boss.body.age / RISE))


## A name in large in the upper middle, a line under it: it punches in, stays
## `hold` s (real), fades out; then this node goes.
func _title(text: String, sub: String, color: Color, hold: float) -> void:
	layer = 9  # over the HUD, under the menus (ui.gd, 10)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.anchor_top = 0.16
	box.anchor_bottom = 0.42
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var big := _label(text, 84, color.lerp(Color.WHITE, 0.15))
	big.add_theme_color_override("font_shadow_color", INK)
	big.add_theme_constant_override("shadow_offset_x", 4)
	big.add_theme_constant_override("shadow_offset_y", 4)
	big.add_theme_color_override("font_outline_color", INK)
	big.add_theme_constant_override("outline_size", 10)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(big)
	var line := ColorRect.new()  # a stroke under the name, drawn out from the middle
	line.color = Color(color, 0.85)
	line.custom_minimum_size = Vector2(520, 3)
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(line)
	if sub:
		var small := _label(sub, 30, GOLD.lightened(0.3))
		small.add_theme_color_override("font_outline_color", INK)
		small.add_theme_constant_override("outline_size", 8)
		small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(small)
	box.modulate.a = 0.0
	var tw := create_tween().set_ignore_time_scale().set_parallel()
	tw.tween_property(box, "modulate:a", 1.0, 0.25)
	tw.tween_property(line, "scale:x", 1.0, 0.5).from(0.0).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	line.pivot_offset = line.custom_minimum_size / 2.0
	tw.tween_method(func(f: float): big.add_theme_font_size_override("font_size", int(f)), 120.0, 84.0, 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)  # punches in
	tw.chain().tween_interval(hold)
	tw.chain().tween_property(box, "modulate:a", 0.0, 0.6)
	tw.chain().tween_callback(queue_free)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
