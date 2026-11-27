extends Control
## The tutorial: a short guided solo run for a new player (ui/ui.gd starts it
## at the first Play, or from the options). One step at a time (STEPS), each
## learnt by doing it: walk, aim and cast, pick up the loot, open a grimoire,
## cast the secondary spell, step out of the telegraphed ground zones. A short
## hint says how on the device in use (keys and mouse, gamepad, touch), arrows
## on the ground point to the step's targets (Player.guide), the HUD slot it
## needs glows. main.gd plays it as a run without waves, save or death; Skip
## (or the pause menu) ends it at any time.

signal finished  # done or skipped: ui/ui.gd takes it from there

const UITheme := preload("res://ui/theme.gd")
const Enemy := preload("res://game/enemy.gd")
const STEPS := ["move", "cast", "loot", "grimoire", "secondary", "zones", "ready"]
const DONE_KEY := "tutorial_done"  # Settings "general": seen (done or skipped) on this device
const WALK := 400.0  # px to walk
const FOES := [Vector2(-170, -170), Vector2(0, -230), Vector2(170, -170)]  # skeletons to defeat, from the mage
const RING := 8  # skeletons around the mage for the secondary spell
const RING_AT := 190.0  # px
const SLOW := 0.6  # the tutorial's skeletons walk that much slower
const DODGES := 3
const ZONE := {"radius": 70.0, "delay": 1.4, "damage": 12.0, "every": 2.6}
const PAUSE := 1.4  # s of "Well done!" between two steps
const ARROWS := 4  # arrows at most

var main: Node
var hud: Control
var then_play := true  # at the end, the first real run starts (else back to the menu)
var step := ""
var _t := 0.0  # s in this step
var _next_in := -1.0  # s left of "Well done!" before the next step
var _walked := 0.0
var _last := Vector2.ZERO
var _foes: Array = []  # this step's enemies
var _levels := 0  # skills taken when the grimoire step began
var _secondary := false  # cast in the secondary step
var _caster: Node2D  # the zones step's fire mage
var _zone_in := 0.0
var _dodged := 0
var _zones: Array = []  # the fire zones not landed yet
var _oops := 0.0  # s left of the "too slow" note
var _touch := DisplayServer.is_touchscreen_available() and (OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"))
var _panel: PanelContainer
var _caption: Label
var _hint: Label
var _count: Label
var _glow: Panel  # around the HUD slot of the step
var _end: CenterContainer
var _end_button: Button
var _skip: Button


## Whether Play starts with the tutorial: never seen on this device, and no
## run played by the character.
static func due() -> bool:
	return not Settings.get_value("general", DONE_KEY, false) and int(Profile.stats.get("runs", 0)) == 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE  # stops with the pause menu
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# The hint, low on the screen: the monsters come from above, the view
	# leans that way.
	_panel = PanelContainer.new()
	_panel.theme_type_variation = "Plate"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.anchor_top = 0.9
	_panel.anchor_bottom = 0.9
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	_caption = UITheme.label("", "Caption", 15)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_caption)
	_hint = UITheme.label("", "", 23, UITheme.TEXT)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 560
	box.add_child(_hint)
	_count = UITheme.label("", "", 20, UITheme.GOLD)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_count)

	# Skip, under the pause button.
	_skip = Button.new()
	_skip.text = tr("Skip the tutorial")
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.position = Vector2(16, 88)
	_skip.pressed.connect(skip)
	add_child(_skip)

	_glow = Panel.new()
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = UITheme.GOLD
	ring.set_border_width_all(4)
	ring.set_corner_radius_all(14)
	ring.shadow_color = Color(UITheme.GOLD, 0.6)
	ring.shadow_size = 14
	_glow.add_theme_stylebox_override("panel", ring)
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow.hide()
	add_child(_glow)
	var pulse := _glow.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	pulse.tween_property(_glow, "modulate:a", 0.3, 0.6)
	pulse.tween_property(_glow, "modulate:a", 1.0, 0.6)

	# The end: ready for the first run.
	_end = CenterContainer.new()
	_end.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end.hide()
	add_child(_end)
	var end_panel := PanelContainer.new()
	_end.add_child(end_panel)
	var end_box := VBoxContainer.new()
	end_box.add_theme_constant_override("separation", 16)
	end_panel.add_child(end_box)
	var head := UITheme.label(tr("You are ready!"), "Header")
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_box.add_child(head)
	var sub := UITheme.label(tr("Survive the waves, open grimoires, and find blank scrolls: between runs, the forge writes new spells on them."), "", 19, UITheme.TEXT_DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size.x = 520
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_box.add_child(sub)
	_end_button = Button.new()
	_end_button.theme_type_variation = "Primary"
	_end_button.pressed.connect(skip)
	end_box.add_child(_end_button)


## Ends the tutorial now (Skip, the pause menu, or its last step).
func skip() -> void:
	finished.emit()


func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		_touch = true
	elif e is InputEventKey or (e is InputEventMouseButton and e.device != InputEvent.DEVICE_ID_EMULATION):
		_touch = false


func _process(delta: float) -> void:
	var p: Node2D = main.local_player()
	if not p or not Run.active:
		return
	if step.is_empty():
		_enter("move", p)
	_t += delta
	_oops -= delta
	p.guide = _targets()
	_glow.visible = step == "secondary" and Run.spells.has("secondary")
	if _glow.visible:  # around the secondary spell's slot (both under the scaled UI root)
		var r: Rect2 = hud.slot_panel("secondary").get_global_rect()
		var inv := get_global_transform().affine_inverse()
		_glow.position = inv * r.position - Vector2(8, 8)
		_glow.size = inv.basis_xform(r.size) + Vector2(16, 16)
	_caption.text = tr("Tutorial · %d/%d") % [STEPS.find(step) + 1, STEPS.size() - 1]
	if _next_in >= 0.0:
		_next_in -= delta
		if _next_in < 0.0:
			_enter(STEPS[STEPS.find(step) + 1], p)
		return
	_hint.text = _text()
	_count.text = _progress()
	if _check(p, delta):
		_hint.text = tr("Well done!")
		_count.text = ""
		_next_in = PAUSE
		Sfx.play("scroll")
		Arena.flash(p.position, 140.0, 0.6, Color(0.9, 0.75, 0.35))


## Step `s` begins: what it needs comes out around the mage `p`.
func _enter(s: String, p: Node2D) -> void:
	step = s
	_t = 0.0
	_foes = []
	match s:
		"move":
			_last = p.position
		"cast":
			for at in FOES:
				_foes.append(_skeleton(p.position + at))
		"loot":
			p.hp = minf(p.hp, p.stats.hp * 0.6)  # orbs stay on the floor for a full gauge (Pickup.wants)
			p.mana = minf(p.mana, p.stats.mana * 0.4)
			for d in [["gold", 10, Vector2(-130, 70)], ["mana", 1, Vector2(130, 40)], ["life", 1, Vector2(40, 160)], ["gold", 10, Vector2(-40, -150)]]:
				main.drop(d[0], d[1], _spot(p.position + d[2], 16.0))
		"grimoire":
			_levels = Run.levels.size()
			main.drop("grimoire_hero", 1, _spot(p.position + Vector2(0, -190), 16.0))
		"secondary":
			_secondary = false
			p.cooldowns.secondary = 0.0
			for i in RING:
				_foes.append(_skeleton(p.position + Vector2.from_angle(TAU * i / RING) * RING_AT))
		"zones":
			_dodged = 0
			_zones = []
			_zone_in = 1.0
			var stats := Run.enemy_stats("fire_mage", 1)
			stats.spells = []  # its zones come from here, aimed at the mage
			stats.hp = 1e5  # until the dodges are done
			stats.look = "fire_mage"
			_caster = main.spawn_enemy_at("fire_mage", stats, _spot(p.position + Vector2(0, -230)))
		"ready":
			_panel.hide()
			_skip.hide()
			_end_button.text = tr("Start my first run") if then_play else tr("Back to the menu")
			_end.show()
			_end_button.grab_focus()
			Sfx.play("level_up")


## A slow skeleton at `at` (the nearest ground it walks).
func _skeleton(at: Vector2) -> Node2D:
	var stats := Run.enemy_stats("skeleton", 1)
	stats.speed *= SLOW
	stats.look = "skeleton"
	return main.spawn_enemy_at("skeleton", stats, _spot(at))


## Whether the step is done (and its live part: the fire mage's zones).
func _check(p: Node2D, delta: float) -> bool:
	match step:
		"move":
			_walked += p.position.distance_to(_last)
			_last = p.position
			return _walked >= WALK
		"cast":
			return _alive().is_empty()
		"loot":
			return _t > 0.5 and get_tree().get_nodes_in_group("pickups").is_empty()
		"grimoire":
			return Run.levels.size() > _levels
		"secondary":
			_secondary = _secondary or p.cooldowns.get("secondary", 0.0) > 0.0
			return _secondary and _alive().is_empty()
		"zones":
			if not is_instance_valid(_caster) or _caster.hp <= 0.0:
				return true
			if _dodged >= DODGES:
				_caster.hp = minf(_caster.hp, 30.0)  # now it falls to a few spells
				return false
			for z in _zones.duplicate():  # a zone lands: the mage out of it counts a dodge
				if z.age >= z.delay:
					_zones.erase(z)
					if z.position.distance_to(p.position) >= z.radius + p.radius:
						_dodged += 1
					else:
						_oops = 2.0
			_zone_in -= delta
			if _zone_in <= 0.0 and _caster.in_view(p.position - _caster.position):
				_zone_in = ZONE.every
				_zone(p.position)
	return false


## A fire zone at `at`, warned by its circle filling up.
func _zone(at: Vector2) -> void:
	var z := Enemy.Zone.new()
	z.position = at
	z.radius = ZONE.radius
	z.delay = ZONE.delay
	z.damage = ZONE.damage
	z.color = Color(Run.ENEMIES.fire_mage.color)
	z.fx = "fire_pool"
	z.linger = 1.0
	main.add_child(z)
	_caster._play.rpc("attack", 0.5)
	Sfx.play("shot", _caster.position)
	_zones.append(z)


## This step's enemies still standing.
func _alive() -> Array:
	return _foes.filter(func(e): return is_instance_valid(e) and e.hp > 0.0)


## Where the arrows point: the step's enemies or drops, the nearest first.
func _targets() -> Array:
	var at := []
	match step:
		"cast":
			at = _alive().map(func(e): return e.position)
		"loot", "grimoire":
			at = get_tree().get_nodes_in_group("pickups").map(func(d): return d.position)
		"zones":
			if is_instance_valid(_caster):
				at = [_caster.position]
	return at.slice(0, ARROWS)


## The step's hint, for the device in use.
func _text() -> String:
	var dev := "pad" if Settings.pad else "touch" if _touch else "keys"
	match step:
		"move":
			var keys := "".join(["move_up", "move_left", "move_down", "move_right"].map(Settings.key_name))
			return {"keys": tr("Walk with %s or the arrow keys") % keys, "pad": tr("Walk with the left stick"),
				"touch": tr("Slide a finger on the left half of the screen to walk")}[dev]
		"cast":
			return {"keys": tr("Aim with the mouse, hold left click to cast"),
				"pad": tr("Aim with the right stick: your spell casts by itself"),
				"touch": tr("Slide a finger on the right half of the screen to aim and cast")}[dev]
		"loot":
			return tr("Walk over the loot to pick it up: gold, mana and life")
		"grimoire":
			return tr("A grimoire! Pick it up, then choose a skill")
		"secondary":
			return {"keys": tr("Surrounded! Right click or Space: your secondary spell"),
				"pad": tr("Surrounded! %s: your secondary spell") % Settings.pad_button("RB", "R1"),
				"touch": tr("Surrounded! Touch your secondary spell, top right")}[dev]
		"zones":
			return tr("Well dodged! Now defeat the fire mage") if _dodged >= DODGES \
				else tr("A circle fills up on the ground, then burns: step out before it is full!")
	return ""


## How far along the step is.
func _progress() -> String:
	match step:
		"cast", "secondary":
			return "%d / %d" % [_foes.size() - _alive().size(), _foes.size()]
		"zones":
			if _oops > 0.0:
				return tr("Too slow! Leave the circle before it fills up.")
			return tr("Dodged: %d/%d") % [mini(_dodged, DODGES), DODGES] if _dodged < DODGES else ""
	return ""


## The ground nearest `pos` a mover of radius `r` walks (Arena's grid).
static func _spot(pos: Vector2, r := 24.0) -> Vector2:
	var c: Variant = Arena._nearest(pos, r)
	return pos if c == null else (Vector2(c) + Vector2(0.5, 0.5)) * Arena.CELL
