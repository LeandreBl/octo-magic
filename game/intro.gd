class_name Intro
extends Node3D
## The intro: a short film played in the engine, on the real graveyard
## (the game's Arena), with the mage and the monsters' real looks, a
## narrator (assets/intro/<lang>/<id>.mp3, voiced by tools/narrate.py from
## assets/intro/lines.json) and its subtitles. Played at the first launch,
## then from the title menu (ui/ui.gd). Any key, click, button or touch skips
## it. Shots follow the lines: each lasts its line's voice plus PAD (at least
## its MIN), the camera eased from one framing to the next; `at(t)` puts
## every actor where it is at t s (shots for tests/shot_intro.gd).

signal finished

const LINES := "res://assets/intro/lines.json"
const SHOTS := ["tongues", "dead", "lich", "mage", "scroll", "rise", "lux"]
const MIN := {"tongues": 5.5, "dead": 6.5, "lich": 8.0, "mage": 6.0, "scroll": 7.0, "rise": 7.0, "lux": 7.5}
const PAD := 1.6  # s of a shot beyond its line
const VOICE_AT := 0.5  # s into a shot its line starts
const FADE := 1.0  # s of black at both ends
const DOOR := Vector2(1150, 1540)  # world px: where the mage comes in, the bottom of the main path
const STOP := Vector2(1150, 1010)  # and where it stops, before the angel
const LICH_AT := Vector2(1152, 352)  # at the top of the castle's stairs
const PEEK := Vector2(1010, 1120)  # the first one out, in front of a tomb (shot "dead")
const SCROLL_FROM := Vector2(1290, 1130)  # behind the mage, as the camera sees it
## The tombs the dead come out of (world px) and their looks (shot "rise").
const RISERS := [
	[Vector2(1415, 706), "skeleton"], [Vector2(1302, 1080), "zombie"], [Vector2(929, 1183), "skeletal_warrior_helmet"],
	[Vector2(1466, 833), "archer"], [Vector2(887, 730), "rotting_zombie"], [Vector2(1334, 676), "skeletal_knight"],
	[Vector2(1260, 615), "frost_mage"], [Vector2(781, 1015), "skeleton"], [Vector2(1408, 1246), "putrid_archer"],
	[Vector2(1040, 615), "fire_mage"], [Vector2(778, 1200), "zombie"],
]
const RISE := 1.4  # s a monster takes to climb out
const CLOSE := 150.0  # px from the mage the dead stop

const Pickup := preload("res://game/pickup.gd")
const Player := preload("res://game/player.gd")
const UITheme := preload("res://ui/theme.gd")

var main: Node  # game/main.gd
var t := 0.0  # s into the film
var length := 0.0
var camera := Camera3D.new()
var mage: Mage3D
var lich: Monster3D
var dead: Array = []  # [Monster3D, tomb, rise start (s), look]
var scroll: Node3D
var starts := {}  # shot id -> its start (s)
var ends := {}
var _lines := {}  # id -> its text, in the game's language
var _voices := {}  # id -> AudioStream
var _said := {}  # ids whose line started
var _voice := AudioStreamPlayer.new()
var _arena: Arena
var _arena_mode := Node.PROCESS_MODE_INHERIT
var _layer := CanvasLayer.new()
var _sub: Label
var _black := ColorRect.new()
var _white := ColorRect.new()
var _title: Label
var _lich_light := OmniLight3D.new()
var _done := false
var _player_mage: Node3D  # the run's mage, hidden while the film plays


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var lang := Settings.language()
	for l in JSON.parse_string(FileAccess.get_file_as_string(LINES)):
		_lines[l.id] = l.get(lang, l.en)
		var path := "res://assets/intro/%s/%s.mp3" % [lang if lang == "fr" else "en", l.id]
		_voices[l.id] = load(path) if ResourceLoader.exists(path) else null
	var at := 0.0
	for id in SHOTS:
		starts[id] = at
		var v: AudioStream = _voices[id]
		at += maxf(MIN[id], (v.get_length() if v else 0.0) + VOICE_AT + PAD)
		ends[id] = at
	length = at
	_voice.bus = "SFX"
	_voice.volume_db = 2.0
	add_child(_voice)
	if main:
		main.ensure_map()  # the graveyard, kept from the launch on
		for n in main.get_children():
			if n is Arena:
				_arena = n
				_arena_mode = n.process_mode
				n.process_mode = Node.PROCESS_MODE_ALWAYS  # the menus pause the tree: its lamps flicker on
		var p: Node2D = main.local_player()
		if p and p.get("mage"):
			_player_mage = p.mage
			_player_mage.visible = false
	camera.fov = 50.0
	camera.near = 0.1
	camera.far = 250.0
	add_child(camera)
	camera.make_current()
	mage = Mage3D.new(Color(Profile.look.hat) if Color.html_is_valid(str(Profile.look.get("hat"))) else Mage3D.CLOTH, Player.SIZE)
	add_child(mage)
	mage.set_staff(str(Profile.equipped.get("staff", "staff_oak")))
	lich = Monster3D.make("boss", 30.0)
	add_child(lich)
	_lich_light.light_color = Color(0.45, 1.0, 0.55)
	_lich_light.omni_range = 7.0
	_lich_light.light_energy = 3.0
	add_child(_lich_light)
	dead.append([Monster3D.make("skeleton", 14.0), PEEK, -1.0, "skeleton"])
	for r in RISERS:
		dead.append([Monster3D.make(r[1], 14.0), r[0], 0.0, r[1]])
	for d in dead:
		add_child(d[0])
	scroll = Pickup._build("scroll", 1)
	scroll.get_child(-1).visible = false  # its ground halo: a streak once off the ground
	add_child(scroll)
	_overlay()
	Sfx.music("ancient_evil")
	at_time(0.0)


func _overlay() -> void:
	_layer.layer = 30
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	for c: ColorRect in [_white, _black]:
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer.add_child(c)
	_white.color = Color(1, 1, 1, 0)
	_black.color = Color.BLACK
	var theme := UITheme.make()
	_title = UITheme.label("Octo Magic", "Title")
	_title.theme = theme
	_title.add_theme_font_size_override("font_size", 120)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title.offset_bottom = -300  # over the mage's hat
	_title.modulate.a = 0.0
	_layer.add_child(_title)
	_sub = UITheme.label("", "", 30, UITheme.TEXT)
	_sub.theme = theme
	_sub.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # already in the game's language
	_sub.add_theme_constant_override("outline_size", 10)
	_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_sub.offset_left = 160
	_sub.offset_right = -160
	_sub.offset_top = -150
	_sub.offset_bottom = -50
	_layer.add_child(_sub)
	var skip := UITheme.label("Press any key to skip", "Caption", 18, UITheme.TEXT_DIM)
	skip.theme = theme
	skip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	skip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	skip.offset_right = -28
	skip.offset_top = 20
	_layer.add_child(skip)


func _process(delta: float) -> void:
	if _done:
		return
	t += delta
	Arena.clock = t
	for id in SHOTS:  # the narrator, once per line
		if not _said.has(id) and t >= starts[id] + VOICE_AT and t < ends[id]:
			_said[id] = true
			if _voices[id]:
				_voice.stream = _voices[id]
				_voice.play()
	at_time(t, delta)
	if t >= length:
		finish()


func _input(e: InputEvent) -> void:
	if (e is InputEventKey or e is InputEventMouseButton or e is InputEventJoypadButton or e is InputEventScreenTouch) \
			and e.is_pressed() and not e.is_echo():
		get_viewport().set_input_as_handled()
		finish()


## Ends the film (played through, or skipped): the run's camera and mage back.
func finish() -> void:
	if _done:
		return
	_done = true
	if is_instance_valid(_arena):
		_arena.process_mode = _arena_mode
	if is_instance_valid(_player_mage):
		_player_mage.visible = true
	if View.world:
		View.world.camera.make_current()
	Sfx.music("")
	finished.emit()
	queue_free()


## Shot `id`'s progress at s: 0 at its start, 1 at its end (clamped).
func k(id: String, s: float) -> float:
	return clampf((s - starts[id]) / (ends[id] - starts[id]), 0.0, 1.0)


## The shot playing at s.
func shot(s: float) -> String:
	for id in SHOTS:
		if s < ends[id]:
			return id
	return SHOTS[-1]


## Everything as it is at s s into the film; `delta`: the frame's step (the
## tentacles' physics and the animations).
func at_time(s: float, delta := 1.0 / 60.0) -> void:
	var id := shot(s)
	var q := smoothstep(0.0, 1.0, k(id, s))
	_mage(s, delta)
	_lich(s, delta)
	_dead(s, delta)
	_scroll(s)
	var m := mage.position
	var eye: Vector3
	var look: Vector3
	match id:
		"tongues":  # down from the sky over the whole graveyard
			eye = View.at(Vector2(1152, 2500), 55.0).lerp(View.at(Vector2(1152, 1900), 22.0), q)
			look = View.at(Vector2(1152, 650)).lerp(View.at(Vector2(1152, 900)), q)
		"dead":  # low between the tombs, to the first hand out of the ground
			eye = View.at(Vector2(1090, 1300), 1.4).lerp(View.at(Vector2(1050, 1235), 0.9), q)
			look = View.at(PEEK, 0.4)
		"lich":  # up the stairs, to the castle and who waits at its gate
			eye = View.at(Vector2(1060, 1000), 2.5).lerp(View.at(Vector2(1100, 640), 3.5), q)
			look = View.at(LICH_AT, 6.0).lerp(View.at(LICH_AT, 2.0), q)
		"mage":  # it comes in up the main path, seen from in front and above
			eye = m + Vector3(3.0, 3.5, -7.0).lerp(Vector3(-1.5, 2.2, -4.5), q)
			look = m + Vector3(0, 0.8, 0)
		"scroll":  # around it, close: the scroll comes, the crystal lights
			var a := lerpf(-0.6, 0.6, q)
			eye = m + Vector3(sin(a) * 3.6, 1.6, -cos(a) * 3.6)
			look = m + Vector3(0, 0.9, 0)
		"rise":  # up and back: the dead all around it
			eye = m + Vector3(0, 4.5, 6.0).lerp(Vector3(0, 14.0, 11.0), q)
			look = m + Vector3(0, 0.6, 0)
		"lux":  # in its face, pushing in
			eye = m + Vector3(0.4, 1.3, 3.4).lerp(Vector3(0.2, 1.15, 2.4), q)
			look = m + Vector3(0, 1.0, 0)
	camera.position = eye
	camera.look_at(look)
	_screen(s)


func _mage(s: float, delta: float) -> void:
	var walk := clampf((s - starts.mage) / (ends.mage - starts.mage - 0.8), 0.0, 1.0)
	var pos := DOOR.lerp(STOP, walk)
	var heading := -PI / 2.0  # up the path
	if s >= starts.lux:
		heading = PI / 2.0  # turned to the camera, to say its word
	if s >= starts.rise:
		heading = lerp_angle(-PI / 2.0, PI / 2.0, clampf((s - starts.rise) / 2.0, 0.0, 1.0))
	mage.visible = s >= starts.mage
	mage.step(pos, heading, delta, s, Arena.RECT, [], true)
	var lit := clampf((s - lerpf(starts.scroll, ends.scroll, 0.55)) / 1.5, 0.0, 1.0)  # the scroll caught: the crystal wakes
	mage.light.light_energy = 1.0 + lit * 2.5
	var lux: float = starts.lux + VOICE_AT + 0.2
	mage.cast = clampf(1.0 - (s - lux) / 0.5, 0.0, 1.0) if s >= lux else 0.0
	mage.channel = false


func _lich(s: float, delta: float) -> void:
	var on: bool = s >= starts.lich and s < ends.lich
	lich.visible = on
	_lich_light.visible = on
	if not on:
		return
	var q := k("lich", s)
	lich.position = View.at(LICH_AT)
	lich.rotation.y = View.yaw(lerp_angle(PI / 2.0, -PI / 2.0, smoothstep(0.7, 0.95, q))) + PI  # it turns away
	lich.set_dissolve(smoothstep(0.82, 1.0, q))
	_lich_light.position = View.at(LICH_AT, 2.2)
	_lich_light.light_energy = 3.0 * (1.0 - smoothstep(0.85, 1.0, q))
	if lich.move != "idle":
		lich.play("idle")
	lich.advance(delta)


func _dead(s: float, delta: float) -> void:
	var rise: float = starts.rise
	for i in dead.size():
		var d: Array = dead[i]
		var m: Monster3D = d[0]
		var from: Vector2 = d[1]
		var begin: float
		var climb := 1.0  # of its height out
		if i == 0:  # the hand in shot "dead": half out, then the rest with the others
			begin = lerpf(starts.dead, ends.dead, 0.35)
			climb = clampf((s - begin) / 3.0, 0.0, 1.0) * 0.45 + clampf((s - rise) / RISE, 0.0, 1.0) * 0.55
		else:
			begin = rise + 0.4 + (i - 1) * 0.28
			climb = clampf((s - begin) / RISE, 0.0, 1.0)
		var out: bool = s >= begin and (s >= rise or s < ends.dead)
		var to := mage.position
		var target := View.flat(to)
		var dir := (target - from).normalized()
		if not out:  # under its tomb: drawn all along, its shaders compiled before it shows
			m.position = View.at(from, -m.height() - 0.5)
			continue
		var walked := clampf(s - maxf(begin, rise) - RISE, 0.0, 99.0) * 32.0
		var close := CLOSE + (i % 3) * 45.0  # a ring, not a heap
		var pos := from + dir * minf(walked, maxf(0.0, from.distance_to(target) - close))
		m.position = View.at(pos, -(1.0 - ease(climb, 0.5)) * m.height())
		m.rotation.y = View.yaw(dir.angle()) + PI
		var moving: bool = walked > 0.0 and pos.distance_to(target) > close + 1.0
		var want := "walk" if moving else "idle"
		if m.move != want:
			m.play(want)
		m.advance(delta)


func _scroll(s: float) -> void:
	var a := lerpf(starts.scroll, ends.scroll, 0.15)
	var b := lerpf(starts.scroll, ends.scroll, 0.55)
	scroll.visible = s >= starts.scroll and s < b + 0.1
	if not scroll.visible:
		return
	var q := smoothstep(a, b, s)
	var hand := mage.position + Vector3(0.5, 0.9, -0.3)
	scroll.position = View.at(SCROLL_FROM, 1.0).lerp(hand, q) + Vector3(0, sin(q * PI) * 0.5, 0)
	scroll.rotation.y = s * 1.5
	scroll.scale = Vector3.ONE * 2.5 * (1.0 - smoothstep(0.85, 1.0, q) * 0.9)


func _screen(s: float) -> void:
	var id := shot(s)
	_black.color.a = 1.0 - clampf(s / FADE, 0.0, 1.0)  # out of the black
	var lux: float = starts.lux + VOICE_AT + 0.3
	_white.color.a = clampf(1.0 - (s - lux) / 1.2, 0.0, 1.0) if s >= lux else 0.0
	var title := clampf((s - lux - 0.6) / 1.0, 0.0, 1.0)
	_title.modulate.a = title
	_black.color.a = maxf(_black.color.a, title * 0.55)  # the title over a darkened graveyard
	_black.color.a = maxf(_black.color.a, clampf((s - (length - FADE)) / FADE, 0.0, 1.0))
	var line_on: bool = s >= starts[id] + VOICE_AT and s < ends[id] - 0.3 and id != "lux"
	_sub.text = _lines[id]
	_sub.modulate.a = move_toward(_sub.modulate.a, 1.0 if line_on else 0.0, 0.08)
