extends CanvasLayer
## Every screen of the game, above the world: title menu, HUD, level-up choice,
## pause, options, end of run, shop and spell forge (between runs), achievements,
## leaderboard, multiplayer.
## Solo, the world is paused whenever a screen other than the HUD is shown;
## in coop it stops between runs and while a mage chooses a skill (for all).
## UI is drawn at screen resolution (not pixel-art scaled), scaled by the
## "UI size" option. Data comes from the Run and Profile autoloads.
## The multiplayer screen is the coop lobby (game/lobby.gd), the account
## screen game/account.gd (also the title screen while logged out), then the
## characters screen game/characters.gd (after login, or without a character).

const UITheme := preload("res://ui/theme.gd")
const Tutorial := preload("res://ui/tutorial.gd")

var main: Node  # game/main.gd
var root: Control  # scaled by the UI size option
var screens := {}  # name -> Control; "" is the HUD (in run)
var current := ""
var back_to := "title"  # where options, shop... return
var hud: Control
var sticks: Control
var _dim: ColorRect  # darkens the world behind menus
var _logged_in := false  # at the last Online.changed
var _prompt: Label  # gamepad button prompts, while a gamepad is in use
var _forge_from := "title"  # the screen the forge returns to (not back_to: options... keep theirs)
var _on_fullscreen: JavaScriptObject  # kept alive: the browser calls it on fullscreenchange
var _halo: TextureRect  # light bloom behind the level-up cards
var _time_tween: Tween  # time back to normal after a level-up
var _toasts: VBoxContainer  # news top right, in the menus (main.toast)
var _tutorial: Control  # ui/tutorial.gd while it plays, over the HUD
var _pause_abandon: Button  # "Skip the tutorial" in the tutorial


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	Settings.load_and_apply()
	sticks = TouchSticks.new()
	sticks.main = main
	add_child(sticks)
	root = Control.new()
	root.theme = UITheme.make()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	hud = preload("res://ui/hud.gd").new()
	hud.main = main
	hud.paused.connect(open_pause)
	add_screen(hud)
	screens[""] = hud
	_dim = ColorRect.new()
	_dim.color = Color(UITheme.INK, 0.82)
	add_screen(_dim)
	_halo = _make_halo()
	screens.title = add_screen(_title())
	screens.pause = add_screen(_pause_screen())
	Run.changed.connect(_refresh_pause)
	if OS.has_feature("web"):
		# Escape out of the site's fullscreen is eaten by the browser: pause on the exit instead.
		_on_fullscreen = JavaScriptBridge.create_callback(func(_a):
			if not JavaScriptBridge.eval("!!window.parent.document.fullscreenElement"):
				open_pause())
		JavaScriptBridge.get_interface("parent").document.addEventListener("fullscreenchange", _on_fullscreen)
	var options := preload("res://ui/options.gd").new()
	options.closed.connect(back)
	options.scale_changed.connect(_layout)
	options.tutorial_requested.connect(_play.bind(true))
	screens.options = add_screen(options)
	screens.end = add_screen(_end_screen())
	var lobby := preload("res://game/lobby.gd").new()
	lobby.main = main
	lobby.closed.connect(back)
	var lobby_screen := CenterContainer.new()
	lobby_screen.add_child(lobby)
	screens.multiplayer = add_screen(lobby_screen)
	lobby_screen.set_meta("focus", lobby.get_meta("focus"))  # set in its _ready
	var account := preload("res://game/account.gd").new()
	account.closed.connect(back)
	account.characters_requested.connect(show_screen.bind("characters"))
	var account_screen := CenterContainer.new()
	account_screen.add_child(account)
	screens.account = add_screen(account_screen)
	account_screen.set_meta("focus", account.get_meta("focus"))
	var chars := preload("res://game/characters.gd").new()
	chars.closed.connect(show_screen.bind("title"))
	chars.account_requested.connect(func():
		back_to = "title"  # the account's Back: the profile was opened from the title
		show_screen("account"))
	var chars_screen := CenterContainer.new()
	chars_screen.add_child(chars)
	screens.characters = add_screen(chars_screen)
	chars_screen.set_meta("focus", chars.get_meta("focus"))
	var shop := preload("res://ui/shop.gd").new()
	shop.main = main
	shop.closed.connect(back)
	screens.shop = add_screen(shop)
	var forge := preload("res://ui/forge.gd").new()
	forge.main = main
	forge.closed.connect(func(): show_screen(_forge_from))
	screens.forge = add_screen(forge)
	screens.records = add_screen(_records_screen())
	screens.levelup = add_screen(_levelup_screen())

	main.run_ended.connect(_on_run_ended)
	main.run_started.connect(show_screen.bind(""))  # also on peers when the host starts
	Run.offered.connect(_show_level_up)
	Run.changed.connect(func():  # a grimoire picked up while choosing
		_level_more.text = tr("+%d more grimoire(s) waiting") % (Run.pending.size() - 1) if Run.pending.size() > 1 else "")
	Profile.changed.connect(_refresh_title)
	_prompt = UITheme.label("", "Caption", 18)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.position.y -= 30
	root.add_child(_prompt)
	_toasts = _vbox(8)
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toasts.offset_right = -24
	_toasts.offset_top = 96  # under the screens' header (the forge's scroll counter)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)
	main.toast.connect(toast)
	get_viewport().size_changed.connect(_layout)
	get_viewport().gui_focus_changed.connect(_pop)
	_layout()
	_logged_in = Online.logged_in()  # a session restored at launch: its last character
	show_screen("title")
	Online.changed.connect(_on_session_changed)
	_prepare()


## The intro film (game/intro.gd), over the menus; back to the title after.
func play_intro() -> void:
	Settings.set_value("general", "intro_seen", true)
	Settings.save()
	var film := Intro.new()
	film.main = main
	root.visible = false
	film.finished.connect(func():
		root.visible = true
		if not Run.active:
			show_screen("title"))
	main.run_started.connect(film.finish)  # a run started under it (a coop host, the screenshot scripts)
	main.add_child(film)


## Just logged in: the characters screen. Otherwise the title menu, or what
## replaces it (show_screen): a character picked, logged out...
func _on_session_changed() -> void:
	var login := Online.logged_in() and not _logged_in
	_logged_in = Online.logged_in()
	if login:
		show_screen("characters")
	elif current in ["title", "account", "characters"] and current != _home():
		show_screen("title")


## What the title menu is: the account screen logged out on web, the
## characters screen without a character (no play without either, Online.can_play).
func _home() -> String:
	return "title" if Online.can_play() else "account" if not Online.logged_in() else "characters"


## The UI size option, capped on menus to what their layout fits in: their
## minimum size, the whole design size (1280x720) for those laid out freely.
## The HUD's top bar (stats, wave, gold side by side) needs about 1000 wide.
func _layout() -> void:
	var s: float = Settings.get_value("display", "ui_scale", 1.0)
	var view := get_viewport().get_visible_rect().size
	if current in screens:
		var need: Vector2 = screens[current].get_combined_minimum_size()
		if current == "":
			need = Vector2(1000, 540)
		elif need == Vector2.ZERO:
			need = Vector2(ProjectSettings.get_setting("display/window/size/viewport_width"),
				ProjectSettings.get_setting("display/window/size/viewport_height"))
		s = minf(s, minf(view.x / need.x, view.y / need.y))
	root.scale = Vector2(s, s)
	root.size = view / s


func add_screen(c: Control) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.hide()
	root.add_child(c)
	return c


## The world stops out of a run, solo behind any screen but the HUD and the
## cards (they slow it), and in coop while a mage chooses a skill (Main.frozen).
func apply_pause() -> void:
	get_tree().paused = not Run.active or (current not in ["", "levelup"] and main.solo()) or (main.frozen and not main.solo())
	hud.waiting = main.frozen and not main.solo() and current == "" and Run.active


func show_screen(name: String) -> void:
	if name == "title":
		name = _home()
	current = name
	for k in screens:
		screens[k].visible = k == name
	sticks.visible = name == ""
	if is_instance_valid(_menu_load):
		_menu_load.visible = name != ""
	if _tutorial:
		_tutorial.visible = name == ""
	_toasts.visible = name not in ["", "levelup"]  # in the menus only
	_dim.visible = name not in ["", "title", "shop", "forge", "end"]
	_dim.color.a = 0.82 if Run.active else 0.7  # out of a run, the title's graveyard shows through
	if name == "levelup":
		_dim.color.a = 0.45  # the slowed world shows through
	apply_pause()
	if name != "pause":  # the pause menu over the cards keeps them pending
		main.set_choosing(name == "levelup")
	Sfx.pause_music(Run.active and name not in ["", "levelup"])  # pause menu and its options
	_slow_time(name)
	if name == "title":
		_refresh_title()
	elif name == "pause":
		_refresh_pause()
	_layout()
	_appear(screens[name])
	_focus_screen()
	_update_prompt()


## Keyboard/gamepad focus on the screen's "focus" control, else its first
## button; none in run.
func _focus_screen() -> void:
	var s: Control = screens[current]
	var first: Array = s.find_children("*", "Button", true, false).filter(
		func(b): return b.is_visible_in_tree() and b.focus_mode != Control.FOCUS_NONE)
	if current != "" and s.has_meta("focus"):
		s.get_meta("focus").grab_focus()
	elif current != "" and not first.is_empty():
		first[0].grab_focus()
	elif get_viewport().gui_get_focus_owner():
		get_viewport().gui_get_focus_owner().release_focus()


## Screen transition: a fade, and the panel pops in (a slight overshoot).
func _appear(screen: Control) -> void:
	if screen == hud:
		return
	var tw := screen.create_tween().set_parallel().set_ignore_time_scale()  # level-up slow motion
	screen.modulate.a = 0.0
	tw.tween_property(screen, "modulate:a", 1.0, LEVEL_UP_FADE if screen == screens.get("levelup") else TITLE_FADE if screen == screens.title else 0.12)
	var panel: Control = screen.get_child(0) if screen is CenterContainer and screen.get_child_count() else null
	if panel:
		panel.pivot_offset = panel.size / 2
		panel.scale = Vector2(0.9, 0.9)
		tw.tween_property(panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


const TITLE_FADE := 0.4  # s the title menu takes to fade in or out over the graveyard


## The title's name and spell kept on the 3D mage (View's title camera), in
## the scaled UI's units.
func _process(_delta: float) -> void:
	var p: Node2D = main.local_player()
	if current != "title" or not View.world:
		return
	_title_stage.visible = p != null  # the web's launch: no mage before the data pack
	if not p:
		return
	var cam := View.world.camera
	var head := cam.unproject_position(View.at(p.global_position, 2.4)) / root.scale
	var feet := cam.unproject_position(View.at(p.global_position, -0.3)) / root.scale
	_title_stage.position = head
	_title_stage.get_node("Spell").position.y = feet.y - head.y


## The control taking the focus (a gamepad or the keys moving through a
## screen) swells a little and settles; not one already moving (a dealt card).
func _pop(c: Control) -> void:
	if current == "" or not c is Button or c.scale != Vector2.ONE:
		return
	c.pivot_offset = c.size / 2
	var tw := c.create_tween().set_ignore_time_scale()
	tw.tween_property(c, "scale", Vector2(1.05, 1.05), 0.07).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _update_prompt() -> void:
	_prompt.visible = Settings.pad and current != ""
	var ok := tr("%s: confirm") % Settings.pad_button("A", tr("Cross"))
	var cancel := "  ·  " + tr("%s: back") % Settings.pad_button("B", tr("Circle"))
	_prompt.text = ok + ("" if current in ["title", "end", "levelup"] else cancel)
	_level_hint.visible = not Settings.pad  # the pad's prompt takes its place


## Tracks the device in use: prompts, and focus back on the screen when the
## gamepad takes over (a mouse click may have left none).
func _input(e: InputEvent) -> void:
	if not Settings.track_device(e):
		return
	_update_prompt()
	if Settings.pad and current != "" and not get_viewport().gui_get_focus_owner():
		_focus_screen()


## Options and placeholders return to the screen that opened them.
## A message top right, fading out after a few seconds.
func toast(text: String) -> void:
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.PANEL, 0.95), UITheme.GOLD, 2, 14, 4))
	var l := UITheme.label(text, "", 18)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size.x = 360
	box.add_child(l)
	_toasts.add_child(box)
	var t := box.create_tween()
	t.tween_interval(6.0)
	t.tween_property(box, "modulate:a", 0.0, 0.6)
	t.tween_callback(box.queue_free)


func open(name: String) -> void:
	back_to = current
	show_screen(name)


## The coop lobby: a run there starts on the host's word, the game's data
## must be ready first (as Play waits for it).
func _open_coop() -> void:
	if await _data_ready():
		open("multiplayer")


## The game's data warmed (View.warm), on the loading screen while it is not;
## false: another launch is already waiting for it.
func _data_ready(head := "Preparing the run…") -> bool:
	if View.world and View.world.progress < 1.0:
		if _launching:
			return false
		_launching = true
		var loader := _loader(tr(head))
		await _warm()
		loader.fade()
		_launching = false
	return true


func open_forge() -> void:
	_forge_from = current
	show_screen("forge")


func back() -> void:
	show_screen(back_to)


func open_pause() -> void:
	if current == "" and Run.active:
		show_screen("pause")


func resume() -> void:
	show_screen("")


func _unhandled_input(e: InputEvent) -> void:
	# Level up: 1, 2, 3 pick a card.
	if current == "levelup" and _cards_ready and e is InputEventKey and e.pressed and not e.echo \
			and e.keycode >= KEY_1 and e.keycode < KEY_1 + _level_box.get_child_count():
		get_viewport().set_input_as_handled()
		_level_box.get_child(e.keycode - KEY_1).pressed.emit()
		return
	var pause := e.is_action_pressed("pause")
	if not pause and not (e.is_action_pressed("ui_cancel") and current != ""):
		return
	get_viewport().set_input_as_handled()
	match current:
		"": open_pause()
		"pause": resume()
		"title", "end", "levelup": pass
		"characters": show_screen("title")
		"forge": show_screen(_forge_from)
		_: back()


# --- building blocks ---------------------------------------------------------

func _button(text: String, action: Callable, variation := "") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pressed.connect(action)
	return b


func _vbox(gap: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v


func _hbox(gap: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A "Label ...... value" row.
func _stat_row(name: String) -> Array:
	var row := _hbox(12)
	var l := UITheme.label(name, "", 18, UITheme.TEXT_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var v := UITheme.label("", "", 18)
	row.add_child(v)
	return [row, v]


## A full-rect margin container holding a screen's content.
func _margin(left: int, top: int, right: int, bottom: int) -> MarginContainer:
	var m := MarginContainer.new()
	for side in [["left", left], ["top", top], ["right", right], ["bottom", bottom]]:
		m.add_theme_constant_override("margin_" + side[0], side[1])
	return m


# --- title -------------------------------------------------------------------

var _title_gold: Label
var _title_play: Button  # "Play", or "Continue" a saved run (Profile.run)
var _title_profile: Button  # the character's name: its characters and account (the profile)
var _title_scrolls: Label
var _title_glow: Panel  # a gold aura around the forge button while blank scrolls wait
var _title_spell: Label
var _title_name: Label
var _title_spell_icon: TextureRect
var _title_stage: Control  # the name and spell, kept on the 3D mage


## Title menu over the living graveyard (View: the mage waiting right, the
## castle behind): the logo, Play, the spell forge and the menu on the left
## on a shade that keeps them readable, the character's name and spell around
## the 3D mage, the purse and account top right.
func _title() -> Control:
	var bg := Control.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shade := TextureRect.new()  # dark at the left edge, clear by the middle
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.3, 0.55])
	g.colors = PackedColorArray([Color(UITheme.INK, 0.9), Color(UITheme.INK, 0.7), Color(UITheme.INK, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(shade)

	# Around the 3D mage (placed on it every frame, _process): its name above,
	# the spell it starts the next run with under it.
	_title_stage = Control.new()
	_title_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(_title_stage)
	_title_name = UITheme.label("", "Header")
	_title_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # a name, not a string to translate
	_title_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_name.position = Vector2(-200, -60)
	_title_name.size = Vector2(400, 60)
	_title_stage.add_child(_title_name)
	var spell_box := CenterContainer.new()
	spell_box.position = Vector2(-240, 0)
	spell_box.size = Vector2(480, 64)
	spell_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spell_box.name = "Spell"
	_title_stage.add_child(spell_box)
	var plate := PanelContainer.new()
	plate.theme_type_variation = "Plate"
	spell_box.add_child(plate)
	var s_row := _hbox(10)
	plate.add_child(s_row)
	_title_spell_icon = UITheme.icon_rect(null, 40)
	_title_spell_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR  # a rendered spell (SpellIcon)
	s_row.add_child(_title_spell_icon)
	_title_spell = UITheme.label("", "", 22, UITheme.GOLD)
	s_row.add_child(_title_spell)

	var m := _margin(72, 56, 32, 28)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(m)
	var left := _vbox(12)
	left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.custom_minimum_size.x = 400
	m.add_child(left)
	var logo := TextureRect.new()
	logo.texture = preload("res://assets/ui/logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(420, 140)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.tooltip_text = "Octo Magic"
	left.add_child(logo)
	left.add_child(UITheme.label("Create your spells, combine them, survive the waves.", "", 22, UITheme.TEXT_DIM))
	var gap := Control.new()
	gap.custom_minimum_size.y = 24
	left.add_child(gap)

	var play := _button("Play", _play, "Primary")
	play.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # _refresh_title translates it
	_title_play = play
	play.custom_minimum_size.y = 76
	play.add_theme_font_size_override("font_size", 32)
	play.icon = UITheme.glyph("play", UITheme.ON_GOLD)
	play.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	play.add_theme_constant_override("h_separation", 0)
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Coop beside Play: the other way to start a run.
	var play_row := _hbox(12)
	play_row.add_child(play)
	var coop := _button("Coop", _open_coop)
	coop.alignment = HORIZONTAL_ALIGNMENT_CENTER
	coop.custom_minimum_size = Vector2(132, 76)
	play_row.add_child(coop)
	left.add_child(play_row)
	bg.set_meta("focus", play)
	var forge := _forge_button()
	# The blank scrolls count on a diagonal ribbon across the button's top
	# right corner (like Flutter's debug banner), clipped to a square there.
	var corner_clip := Control.new()
	corner_clip.clip_contents = true
	corner_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	corner_clip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	corner_clip.offset_left = -61
	corner_clip.offset_right = -5  # the button's drop shadow
	corner_clip.offset_bottom = 56
	forge.add_child(corner_clip)
	_title_scrolls = UITheme.label("", "", 16, UITheme.ON_GOLD)
	_title_scrolls.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # a number
	_title_scrolls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_scrolls.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_scrolls.size = Vector2(90, 22)
	_title_scrolls.pivot_offset = _title_scrolls.size / 2
	_title_scrolls.position = Vector2(56 - 17, 17) - _title_scrolls.size / 2  # centered on the corner's diagonal
	_title_scrolls.rotation = PI / 4
	var ribbon := StyleBoxFlat.new()
	ribbon.bg_color = UITheme.GOLD
	_title_scrolls.add_theme_stylebox_override("normal", ribbon)
	corner_clip.add_child(_title_scrolls)
	_title_glow = Panel.new()
	var aura := StyleBoxFlat.new()
	aura.bg_color = UITheme.GOLD
	aura.set_corner_radius_all(12)
	aura.shadow_color = Color(UITheme.GOLD, 0.6)
	aura.shadow_size = 16
	_title_glow.add_theme_stylebox_override("panel", aura)
	_title_glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title_glow.show_behind_parent = true
	_title_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	forge.add_child(_title_glow)
	var pulse := _title_glow.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	pulse.tween_property(_title_glow, "modulate:a", 0.35, 1.2)
	pulse.tween_property(_title_glow, "modulate:a", 1.0, 1.2)
	left.add_child(forge)
	# Three sections between runs, as tiles; the characters and account are
	# behind the mage's name (top right), Quit is an icon there.
	var sec_gap := Control.new()
	sec_gap.custom_minimum_size.y = 6
	left.add_child(sec_gap)
	left.add_child(UITheme.label("Between runs", "Caption"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	left.add_child(grid)
	for it in [["Shop", "Equipment, augments", UITheme.icon("gold"), open.bind("shop")],
			["Records", "Achievements, leaderboard", UITheme.glyph("trophy", UITheme.GOLD), open.bind("records")],
			["Options", "Sound, controls", UITheme.glyph("gear", UITheme.GOLD), open.bind("options")]]:
		grid.add_child(_tile(it[0], it[1], it[2], it[3]))
	left.add_child(_spacer())

	# Top right: the purse and the account.
	var corner := _hbox(12)
	corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	corner.offset_right = -32
	corner.offset_top = 28
	bg.add_child(corner)
	var purse := PanelContainer.new()
	purse.theme_type_variation = "Plate"
	var p_row := _hbox(8)
	purse.add_child(p_row)
	p_row.add_child(UITheme.icon_rect(UITheme.icon("gold"), 32))
	_title_gold = UITheme.label("", "", 22, UITheme.GOLD)
	p_row.add_child(_title_gold)
	corner.add_child(purse)
	var intro := _button("Intro", func(): if await _data_ready("Loading…"): play_intro())  # its voices and the graveyard: the data pack
	intro.icon = UITheme.glyph("play", UITheme.TEXT_DIM)
	corner.add_child(intro)
	_title_profile = _button("", func(): open("characters" if Online.logged_in() else "account"))
	_title_profile.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # the character's name
	_title_profile.icon = UITheme.glyph("user", UITheme.TEXT_DIM)
	_title_profile.tooltip_text = "Profile"
	corner.add_child(_title_profile)
	if not OS.has_feature("web"):
		var quit := _button("", get_tree().quit)
		quit.icon = UITheme.glyph("quit", UITheme.TEXT_DIM)
		quit.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		quit.custom_minimum_size = Vector2(56, 0)
		quit.tooltip_text = "Quit"
		corner.add_child(quit)
	return bg


## A full screen backdrop: the painted graveyard at night (tools/paint_ui.py),
## dark on the menus' side, lit by `light`.
func _backdrop(light: Color) -> TextureRect:
	var paint := TextureRect.new()
	paint.texture = preload("res://assets/ui/title_bg.jpg")
	paint.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	paint.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	paint.self_modulate = light
	paint.mouse_filter = Control.MOUSE_FILTER_STOP  # like a screen: no click to the world behind
	return paint


## A title menu section: a tall button with an icon, its name and what is in it.
func _tile(name: String, sub: String, tex: Texture2D, action: Callable) -> Button:
	var b := _button("", action)
	b.custom_minimum_size = Vector2(0, 150)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Right and bottom also clear the button's drop shadow (5) and bottom bevel (4).
	var m := _margin(14, 12, 19, 22)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(m)
	var col := _vbox(4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(col)
	var box := UITheme.icon_box(tex, 44, UITheme.RIM)
	box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(box)
	col.add_child(_spacer())
	col.add_child(UITheme.label(name, "", 20))
	col.add_child(UITheme.label(sub, "", 14, UITheme.TEXT_DIM))
	return b


## The way to the spell forge, the heart of the game: a big parchment-red button.
func _forge_button() -> Button:
	var b := _button("Spell forge", open_forge)
	b.custom_minimum_size.y = 64
	b.add_theme_font_override("font", UITheme.PARCHMENT)
	b.add_theme_font_size_override("font_size", 30)
	b.icon = UITheme.icon("scroll")
	b.expand_icon = false
	_paint_forge(b, false)
	return b


## The forge button's plate: sealing-wax red, or a plain grey one when `idle`
## (no blank scroll: it still opens the forge).
func _paint_forge(b: Button, idle: bool) -> void:
	var plate := "button" if idle else "primary"
	var tint := Color.WHITE if idle else Color(0.95, 0.42, 0.3)  # the gold plate as sealing-wax red copper
	b.add_theme_stylebox_override("normal", UITheme.painted(plate, 12, tint))
	b.add_theme_stylebox_override("hover", UITheme.painted(plate, 12, tint * UITheme.LIT))
	b.add_theme_stylebox_override("pressed", UITheme.painted(plate, 12, tint * UITheme.PRESSED, 3))
	for c in ["font_color", "font_focus_color"]:
		b.add_theme_color_override(c, UITheme.TEXT_DIM if idle else UITheme.PARCH_LIGHT)
	b.add_theme_color_override("icon_normal_color", Color(1, 1, 1, 0.5) if idle else Color.WHITE)


func _refresh_title() -> void:
	if not _title_gold:
		return
	UITheme.count(_title_gold, Profile.gold)
	var w := int(Profile.run.get("wave", -1)) + 1
	_title_play.text = tr("Continue · wave %d") % w if w > 0 else tr("Play")
	var spell: Dictionary = Profile.equipped_spells().primary
	_title_spell.text = Spell.label(spell)
	_title_name.text = Online.character_name()
	_title_profile.text = Online.character_name()
	_title_spell_icon.texture = preload("res://ui/hud.gd")._icon(spell)
	var n: int = Profile.blank_scrolls
	_title_scrolls.text = str(n)
	_title_scrolls.visible = n > 0
	_title_glow.visible = n > 0
	_paint_forge(_title_scrolls.get_parent().get_parent(), not n)


# --- records (achievements, leaderboard, stats) ---------------------------------------

## A centered panel: header, then an extra control, then [label, callable] buttons.
func _menu(title: String, buttons: Array, extra: Control = null) -> Control:
	var center := CenterContainer.new()
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := _vbox(16)
	panel.add_child(box)
	var head := UITheme.label(title, "Header")
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	box.add_child(UITheme.divider())
	if extra:
		box.add_child(extra)
	for b in buttons:
		var btn := _button(b[0], b[1])
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.custom_minimum_size.x = 320
		btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(btn)
		if not center.has_meta("focus"):
			center.set_meta("focus", btn)
	return center


const RECORDS := ["Achievements", "Leaderboard", "Stats"]

var _records_tab := "Achievements"
var _records_text: Label


## Records: achievements, leaderboard and the profile's stats, in tabs, the
## shown one in a sunken box refreshed each time it is shown.
func _records_screen() -> Control:
	var box := _vbox(12)
	var tabs := _hbox(8)
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(tabs)
	var group := ButtonGroup.new()
	for t in RECORDS:
		var b := Button.new()
		b.text = t
		b.theme_type_variation = "Tab"
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = t == _records_tab
		b.pressed.connect(func():
			_records_tab = t
			_refresh_records())
		tabs.add_child(b)
	var well := PanelContainer.new()
	well.theme_type_variation = "Well"
	well.custom_minimum_size = Vector2(720, 380)  # the tallest tab (achievements): no jump between tabs
	_records_text = UITheme.label("", "", 18)
	well.add_child(_records_text)
	box.add_child(well)
	var c := _menu("Records", [["Back", back]], box)
	c.set_meta("focus", tabs.get_child(0))
	c.visibility_changed.connect(_refresh_records)
	return c


func _refresh_records() -> void:
	var text: Callable = {"Achievements": _achievements_text, "Leaderboard": _scores_text, "Stats": _stats_text}[_records_tab]
	_records_text.text = text.call()


func _stats_text() -> String:
	var lines := []
	for k in [["kills", "Enemies defeated"], ["bosses", "Bosses defeated"], ["best_wave", "Best wave"],
			["best_level", "Best level"], ["gold_total", "Gold earned"], ["scrolls", "Scrolls found"], ["runs", "Runs played"]]:
		lines.append(tr("%s: %s") % [tr(k[1]), str(Profile.stats.get(k[0], 0))])
	return "\n".join(lines)


func _achievements_text() -> String:
	var lines := []
	for id in Profile.ACHIEVEMENTS:
		var a: Dictionary = Profile.ACHIEVEMENTS[id]
		var have: int = mini(Profile.stats.get(a.stat, 0), a.goal)
		lines.append("%s  %s · %s%s" % ["✔" if Profile.achievements.has(id) else "·", tr(a.name), tr(a.desc),
			"" if Profile.achievements.has(id) else "  (%d/%d)" % [have, a.goal]])
	return "\n".join(lines)


func _scores_text() -> String:
	var lines := []
	for i in Profile.scores.size():
		var r: Dictionary = Profile.scores[i]
		lines.append(tr("%2d.  %6d pts   wave %d, level %d, %d enemies   %s") % [i + 1, r.score, r.wave,
			r.level, r.kills, Time.get_date_string_from_unix_time(r.time)])
	return "\n".join(lines) if lines else tr("No score yet: start a run!")


# --- pause -------------------------------------------------------------------

var _pause_rows := {}  # "wave", "level", "kills", "gold", "scrolls" -> value Label
var _pause_note: Label  # forge news
var _pause_picks: HFlowContainer
var _pause_quit: Button  # solo only
var _pause_levels := {}  # Run.levels shown in _pause_picks


## Pause: menu and run summary (nothing is bought in a run: the shop is
## between runs).
func _pause_screen() -> Control:
	var center := CenterContainer.new()
	var panel := PanelContainer.new()
	center.add_child(panel)
	var left := _vbox(14)
	left.custom_minimum_size.x = 340
	panel.add_child(left)
	var head := UITheme.label("Pause", "Header")
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(head)
	left.add_child(UITheme.divider(300))
	var resume_b := _button("Resume", resume, "Primary")
	left.add_child(resume_b)
	center.set_meta("focus", resume_b)
	left.add_child(_button("Options", open.bind("options")))
	_pause_quit = _button("Save and quit", _quit_run)
	left.add_child(_pause_quit)
	_pause_abandon = _button("Abandon run", main.abandon_run, "Danger")
	left.add_child(_pause_abandon)
	var well := PanelContainer.new()
	well.theme_type_variation = "Well"
	var sum := _vbox(10)
	well.add_child(sum)
	for k in [["wave", "Wave"], ["level", "Level"], ["kills", "Enemies defeated"], ["gold", "Gold"], ["scrolls", "Scrolls found"]]:
		var r := _stat_row(k[1])
		sum.add_child(r[0])
		_pause_rows[k[0]] = r[1]
	_pause_note = UITheme.label("", "", 14, UITheme.TEXT_DIM)
	_pause_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	sum.add_child(_pause_note)
	sum.add_child(UITheme.label("Upgrades taken", "Caption"))
	_pause_picks = HFlowContainer.new()
	_pause_picks.add_theme_constant_override("h_separation", 6)
	_pause_picks.add_theme_constant_override("v_separation", 6)
	sum.add_child(_pause_picks)
	left.add_child(well)
	return center


func _refresh_pause() -> void:
	_pause_quit.visible = main.solo() and not main.tutorial
	_pause_abandon.text = "Skip the tutorial" if main.tutorial else "Abandon run"
	_pause_rows.wave.text = str(Run.wave)
	_pause_rows.level.text = str(Run.level)
	_pause_rows.kills.text = str(Run.kills)
	_pause_rows.gold.text = str(Run.gold)
	_pause_rows.scrolls.text = str(Run.scrolls)
	_pause_note.text = main.forge_note
	_pause_note.visible = main.forge_note != ""
	if _pause_levels != Run.levels:  # Run.changed fires on every kill
		_pause_levels = Run.levels.duplicate()
		for c in _pause_picks.get_children():
			c.queue_free()
		_skill_icons(_pause_picks, 40)


## The run's skills in `box`, icons of `size` px, their name, level and
## effect as a tooltip.
func _skill_icons(box: Control, size: int) -> void:
	for id in Run.levels:
		var icon := UITheme.icon_box(UITheme.icon(Run.list[id].get("icon", "up_" + id)), size, UITheme.RIM)
		var u: Dictionary = Run.list[id]
		icon.tooltip_text = "%s\n%s" % [Upgrades.title(u, Run.levels[id]), Upgrades.describe(u, Run.levels[id])]  # the total
		icon.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # already translated
		icon.mouse_filter = Control.MOUSE_FILTER_PASS
		box.add_child(icon)


# --- level up ----------------------------------------------------------------

const LEVEL_UP_TIME_SCALE := 0.05  # solo: the world crawls while the player picks
const LEVEL_UP_RECOVER := 1.5  # seconds (real time) back to full speed after the pick
const LEVEL_UP_FADE := 0.5  # seconds (real time) the choice fades in, cards locked meanwhile
## Per grimoire: its name, hue, icon and what its cards offer.
const GRIMOIRES := {"hero": ["Red grimoire", Color("#ff6b5a"), "drop_grimoire_hero", "Pick a hero skill: it goes up one level"],
	"spell": ["Blue grimoire", Color("#5aa8ff"), "drop_grimoire_spell", "Pick a spell skill: it goes up one level"]}

var _level_box: HBoxContainer
var _level_title: Label
var _level_more: Label
var _level_icon: TextureRect  # the grimoire's
var _level_sub: Label
var _level_hint: Label  # keys and mouse: how to pick
var _cards_ready := false  # the choice fully shown: a click meant for a spell can't pick a card
var _arm_tween: Tween


func _levelup_screen() -> Control:
	var c := CenterContainer.new()
	var box := _vbox(10)
	c.add_child(box)
	_level_icon = UITheme.icon_rect(null, 64)
	_level_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(_level_icon)
	_level_title = UITheme.label("", "Header")
	_level_title.add_theme_font_size_override("font_size", 56)
	_level_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_level_title)
	_level_sub = UITheme.label("", "", 20, UITheme.TEXT)  # over the dimmed, still bright world
	_level_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(UITheme.divider(420))
	box.add_child(_level_sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 18
	box.add_child(gap)
	_level_box = _hbox(28)
	_level_box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_level_box)
	gap = Control.new()
	gap.custom_minimum_size.y = 40  # room for the cards' key badges
	box.add_child(gap)
	var hints := _hbox(22)
	hints.alignment = BoxContainer.ALIGNMENT_CENTER
	_level_hint = UITheme.label("1 · 2 · 3 or click to pick", "Caption")
	hints.add_child(_level_hint)
	_level_more = UITheme.label("", "", 16, UITheme.GOLD)
	hints.add_child(_level_more)
	box.add_child(hints)
	return c


func _show_level_up(offers: Array) -> void:
	for c in _level_box.get_children():  # not free(): a pressed button is mid-signal
		_level_box.remove_child(c)
		c.queue_free()
	var g: Array = GRIMOIRES[Run.pending[0]]
	_level_title.text = tr(g[0])
	_level_title.add_theme_color_override("font_color", g[1])
	_level_icon.texture = UITheme.icon(g[2])
	_level_sub.text = tr(g[3])
	_cards_ready = false
	for i in offers.size():
		var o: Dictionary = offers[i]
		var u: Dictionary = Run.list[o.id]
		var b := _button("", func():
			if not _cards_ready:  # gamepad/keyboard accept on the focused card
				return
			var more := Run.choose(i)
			main.send_loadout(false)
			if not more:
				show_screen(""))
		b.theme_type_variation = "Card"
		b.custom_minimum_size = Vector2(264, 372)
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE  # until _arm_cards: no press can start on it
		var glow := Panel.new()  # gold halo, lit by _arm_cards
		var gs := UITheme.flat(Color.TRANSPARENT, UITheme.GOLD, 3, 0, 0)
		gs.draw_center = false
		gs.set_corner_radius_all(10)
		gs.shadow_color = Color(UITheme.GOLD, 0.7)
		gs.shadow_size = 18
		gs.set_expand_margin_all(4)
		glow.add_theme_stylebox_override("panel", gs)
		glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.show_behind_parent = true
		glow.modulate.a = 0.0
		glow.name = "Glow"
		b.add_child(glow)
		var m := _margin(20, 26, 20, 30)
		m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(m)
		var card := _vbox(12)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		m.add_child(card)
		b.self_modulate = g[1].lerp(Color.WHITE, 0.4)  # the card's frame takes the grimoire's hue
		# The skill's icon in a round medallion.
		var medal := PanelContainer.new()
		var ms := UITheme.flat(UITheme.INK, UITheme.OUTLINE, 3, 0, 0)
		ms.set_corner_radius_all(60)
		medal.add_theme_stylebox_override("panel", ms)
		medal.custom_minimum_size = Vector2(120, 120)
		medal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon := UITheme.icon_rect(UITheme.icon(u.get("icon", "up_" + o.id)), 76)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		medal.add_child(icon)
		card.add_child(medal)
		for line in [[Upgrades.title(u, o.level), 28, g[1].lerp(Color.WHITE, 0.3), true],
				[Upgrades.describe(u), 19, UITheme.TEXT, false]]:
			var l := UITheme.label(line[0], "", line[1], line[2])
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.autowrap_mode = TextServer.AUTOWRAP_WORD
			if line[3]:
				l.add_theme_font_override("font", UITheme.BODY_BOLD)
			card.add_child(l)
		card.add_child(_spacer())
		card.add_child(_level_pips(u.max, o.level, g[1]))
		# The key that picks it, on the card's bottom edge.
		var num := PanelContainer.new()
		num.add_theme_stylebox_override("panel", UITheme.flat(UITheme.BUTTON, UITheme.OUTLINE, 3, 0, 3))
		num.custom_minimum_size = Vector2(40, 40)
		num.mouse_filter = Control.MOUSE_FILTER_IGNORE
		num.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		num.offset_left = -20
		num.offset_right = 20
		num.offset_top = -20
		num.offset_bottom = 20
		var n := UITheme.label(str(i + 1), "", 18)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		n.add_theme_font_override("font", UITheme.BODY_BOLD)
		num.add_child(n)
		b.add_child(num)
		_level_box.add_child(b)
		_deal(b, i)
	screens.levelup.set_meta("focus", _level_box.get_child(0))
	show_screen("levelup")
	Sfx.play("level_up")
	if _arm_tween:
		_arm_tween.kill()
	_arm_tween = create_tween().set_ignore_time_scale()
	_arm_tween.tween_interval(LEVEL_UP_FADE)
	_arm_tween.tween_callback(_arm_cards)


## Card `i` is dealt: it turns face up and swells into place, one after the
## other, all done before the choice is armed (LEVEL_UP_FADE).
func _deal(card: Control, i: int) -> void:
	card.resized.connect(func(): card.pivot_offset = card.size / 2)
	card.scale = Vector2(0.05, 0.8)
	card.modulate.a = 0.0
	var tw := card.create_tween().set_ignore_time_scale().set_parallel()
	var at := 0.05 + i * 0.08
	tw.tween_property(card, "modulate:a", 1.0, 0.12).set_delay(at)
	tw.tween_property(card, "scale", Vector2.ONE, 0.3).set_delay(at).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## A skill's levels as pips: the ones it has in gold, the one this card gives
## in the grimoire's hue, the rest empty; a one-level skill says so instead.
func _level_pips(max_level: int, level: int, hue: Color) -> Control:
	if max_level == 1:
		var one := UITheme.label("Single level", "Caption")
		one.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return one
	var row := _hbox(5)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in max_level:
		var pip := Panel.new()
		var color := UITheme.GOLD if k < level - 1 else hue if k == level - 1 else UITheme.INK
		pip.add_theme_stylebox_override("panel", UITheme.flat(color, UITheme.OUTLINE, 2, 0, 0))
		pip.custom_minimum_size = Vector2(14, 14)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(pip)
	return row


## The choice is fully opaque: the cards take clicks and light their gold halo.
func _arm_cards() -> void:
	_cards_ready = true
	var tw := create_tween().set_ignore_time_scale().set_parallel()
	for b in _level_box.get_children():
		b.mouse_filter = Control.MOUSE_FILTER_STOP
		tw.tween_property(b.get_node("Glow"), "modulate:a", 1.0, 0.25)


## Solo level-up: time almost stops while the halo blooms, then eases back to
## normal once the last upgrade is picked. Coop keeps the shared clock.
func _slow_time(name: String) -> void:
	Staging.release()
	if _time_tween:
		_time_tween.kill()
	if name not in ["", "levelup"] or (name == "" and not _halo.visible):
		Engine.time_scale = 1.0
		_halo.hide()
		return
	var tw := create_tween().set_ignore_time_scale().set_parallel()
	_time_tween = tw
	if name == "levelup":
		_halo.show()
		_halo.scale = Vector2(0.3, 0.3)
		_halo.modulate.a = 0.0
		tw.tween_property(_halo, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_halo, "modulate:a", 1.0, 0.3)
		if main.solo():
			tw.tween_property(Engine, "time_scale", LEVEL_UP_TIME_SCALE, 0.3).set_ease(Tween.EASE_OUT)
	else:  # the last pick made
		tw.tween_property(_halo, "modulate:a", 0.0, 0.4)
		tw.tween_property(Engine, "time_scale", 1.0, LEVEL_UP_RECOVER).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(_halo.hide)


## A warm radial glow, centred on the screen (the camera follows the mage).
func _make_halo() -> TextureRect:
	var h := _glow(Color(UITheme.GOLD_LIGHT, 0.9), Color(UITheme.GOLD, 0.55))
	add_screen(h)
	h.resized.connect(func(): h.pivot_offset = h.size / 2)
	return h


## A radial glow of `core`, through `mid`, to nothing; added light.
func _glow(core: Color, mid := Color.TRANSPARENT) -> TextureRect:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 0.9])
	g.colors = PackedColorArray([core, mid if mid.a > 0 else Color(core, core.a / 3), Color(core, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	var h := TextureRect.new()
	h.texture = tex
	h.stretch_mode = TextureRect.STRETCH_SCALE
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	h.material = mat
	return h


# --- end of run --------------------------------------------------------------

var _end_sub: Label
var _end_tiles := {}  # "wave", "level", "kills", "score" -> value Label
var _end_score_name: Label
var _end_gold: Label
var _end_scrolls: Label
var _end_news: VBoxContainer
var _end_card: PanelContainer
var _end_picks: HFlowContainer
var _end_again: Button


## End of run, full screen: what the run was worth, then the way back (again,
## the forge for the scrolls, the main menu).
func _end_screen() -> Control:
	var bg := _backdrop(Color(0.35, 0.35, 0.45))  # dimmed: the figures stand out
	var m := _margin(64, 40, 64, 40)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.add_child(m)
	var col := _vbox(18)
	m.add_child(col)
	var head := UITheme.label("End of run", "Header")
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_theme_font_size_override("font_size", 56)
	col.add_child(head)
	_end_sub = UITheme.label("", "", 22, UITheme.TEXT_DIM)
	_end_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(UITheme.divider(480))
	col.add_child(_end_sub)
	# the run's figures on the left, its news (achievements) on the
	# right in a card that scrolls: a long list no longer pushes the buttons off
	var body := _hbox(24)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	var stats := _vbox(18)
	stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(stats)
	_end_card = PanelContainer.new()
	_end_card.theme_type_variation = "Well"
	_end_card.custom_minimum_size.x = 360
	body.add_child(_end_card)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_end_card.add_child(scroll)
	_end_news = _vbox(10)
	_end_news.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_end_news)
	var outer := col
	col = stats
	var tiles := _hbox(14)
	col.add_child(tiles)
	for k in [["wave", "Wave reached"], ["level", "Level"], ["kills", "Enemies defeated"], ["bosses", "Bosses defeated"], ["score", "Score"]]:
		var tile := PanelContainer.new()
		tile.theme_type_variation = "Tile"
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := _vbox(0)
		tile.add_child(v)
		var name := UITheme.label(k[1], "Caption")
		name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(name)
		var value := UITheme.label("", "Big")
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(value)
		_end_tiles[k[0]] = value
		if k[0] == "score":
			_end_score_name = name
		tiles.add_child(tile)
	var gains := PanelContainer.new()
	gains.theme_type_variation = "Tile"
	var g_row := _hbox(48)
	g_row.alignment = BoxContainer.ALIGNMENT_CENTER
	gains.add_child(g_row)
	for g in [["gold", true], ["scroll", false]]:
		var r := _hbox(8)
		r.add_child(UITheme.icon_rect(UITheme.icon(g[0]), 32))
		var l := UITheme.label("", "", 22, UITheme.GOLD if g[1] else UITheme.TEXT)
		r.add_child(l)
		g_row.add_child(r)
		if g[1]:
			_end_gold = l
		else:
			_end_scrolls = l
	col.add_child(gains)
	var cap := UITheme.label("Upgrades taken", "Caption")
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(cap)
	_end_picks = HFlowContainer.new()
	_end_picks.alignment = FlowContainer.ALIGNMENT_CENTER
	_end_picks.add_theme_constant_override("h_separation", 6)
	_end_picks.add_theme_constant_override("v_separation", 6)
	col.add_child(_end_picks)
	col = outer  # the buttons: under body, always on screen
	var buttons := _hbox(24)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_end_again = _button("Play again", _play, "Primary")
	buttons.add_child(_end_again)
	buttons.add_child(_forge_button())
	var menu := _button("Main menu", _to_title)
	buttons.add_child(menu)
	for b in [_end_again, menu]:
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size.x = 240
	col.add_child(buttons)
	bg.set_meta("focus", _end_again)
	return bg


func _news(color: Color, head: String, text: String) -> void:
	var row := _hbox(10)
	var dot := ColorRect.new()
	dot.color = color
	dot.custom_minimum_size = Vector2(12, 12)
	dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(dot)
	var lines := _vbox(0)
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lines)
	if head:
		lines.add_child(UITheme.label(head, "", 16, color))
	var l := UITheme.label(text, "", 18)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lines.add_child(l)
	_end_news.add_child(row)
	_end_card.show()


func _on_run_ended() -> void:
	var r: Dictionary = main.last_run
	_end_sub.text = tr("The octo-mage fell at wave %d.") % r.wave
	for k in ["wave", "level", "kills", "bosses", "score"]:  # the run's worth adds up
		UITheme.count(_end_tiles[k], r[k], "%d", 0, 1.2)
	var best: bool = not Profile.scores.is_empty() and r.score > 0 and r.score >= Profile.scores[0].score
	_end_score_name.text = tr("Score · record!") if best else "Score"
	_end_tiles.score.add_theme_color_override("font_color", UITheme.GOLD if best else UITheme.TEXT)
	UITheme.count(_end_gold, r.gold, tr("+%d gold"), 0, 1.4)
	UITheme.count(_end_scrolls, r.scrolls, tr("+%d scroll(s)"), 0, 1.4)
	for c in _end_news.get_children():
		c.queue_free()
	_end_card.hide()  # shown back by the first _news
	for c in _end_picks.get_children():
		c.queue_free()
	_skill_icons(_end_picks, 48)
	for id in r.reached:
		_news(UITheme.GOLD, tr("Achievement:"), tr(Profile.ACHIEVEMENTS[id].name))
	if not multiplayer.is_server():
		_news(UITheme.TEXT_DIM, "", tr("In coop, only the host starts a new run."))
	_end_again.disabled = not multiplayer.is_server()  # "Play again": the host restarts
	show_screen("end")


var _launching := false  # preparing the graveyard, or the menu fading out on Play (and the data warming)
var _menu_load: Control  # _menu_bar while the data warms


## The HUD shows on run_started (in coop only the host starts the run).
## The first Play starts with the tutorial (Tutorial.due), then the run;
## `tutorial`: replayed from the options, back to the menu after it.
## The menu fades out, then the run starts: the camera glides from the
## title's view down to the mage's (View.TITLE_BLEND). The map and the
## monsters' shaders are ready since launch (_prepare).
func _play(tutorial := false) -> void:
	if not Online.can_play():
		show_screen("title")
		return
	if _launching:  # still preparing, or a second click while the menu fades
		return
	_launching = true
	var title: Control = screens.title
	if title.visible:
		await title.create_tween().set_ignore_time_scale().tween_property(title, "modulate:a", 0.0, TITLE_FADE).finished
	if View.world and View.world.progress < 1.0:  # the game's data still warming behind the menus: in full, until done
		var loader := _loader(tr("Preparing the run…"))
		await _warm()
		loader.fade()
	_launching = false
	if tutorial or (Profile.run.is_empty() and Tutorial.due()):
		_tutorial = Tutorial.new()
		_tutorial.main = main
		_tutorial.hud = hud
		_tutorial.then_play = not tutorial
		_tutorial.hide()  # shown with the HUD
		_tutorial.finished.connect(_end_tutorial)
		root.add_child(_tutorial)
		root.move_child(_tutorial, hud.get_index() + 1)
		main.start_tutorial(_tutorial)
	elif Profile.run.is_empty():
		main.start_run()
	else:
		main.resume_run()


## At launch, under the loading screen: only the graveyard, the title's
## backdrop (Main.ensure_map); the monsters, shots and spells warm behind the
## menus (View.warm), shown by a thin bar at their bottom (_menu_bar). The
## first launch's intro waits for them all, on the loading screen.
func _prepare() -> void:
	_launching = true
	var loader := _loader(tr("Loading…"))
	for i in 2:  # painted before the work starts
		await get_tree().process_frame
	main.ensure_map()  # starts View.warm
	_menu_bar()
	var intro: bool = not Settings.get_value("general", "intro_seen", false) and DisplayServer.get_name() != "headless"
	if intro:
		await _warm()
	_launching = false
	if intro:
		play_intro()  # the first launch, everything ready
	loader.fade()


## Until View.warm is done (at once when it is).
func _warm() -> void:
	if View.world and View.world.progress < 1.0:
		await View.world.warmed


## The thin bar at the bottom of the menus while the game's data warms
## (View.warm), with what is under way; gone once warmed.
func _menu_bar() -> void:
	if not View.world or View.world.progress >= 1.0:
		return
	var bar := Control.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -34
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := ProgressBar.new()
	fill.show_percentage = false
	fill.max_value = 1.0
	fill.step = 0.0
	fill.add_theme_stylebox_override("fill", UITheme.fill(UITheme.GOLD))
	fill.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	fill.offset_top = -6
	bar.add_child(fill)
	var what := UITheme.label("", "Caption", 14)
	what.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	what.offset_left = 16
	what.offset_right = -16
	bar.add_child(what)
	root.add_child(bar)
	var show := func(t: String):
		fill.value = View.world.progress
		what.text = tr("Loading the game · %d %%") % roundi(View.world.progress * 100.0) + ("  ·  " + t if t else "")
	show.call("")
	View.world.loading.connect(show)
	View.world.warmed.connect(bar.queue_free)
	_menu_load = bar
	bar.visible = current != ""


## The tutorial is over (done or skipped): not shown again on this device;
## then the first run, or the menu when it was replayed.
func _end_tutorial() -> void:
	var then_play: bool = _tutorial.then_play
	Settings.set_value("general", Tutorial.DONE_KEY, true)
	Settings.save()
	_tutorial.queue_free()
	_tutorial = null
	main.quit_run()
	if then_play:
		_play()
	else:
		show_screen("title")


## The loading screen titled `head`, above every screen until it fades
## (Loader.fade).
func _loader(head: String) -> Loader:
	var l := Loader.new()
	l.head = head
	l.theme = root.theme
	var top := CanvasLayer.new()  # above every screen and the HUD's own layers
	top.layer = 100
	top.add_child(l)
	add_child(top)
	l.tree_exited.connect(top.queue_free)
	return l


## Solo: the run is kept as it was at the start of the wave, Play continues it.
func _quit_run() -> void:
	main.quit_run()
	show_screen("title")


func _to_title() -> void:
	main.leave()
	show_screen("title")


## Twin-stick touch controls, drawn where the fingers are (game/player.gd reads
## the touches). Shown on touch screens only, in screen pixels.
class TouchSticks extends Control:
	var main: Node

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if not DisplayServer.is_touchscreen_available():
			return
		var player: Node2D = main.local_player()
		if not player:
			return
		var r: float = player.STICK_RANGE
		for pair in [[player._touch_move, Vector2(0.15, 0.78)], [player._touch_aim, Vector2(0.85, 0.78)]]:
			var base: Vector2 = size * pair[1]
			var knob := base
			for k in pair[0]:
				base = pair[0][k][0]
				knob = base + (pair[0][k][1] - base).limit_length(r)
			draw_circle(base, r, Color(1, 1, 1, 0.08))
			draw_arc(base, r, 0.0, TAU, 48, Color(UITheme.GOLD, 0.5), 3.0, true)
			draw_circle(knob, r * 0.35, Color(UITheme.TEXT, 0.35))


## The loading screen: the octo-mage, a big bar of the game's data being
## prepared (View.warm), what is under way and every step, ticked once done.
class Loader extends ColorRect:
	var head := ""
	var _bar := ProgressBar.new()
	var _pct := UITheme.label("", "Subheader")
	var _what := UITheme.label("", "", 22, UITheme.TEXT_DIM)
	var _steps := VBoxContainer.new()

	func _ready() -> void:
		color = UITheme.INK
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_CENTER)
		box.grow_horizontal = Control.GROW_DIRECTION_BOTH
		box.grow_vertical = Control.GROW_DIRECTION_BOTH
		box.add_theme_constant_override("separation", 18)
		add_child(box)
		var mage := UITheme.octo(190)
		mage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(mage)
		var title := UITheme.label(head, "Header")
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(title)
		_bar.custom_minimum_size = Vector2(920, 38)
		_bar.show_percentage = false
		_bar.max_value = 1.0
		_bar.step = 0.0
		_bar.add_theme_stylebox_override("fill", UITheme.fill(UITheme.GOLD))
		box.add_child(_bar)
		var row := HBoxContainer.new()
		_what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_what.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(_what)
		row.add_child(_pct)
		box.add_child(row)
		_steps.add_theme_constant_override("separation", 6)
		_steps.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(_steps)
		var names: Array = ["The graveyard"] + View.WARM_STEPS
		for n in names:
			var r := HBoxContainer.new()
			r.add_theme_constant_override("separation", 12)
			r.add_child(UITheme.icon_rect(null, 28))
			r.add_child(UITheme.label(tr(n), "", 24))
			_steps.add_child(r)
		if View.world:
			View.world.loading.connect(_show)
		_show(tr("The graveyard"))

	## `what`: the step's detail under way (View.loading).
	func _show(what: String) -> void:
		var w := View.world
		var at := w.step + 1 if w else 0  # the graveyard is step 0, built before warm starts
		_bar.value = w.progress if w else 0.0
		_pct.text = "%d %%" % roundi(_bar.value * 100.0)
		_what.text = what if what else tr("Ready")
		for i in _steps.get_child_count():
			var r := _steps.get_child(i)
			var done := i < at or (w and w.progress >= 1.0)
			var c: Color = UITheme.GOOD if done else UITheme.GOLD if i == at else UITheme.TEXT_DIM
			r.get_child(0).texture = UITheme.glyph("check" if done else "next", c, 3) if done or i == at else null
			r.get_child(1).add_theme_color_override("font_color", c)

	## Fades out, then frees itself.
	func fade() -> void:
		if View.world and View.world.loading.is_connected(_show):
			View.world.loading.disconnect(_show)
		var tw := create_tween().set_ignore_time_scale()
		tw.tween_property(self, "modulate:a", 0.0, 0.6)
		tw.tween_callback(queue_free)
