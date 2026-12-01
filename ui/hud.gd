extends Control
## In-run HUD: pause and score (top left; the wave and gold are in the
## pause menu); one gauge (no text) of HP, XP and mana, each as wide as its
## max and hollow when empty, with the bosses' health under it, in gothic iron
## frames with Diablo-like liquids, the kills and gold a moment under it at each kill or coin (top center: the
## other enemies show none); the spell slots, primary then secondary, with
## cooldown (top right: touch a slot to cast it), then the
## passive (shield: no number; broken, a bar at its right fills up until it is back).

signal paused

const UITheme := preload("res://ui/theme.gd")
const LIQUID: Shader = preload("res://ui/liquid.gdshader")
# The gauges' frame (generated, hollow, 9-sliced) and the divider between
# the bars in one frame (its ruby, cut from the frame's end cap).
const FRAME: Texture2D = preload("res://assets/ui/gauge_frame.png")
const DIVIDER: Texture2D = preload("res://assets/ui/gauge_divider.png")
const CAP := 36  # the frame's end caps: the slot starts there
const RIM := 6  # the frame's rails, above and below the slot
const SLOT := 18  # the slot's height: the bars'
const TUCK := 4  # the fills run this far under the end caps and dividers: no gap at 100%
# Diablo's liquids: blood red, deep blue; the XP gold.
# HP and mana a fifth darker and more see-through (alpha 0.8, times the liquid's own).
const HP_COLOR := Color("#8f1016cc")
const MANA_COLOR := Color("#1c38a0cc")
const XP_COLOR := Color("#d9a520")
const BOSS_COLOR := Color("#e0701a")  # the bosses' health: orange, apart from the player's blood
const BOSS_SLOT := 10  # the boss bar's height: thinner than the player's
const BOSS_WIDTH := 0.6  # the boss bar's width, of the player's gauge
const SHARE := 1.0 / 3.0  # of the screen width the gauges take at base max HP and mana
const MAX_SHARE := 0.45  # their cap, however high the max HP and mana go
const MILESTONE := 5  # every this many waves, a message fades in and out
const TALLY_HOLD := 2.5  # seconds the kills and gold stay under the gauge after a kill or a coin

var main: Node
var _hp: ProgressBar
var _mana: ProgressBar
var _xp: ProgressBar
var _tally: HBoxContainer  # the run's kills and gold under the gauge, shown a moment at each kill or coin
var _tally_kills: Label
var _tally_gold: Label
var _tally_seen := Vector2i.ZERO  # Run.kills, Run.gold when last shown
var _tally_tween: Tween
var _boss: VBoxContainer  # the bosses' names and health bar, hidden without one
var _boss_bar: ProgressBar
var _score: Label
var _passive: Control
var _shield_icon: Control
var _shield_wait: ProgressBar  # at the passive's right while a broken shield comes back: full, it is up
var _slots := {}  # slot -> [icon, cooldown ColorRect, spell shown, unused, name Label, panel, seconds Label]
var _ready_box: StyleBox
var _busy_box: StyleBox
var _milestone: Label  # "Wave 10!", faded in and out every MILESTONE waves
var _wait: Label  # coop: another mage is choosing a skill, the world frozen (ui.gd apply_pause)
## Coop: the world is frozen while another mage chooses a skill: it says so.
var waiting := false:
	set(v):
		waiting = v
		if _wait:
			_wait.visible = v
var _wave_seen := 0
var _vignette: TextureRect  # red at the screen's edges when the mage is hurt, pulsing at low life
var _pain := 0.0  # 0 .. 1: the last hurt's red, fading
var _seen_hp := -1.0  # the mage's hp at the last frame


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette = _make_vignette()  # first: under the gauges and slots
	add_child(_vignette)
	_ready_box = UITheme.painted("slot", 0, UITheme.LIT)
	_busy_box = UITheme.painted("slot", 0, UITheme.DIM)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)

	# Top left: pause, the score.
	var left := _box(HBoxContainer.new(), 12)
	left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	margin.add_child(left)
	var pause := Button.new()
	pause.icon = UITheme.glyph("pause", UITheme.TEXT)
	pause.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause.tooltip_text = "Pause"
	pause.focus_mode = Control.FOCUS_NONE
	pause.custom_minimum_size = Vector2(56, 56)
	pause.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pause.pressed.connect(paused.emit)
	left.add_child(pause)
	var score := _plate(left, Control.SIZE_SHRINK_BEGIN, Control.SIZE_SHRINK_BEGIN)
	_score = UITheme.label("", "", 17, UITheme.TEXT_DIM)
	score.add_child(_score)

	# Top center: HP, XP and mana in one frame, sized by their max; under
	# them the bosses' health while one is up.
	var top := _box(VBoxContainer.new(), 8)
	top.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	margin.add_child(top)
	_hp = _bar(HP_COLOR)
	_hp.fill_mode = ProgressBar.FILL_END_TO_BEGIN  # empties from the left
	_xp = _bar(XP_COLOR)
	_xp.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP  # rises like a liquid
	_mana = _bar(MANA_COLOR)
	_gauge(top, [_hp, _xp, _mana])
	_tally = _box(HBoxContainer.new(), 6)
	_tally.alignment = BoxContainer.ALIGNMENT_CENTER
	_tally.modulate.a = 0.0  # hidden, its room kept: the boss bar stays put
	_tally_kills = UITheme.label("", "", 16, UITheme.TEXT_DIM)
	_tally.add_child(_tally_kills)
	_tally.add_child(UITheme.icon_rect(UITheme.icon("gold"), 18))
	_tally_gold = UITheme.label("", "", 16, UITheme.GOLD)
	_tally.add_child(_tally_gold)
	for l in [_tally_kills, _tally_gold]:
		l.add_theme_color_override("font_shadow_color", UITheme.OUTLINE)
	top.add_child(_tally)
	_boss = _box(VBoxContainer.new(), 2)
	top.add_child(_boss)
	var b_name := UITheme.label("", "", 20, UITheme.TEXT)
	b_name.add_theme_color_override("font_shadow_color", UITheme.OUTLINE)
	b_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss.add_child(b_name)
	_boss_bar = _bar(BOSS_COLOR, BOSS_SLOT)
	_boss_bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	_gauge(_boss, [_boss_bar])

	# Top right: the primary spell, the secondary under it, then the passive.
	var right := _box(VBoxContainer.new(), 10)
	right.size_flags_horizontal = Control.SIZE_SHRINK_END
	right.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	margin.add_child(right)
	for slot in Spell.RUN_SLOTS:
		right.add_child(_slot(slot))
	_passive = _box(HBoxContainer.new(), 4)
	_passive.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var p_panel := Panel.new()
	p_panel.theme_type_variation = "Slot"
	p_panel.custom_minimum_size = Vector2(60, 60)
	p_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p_panel.clip_contents = true
	var center := CenterContainer.new()  # the icon centered in the slot
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p_panel.add_child(center)
	_shield_icon = UITheme.icon_rect(UITheme.icon("shield"), 44)
	center.add_child(_shield_icon)
	_passive.add_child(p_panel)
	_shield_wait = _bar(UITheme.MANA, 60)  # the shield icon's blue
	_shield_wait.custom_minimum_size.x = 8
	_shield_wait.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP
	_shield_wait.get_theme_stylebox("fill").expand_margin_left = 0
	_shield_wait.get_theme_stylebox("fill").expand_margin_right = 0
	_shield_wait.add_theme_stylebox_override("background", UITheme.flat(Color(UITheme.OUTLINE, 0.65), UITheme.OUTLINE, 1, 0, 0))
	_passive.add_child(_shield_wait)
	right.add_child(_passive)

	# Upper third: every MILESTONE waves, a message fades in and out (clicks go through).
	_milestone = UITheme.label("", "Header", 56, UITheme.GOLD)
	_milestone.add_theme_color_override("font_shadow_color", UITheme.OUTLINE)
	_milestone.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_milestone.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_milestone.anchor_top = 0.28
	_milestone.anchor_bottom = 0.28
	_milestone.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_milestone.modulate.a = 0.0
	add_child(_milestone)
	_wait = UITheme.label("Another mage is choosing a skill…", "Header", 34, UITheme.TEXT)
	_wait.add_theme_color_override("font_shadow_color", UITheme.OUTLINE)
	_wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wait.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_wait.anchor_top = 0.38
	_wait.anchor_bottom = 0.38
	_wait.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_wait.visible = waiting
	add_child(_wait)
	Run.changed.connect(_on_run_changed)


## Wave MILESTONE, 2 x MILESTONE...: the message fades in, stays, fades out
## (the special waves and the bosses are put on stage: Staging).
func _on_run_changed() -> void:
	if Run.wave == _wave_seen:
		return
	_wave_seen = Run.wave
	if Run.wave <= 0 or Run.wave % MILESTONE or Run.wave_type(Run.wave) != "mix":
		return
	_milestone.text = tr("Wave %d!") % Run.wave
	var t := _milestone.create_tween()
	_milestone.modulate.a = 0.0
	t.tween_property(_milestone, "modulate:a", 1.0, 0.6)
	t.tween_interval(1.8)
	t.tween_property(_milestone, "modulate:a", 0.0, 0.8)



func _box(c: BoxContainer, gap: int) -> BoxContainer:
	c.add_theme_constant_override("separation", gap)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A "Plate" panel in `parent`, aligned by `h_flags` and `v_flags`.
func _plate(parent: Control, h_flags: int, v_flags: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "Plate"
	p.size_flags_horizontal = h_flags
	p.size_flags_vertical = v_flags
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	return p


## `bars` side by side in one frame, a divider between two, centered in `parent`.
func _gauge(parent: Control, bars: Array) -> void:
	var frame := PanelContainer.new()
	var box := StyleBoxTexture.new()  # its content margins: the texture's, so the bars fill the slot
	box.texture = FRAME
	box.set_texture_margin(SIDE_LEFT, CAP)  # the end caps keep their shape
	box.set_texture_margin(SIDE_RIGHT, CAP)
	box.set_texture_margin(SIDE_TOP, RIM)
	box.set_texture_margin(SIDE_BOTTOM, RIM)
	frame.add_theme_stylebox_override("panel", box)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := _box(HBoxContainer.new(), 0)
	row.show_behind_parent = true  # the frame over the fills' tucked ends
	frame.add_child(row)
	for i in bars.size():
		if i:
			var gap := Control.new()  # the divider's width in the slot, it covers the rails
			gap.custom_minimum_size.x = DIVIDER.get_width()
			gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var ruby := TextureRect.new()
			ruby.texture = DIVIDER
			ruby.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			ruby.offset_top = -RIM
			ruby.offset_bottom = RIM
			ruby.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ruby.z_index = 1  # over the next bar's tucked end too
			gap.add_child(ruby)
			row.add_child(gap)
		row.add_child(bars[i])
	parent.add_child(frame)


## A bar of `color`, `height` tall (the slot's), its fill a liquid.
static func _bar(color: Color, height := SLOT) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(250, height)
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := UITheme.fill(color)
	fill.border_color = color.lightened(0.25)  # a soft top highlight
	fill.border_width_top = 2
	fill.set_corner_radius_all(0)  # square ends: rounded ones peek out of the tuck as dark notches
	fill.anti_aliasing = false
	fill.expand_margin_left = TUCK  # under the caps and dividers
	fill.expand_margin_right = TUCK
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", StyleBoxEmpty.new())  # see-through when empty
	var liquid := ShaderMaterial.new()  # the fill as a liquid: translucent, rippling
	liquid.shader = LIQUID
	liquid.set_shader_parameter("top", 0.0)
	liquid.set_shader_parameter("height", height)
	bar.material = liquid
	return bar


func _set_bar(bar: ProgressBar, value: float, max_value: float) -> void:
	bar.max_value = max_value
	bar.value = value


func _slot(slot: String) -> Control:
	var box := _box(VBoxContainer.new(), 6)
	box.size_flags_vertical = Control.SIZE_SHRINK_END
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", _busy_box)
	panel.custom_minimum_size = Vector2(84, 84)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.clip_contents = true
	# ponytail: the touch also starts player.gd's aim stick (right half, where
	# the slots sit); fine while a tap barely drags it.
	panel.gui_input.connect(func(e):
		if e is InputEventScreenTouch:
			var me: Node2D = main.local_player()
			if me:
				me.held[slot] = e.pressed)
	box.add_child(panel)
	var icon := TextureRect.new()
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR  # a rendered 3D look, not pixels
	icon.material = CanvasItemMaterial.new()
	icon.material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD  # SpellIcon.live: light rendered on black
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(icon)
	var cd := ColorRect.new()
	cd.color = Color(UITheme.OUTLINE, 0.65)
	cd.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(cd)
	var secs := UITheme.label("", "", 22)
	secs.add_theme_font_override("font", UITheme.BODY_BOLD)
	secs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	secs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	secs.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(secs)
	var under := _box(HBoxContainer.new(), 6)
	under.alignment = BoxContainer.ALIGNMENT_CENTER
	var label := UITheme.label("", "", 16)
	under.add_child(label)
	box.add_child(under)
	_slots[slot] = [icon, cd, null, null, label, panel, secs]  # [3]: its live icon's viewport
	return box


func _process(_delta: float) -> void:
	var p: Node2D = main.local_player()
	if not visible or not Run.active or not p:
		return
	_set_bar(_hp, p.hp, p.stats.hp)
	_tint_hp(p)
	_hurt_red(p.hp, p.stats.hp, p.stats.hp * p.LOW_HP, _delta)
	_set_bar(_mana, p.mana, p.stats.mana)
	_set_bar(_xp, Run.xp, Run.xp_to_next(Run.level))
	_size_gauges(p.stats.hp, p.stats.mana)
	var bosses := Horde.all().filter(func(e): return e.data.get("boss", false) and e.hp > 0.0)
	_boss.visible = not bosses.is_empty()
	if _boss.visible:  # several at once: one bar for all of them
		_boss.get_child(0).text = " · ".join(bosses.map(func(e): return tr(e.data.name)))
		_set_bar(_boss_bar, bosses.reduce(func(a, e): return a + e.hp, 0.0), bosses.reduce(func(a, e): return a + e.max_hp, 0.0))
	_score.text = "Score %d" % Run.score()
	_show_tally()
	_passive.visible = "shield" in p.passives
	if _passive.visible:  # no key: it applies itself
		var broken: bool = p.shield_wait > 0.0
		_shield_icon.modulate.a = 0.35 if broken else 1.0
		_shield_wait.modulate.a = 1.0 if broken else 0.0  # hidden, its room kept: the icon stays put
		_set_bar(_shield_wait, p.shield_time() - p.shield_wait, p.shield_time())
	for slot in _slots:
		var ui: Array = _slots[slot]
		ui[0].get_parent().get_parent().visible = Run.spells.has(slot)  # secondary: an active augment slotted
		if not Run.spells.has(slot):
			continue
		var sp: Dictionary = Run.spells[slot]
		var cost := Run.mana_cost(slot)
		if not is_same(sp, ui[2]):
			ui[2] = sp
			if ui[3]:
				ui[3].queue_free()
			var live := SpellIcon.live(sp, self) if Quality.s.icons else [SpellIcon.of(sp), null]  # the slot plays its spell
			ui[0].texture = live[0]
			ui[3] = live[1]
		ui[4].text = Spell.label(sp)  # follows a language change
		var left: float = p.cooldowns.get(slot, 0.0)
		ui[1].offset_top = -ui[5].size.y * clampf(left / sp.cooldown, 0.0, 1.0)
		ui[6].text = ("%.1f" % left) if left > 0.05 and sp.cooldown >= 1.0 else ""
		var can: bool = p.mana >= cost  # short of mana it still casts, weakened (Player.cast)
		ui[0].modulate = Color.WHITE if can else Color(0.45, 0.45, 0.6)
		var box: StyleBox = _ready_box if can and left <= 0.05 else _busy_box
		if ui[5].get_theme_stylebox("panel") != box:  # an override set again redoes the panel's theme and layout
			ui[5].add_theme_stylebox_override("panel", box)


## A kill or a coin: the kills and gold show under the gauge, then fade out.
func _show_tally() -> void:
	var now := Vector2i(Run.kills, Run.gold)
	var more := now.x > _tally_seen.x or now.y > _tally_seen.y  # not a new run's reset
	_tally_seen = now
	if not more:
		return
	_tally_kills.text = "%d kill%s" % [now.x, "s" if now.x > 1 else ""]  # the same in French
	_tally_gold.text = str(now.y)
	if _tally_tween:
		_tally_tween.kill()
	_tally.modulate.a = 0.75  # discreet
	_tally_tween = _tally.create_tween()
	_tally_tween.tween_interval(TALLY_HOLD)
	_tally_tween.tween_property(_tally, "modulate:a", 0.0, 0.8)


## The panel of spell slot `slot` (the tutorial lights it up).
func slot_panel(slot: String) -> Control:
	return _slots[slot][5]


## The HP's liquid in the color of the status tinting the mage (Player.STATUS_FILTERS
## order): pale blue frozen, red burning, green poisoned; blood red otherwise.
func _tint_hp(p: Node2D) -> void:
	var c := HP_COLOR
	for st in p.STATUS_FILTERS:
		if p.statuses.has(st) and p.HP_STATUS_COLORS.has(st):
			c = p.HP_STATUS_COLORS[st]
			break
	var fill: StyleBoxFlat = _hp.get_theme_stylebox("fill")
	if fill.bg_color != c:
		fill.bg_color = c
		fill.border_color = c.lightened(0.25)


## The red vignette: flares with each hurt (by its share of the life), fades
## in real time (hit-stops and slow motions do not hold it), and beats like a
## heart while the life is under Player.LOW_HP.
func _hurt_red(hp: float, hp_max: float, low_hp: float, delta: float) -> void:
	if _seen_hp >= 0.0 and hp < _seen_hp - 0.5:
		_pain = minf(0.8, maxf(_pain, 0.4 + 2.0 * (_seen_hp - hp) / hp_max))
	_seen_hp = hp
	_pain = move_toward(_pain, 0.0, delta / maxf(Engine.time_scale, 0.05) * 1.6)
	var low := 0.5 + 0.5 * (1.0 - hp / low_hp) if hp > 0.0 and hp < low_hp else 0.0
	var beat := pow(absf(sin(Time.get_ticks_msec() / 1000.0 * PI * 1.2)), 6.0)  # ~72 beats a minute
	_vignette.modulate.a = maxf(_pain, low * (0.35 + 0.45 * beat))


static func _make_vignette() -> TextureRect:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	g.colors = PackedColorArray([Color(0.6, 0.0, 0.0, 0.0), Color(0.6, 0.0, 0.0, 0.0), Color(0.6, 0.0, 0.02, 0.9)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)  # red from half way out, full at the edges' middle
	t.width = 256
	t.height = 256
	var r := TextureRect.new()
	r.texture = t
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.modulate.a = 0.0
	return r


## HP and mana as wide as their max (XP a quarter of HP): SHARE of the screen
## at the base max, up to MAX_SHARE; the boss bar BOSS_WIDTH of the three.
func _size_gauges(hp_max: float, mana_max: float) -> void:
	var screen := get_viewport_rect().size.x
	var total := hp_max * 1.25 + mana_max
	var per := screen * SHARE / (Stats.BASE.hp * 1.25 + Stats.BASE.mana)
	per = minf(per, screen * MAX_SHARE / total)
	_hp.custom_minimum_size.x = roundf(hp_max * per)
	_xp.custom_minimum_size.x = roundf(hp_max * per / 4.0)
	_mana.custom_minimum_size.x = roundf(mana_max * per)
	_boss_bar.custom_minimum_size.x = roundf((total * per + DIVIDER.get_width() * 2) * BOSS_WIDTH)


## The spell's icon: its 3D look rendered (SpellIcon), base or forged.
static func _icon(s: Dictionary) -> Texture2D:
	return SpellIcon.of(s)
