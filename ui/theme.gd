extends RefCounted
## The shared "abyssal grimoire" Theme, over the 3D world: hand-painted frames
## (blackened iron and antique gold, 9-sliced: assets/ui, tools/paint_ui.py);
## deep ink-blue panels, slate-blue buttons, gold accent.
## Type variations:
## - Label: "Header" (screen title, manuscript font),
##   "Subheader" (section title), "Caption" (small dim text), "Big" (numbers).
## - PanelContainer: "Plate" (HUD), "Tile" (stat box), "Well" (sunken box),
##   "Parchment" (the forge's parchment), "Badge" (small light tag).
## - Panel: "Slot" (spell slot).
## - Button: "Primary" (gold), "Danger" (red text), "Card" (level-up card,
##   shop item), "SideTab" (toggle, gold when on), "Tab" (toggle, underlined).

const Player := preload("res://game/player.gd")
const INK := Color("#0b1220")  # backgrounds
const PANEL := Color("#14233a")
const PANEL_HI := Color("#1c3150")
const RIM := Color("#2a4468")
const BUTTON := Color("#22324d")
const BUTTON_HI := Color("#2b3f60")
const OUTLINE := Color("#05080f")
const GOLD := Color("#ffc94a")  # accent: titles, focus, gold
const GOLD_DIM := Color("#c8901c")
const GOLD_LIGHT := Color("#ffe08a")
const ON_GOLD := Color("#1a1206")  # text on gold
const TEXT := Color("#f3ead8")
const TEXT_DIM := Color("#9fb0c8")
const GOOD := Color("#8fe39b")
const BAD := Color("#ff9a8c")
const HP := Color("#e0433a")
const MANA := Color("#3f8cff")
const XP := Color("#ffc94a")
const PARCH := Color("#e8d6a8")
const PARCH_LIGHT := Color("#f4e7c4")
const PARCH_INK := Color("#2b1d0e")
const PARCH_BROWN := Color("#6e5428")
const PARCH_RED := Color("#5a2a12")
const SHADOW := Color(0, 0, 0, 0.55)
const RADIUS := 10  # px: the corners of panels and buttons
## A painted frame's light (StyleBoxTexture.modulate_color) by state.
const LIT := Color(1.25, 1.2, 1.1)
const PRESSED := Color(0.8, 0.8, 0.85)
const DIM := Color(0.6, 0.6, 0.7, 0.85)
const GOLD_TINT := Color(1.35, 1.1, 0.6)  # a silver frame gilded (chosen, equipped)
const CORNER := 0.2  # of a painted frame's width: its 9-patch corners (tools/paint_ui.py)

## Fonts (assets/fonts, SIL OFL): Fredoka, a smooth rounded sans, for the whole
## game; Uncial Antiqua, an old manuscript hand, for titles and what is
## written on scrolls. Neither has Greek: EB Garamond fills in (πῦρ, ...).
## (Almendra stays for the website, web/style.css.)
const GREEK: FontFile = preload("res://assets/fonts/EBGaramond.ttf")
const BODY_FILE: FontFile = preload("res://assets/fonts/Fredoka.ttf")
const PARCHMENT: FontFile = preload("res://assets/fonts/UncialAntiqua-Regular.ttf")
static var BODY := _weight(500)
static var BODY_BOLD := _weight(700)

## Small vector glyphs (SVG, 24x24 view box) for buttons, where no 3D icon fits;
## "C" is replaced by the color.
const GLYPHS := {
	"back": '<path d="M19 12H5M11 5l-7 7 7 7" fill="none" stroke="C" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>',
	"next": '<path d="M5 12h14M13 5l7 7-7 7" fill="none" stroke="C" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>',
	"play": '<path d="M7 4.5v15l12.5-7.5z" fill="C" stroke="C" stroke-width="2" stroke-linejoin="round"/>',
	"pause": '<rect x="5.5" y="4" width="4.5" height="16" rx="1.5" fill="C"/><rect x="14" y="4" width="4.5" height="16" rx="1.5" fill="C"/>',
	"check": '<path d="M4 12.5l5 5L20 6.5" fill="none" stroke="C" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"/>',
	"copy": '<g fill="none" stroke="C" stroke-width="2.4" stroke-linejoin="round"><rect x="8.5" y="8.5" width="12" height="12" rx="2"/><path d="M15.5 8.5V5.5a2 2 0 0 0-2-2h-8a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h3"/></g>',
	"user": '<circle cx="12" cy="7.5" r="4.5" fill="C"/><path d="M3.5 21.5a8.5 7.5 0 0 1 17 0z" fill="C"/>',
	"quit": '<path d="M10 3.5H6a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2h4M15 7.5l4.5 4.5-4.5 4.5M19 12H9.5" fill="none" stroke="C" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>',
	"trophy": '<path d="M6.5 3h11v6a5.5 5.5 0 0 1-11 0z" fill="C"/><path d="M6.5 5.5H3.5a3.5 3.5 0 0 0 3.5 4.5M17.5 5.5h3a3.5 3.5 0 0 1-3.5 4.5M12 14.5v4M7.5 21h9" fill="none" stroke="C" stroke-width="2.4" stroke-linecap="round"/>',
	"gear": '<g fill="none" stroke="C"><circle cx="12" cy="12" r="5.6" stroke-width="4"/><path d="M12 1.5v5M12 17.5v5M1.5 12h5M17.5 12h5M4.6 4.6l3.5 3.5M15.9 15.9l3.5 3.5M4.6 19.4l3.5-3.5M15.9 8.1l3.5-3.5" stroke-width="4.2"/></g>',
}


static func make() -> Theme:
	for f in [BODY_FILE, PARCHMENT]:
		f.fallbacks = [GREEK]
	var t := Theme.new()
	t.default_font = BODY
	t.default_font_size = 20

	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", SHADOW)
	t.set_constant("shadow_offset_x", "Label", 2)
	t.set_constant("shadow_offset_y", "Label", 2)
	_label(t, "Header", PARCHMENT, 46, GOLD, 4)
	_label(t, "Subheader", BODY_BOLD, 28, GOLD, 3)
	_label(t, "Big", BODY_BOLD, 40, TEXT, 3)
	t.set_type_variation("Caption", "Label")
	t.set_font_size("font_size", "Caption", 16)
	t.set_color("font_color", "Caption", TEXT_DIM)

	# Painted frames (assets/ui, tools/paint_ui.py), 9-sliced; the states of a
	# button are its painting lit or dimmed, the content sunk when pressed.
	t.set_stylebox("panel", "PanelContainer", painted("panel", 28))
	t.set_stylebox("panel", "Panel", painted("panel", 0))
	t.set_type_variation("Plate", "PanelContainer")
	t.set_stylebox("panel", "Plate", painted("button", 10, Color(0.85, 0.85, 0.9, 0.95)))
	t.set_type_variation("Tile", "PanelContainer")
	t.set_stylebox("panel", "Tile", painted("well", 14, Color(1.25, 1.25, 1.35)))
	t.set_type_variation("Well", "PanelContainer")
	t.set_stylebox("panel", "Well", painted("well", 14))
	t.set_type_variation("Parchment", "PanelContainer")
	t.set_stylebox("panel", "Parchment", frame({"rings": [[OUTLINE, 4], [Color("#cdb47c"), 4], [PARCH, 4],
		[Color("#a9884a"), 2]], "bg": PARCH, "drop": 6}, 30))
	t.set_type_variation("Badge", "PanelContainer")
	t.set_stylebox("panel", "Badge", flat(TEXT, OUTLINE, 2, 6, 0))
	t.set_type_variation("Slot", "Panel")
	t.set_stylebox("panel", "Slot", painted("slot", 0))

	for type in ["Button", "OptionButton", "CheckButton", "Card", "Primary", "Danger", "SideTab"]:
		var id := "card" if type == "Card" else "primary" if type == "Primary" else "button"
		var m := 14 if type == "Card" else 12
		t.set_stylebox("normal", type, painted(id, m))
		t.set_stylebox("hover", type, painted(id, m, LIT))
		t.set_stylebox("pressed", type, painted(id, m, PRESSED, 3))
		t.set_stylebox("hover_pressed", type, painted(id, m, PRESSED, 3))
		t.set_stylebox("disabled", type, painted(id, m, DIM))
		t.set_stylebox("focus", type, focus(TEXT if type in ["Primary", "Card"] else GOLD))
		t.set_color("font_color", type, ON_GOLD if type == "Primary" else TEXT)
		for c in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			t.set_color(c, type, ON_GOLD if type == "Primary" else GOLD)
		t.set_color("font_disabled_color", type, Color(TEXT_DIM, 0.7))
		t.set_color("icon_disabled_color", type, Color(1, 1, 1, 0.5))
		t.set_constant("h_separation", type, 10)
		t.set_constant("icon_max_width", type, 40)  # the 256 px icons, button-sized

	# Primary: the one gold button of a screen (Play, Resume, Start...).
	t.set_type_variation("Primary", "Button")
	t.set_font("font", "Primary", BODY_BOLD)
	t.set_type_variation("Danger", "Button")
	t.set_color("font_color", "Danger", BAD)
	# Card: a big button holding its own controls (level-up choice, shop item).
	t.set_type_variation("Card", "Button")
	# SideTab: a vertical tab (toggle in a ButtonGroup), gold when chosen.
	t.set_type_variation("SideTab", "Button")
	t.set_stylebox("pressed", "SideTab", painted("primary", 12))
	t.set_stylebox("hover_pressed", "SideTab", painted("primary", 12, LIT))
	t.set_color("font_pressed_color", "SideTab", ON_GOLD)
	t.set_color("font_hover_pressed_color", "SideTab", ON_GOLD)
	# Tab: a horizontal tab, underlined in gold when chosen.
	t.set_type_variation("Tab", "Button")
	var under := flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 6, 0)
	under.border_width_bottom = 4
	var under_on := under.duplicate()
	under_on.border_color = GOLD
	for s in ["normal", "hover", "disabled"]:
		t.set_stylebox(s, "Tab", under)
	t.set_stylebox("pressed", "Tab", under_on)
	t.set_stylebox("hover_pressed", "Tab", under_on)
	t.set_stylebox("focus", "Tab", focus(GOLD))
	t.set_color("font_color", "Tab", TEXT_DIM)
	t.set_color("font_hover_color", "Tab", TEXT)
	t.set_color("font_pressed_color", "Tab", GOLD)
	t.set_color("font_hover_pressed_color", "Tab", GOLD)

	t.set_icon("checked", "CheckButton", _toggle(true))
	t.set_icon("unchecked", "CheckButton", _toggle(false))
	t.set_stylebox("normal", "CheckButton", flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4, 0))
	t.set_stylebox("hover", "CheckButton", flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4, 0))
	t.set_stylebox("pressed", "CheckButton", flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4, 0))
	t.set_stylebox("hover_pressed", "CheckButton", flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4, 0))

	t.set_stylebox("normal", "LineEdit", flat(INK, OUTLINE, 4, 12, 0))
	t.set_stylebox("focus", "LineEdit", focus(GOLD))
	t.set_stylebox("read_only", "LineEdit", flat(Color(INK, 0.5), Color(OUTLINE, 0.6), 4, 12, 0))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(TEXT_DIM, 0.7))
	t.set_color("caret_color", "LineEdit", GOLD)

	t.set_stylebox("background", "ProgressBar", flat(OUTLINE, OUTLINE, 3, 0, 0))
	t.set_stylebox("fill", "ProgressBar", fill(HP))
	t.set_color("font_color", "ProgressBar", TEXT)

	var track := flat(OUTLINE, OUTLINE, 0, 0, 0)
	track.content_margin_top = 7
	track.content_margin_bottom = 7
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", flat(GOLD_DIM, Color.TRANSPARENT, 0, 0, 0))
	t.set_stylebox("grabber_area_highlight", "HSlider", flat(GOLD, Color.TRANSPARENT, 0, 0, 0))
	t.set_icon("grabber", "HSlider", _block(22, 28, TEXT))
	t.set_icon("grabber_highlight", "HSlider", _block(22, 28, GOLD))

	for bar in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar, flat(Color(OUTLINE, 0.6), Color.TRANSPARENT, 0, 4, 0))
		t.set_stylebox("grabber", bar, flat(BUTTON, OUTLINE, 2, 4, 0))
		t.set_stylebox("grabber_highlight", bar, flat(BUTTON_HI, OUTLINE, 2, 4, 0))
		t.set_stylebox("grabber_pressed", bar, flat(GOLD, OUTLINE, 2, 4, 0))

	t.set_stylebox("panel", "TooltipPanel", flat(INK, GOLD, 3, 10, 0))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 16)
	t.set_stylebox("panel", "PopupMenu", flat(PANEL, OUTLINE, 4, 6, 0))
	t.set_stylebox("hover", "PopupMenu", flat(BUTTON_HI, Color.TRANSPARENT, 0, 4, 0))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", GOLD)
	return t


# --- helpers for the screens ---------------------------------------------------

## `label` counts from the number it last showed (`from` if given, else
## none: it jumps) to `to`, written with `fmt`, then pops; real time.
static func count(label: Label, to: int, fmt := "%d", from := -1, secs := 0.9) -> void:
	var start: int = from if from >= 0 else label.get_meta("count", to)
	label.set_meta("count", to)
	if label.has_meta("tween"):
		label.get_meta("tween").kill()
	var write := func(v: float): label.text = fmt % roundi(v)
	write.call(start)
	if start == to or not label.is_inside_tree():
		write.call(to)
		return
	var tw := label.create_tween().set_ignore_time_scale()
	label.set_meta("tween", tw)
	tw.tween_method(write, float(start), float(to), secs).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): label.pivot_offset = label.size / 2)
	tw.tween_property(label, "scale", Vector2(1.25, 1.25), 0.08)
	tw.tween_property(label, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The painted gold flourish under a screen's title, `px` wide.
static func divider(px := 360) -> TextureRect:
	var r := icon_rect(load("res://assets/ui/divider.png"), px)
	r.custom_minimum_size.y = px * 0.08
	r.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return r


## An icon from assets/icons (tools/paint_icons.py), null when missing.
static func icon(id: String) -> Texture2D:
	var path := "res://assets/icons/%s.png" % id
	return load(path) if ResourceLoader.exists(path) else null


## A GLYPHS entry as a texture, 7 * `px` pixels square, antialiased.
static func glyph(id: String, color: Color, px := 4) -> ImageTexture:
	var size := 7 * px
	var svg: String = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" opacity="%s">%s</svg>' \
		% [color.a, GLYPHS[id].replace('"C"', '"#%s"' % color.to_html(false))]
	var img := Image.new()
	img.load_svg_from_string(svg, size / 24.0)
	return ImageTexture.create_from_image(img)


## A TextureRect showing `tex` at `px`, smooth (the icons are 256 px, mipmapped).
static func icon_rect(tex: Texture2D, px: int) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.custom_minimum_size = Vector2(px, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## The profile's header, shared by the characters and account screens: its
## title, then a tab per screen, `current` on (pressing it does nothing), the
## other one calling `other`. Returns {"head", "title", "tabs"}.
static func profile_head(current: String, other: Callable) -> Dictionary:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 24)
	var title := label("Profile", "Header")
	head.add_child(title)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(tabs)
	for t in ["Characters", "Account"]:
		var b := Button.new()
		b.text = t
		b.theme_type_variation = "Tab"
		b.toggle_mode = true
		b.button_pressed = t == current
		if t == current:
			b.toggled.connect(func(_on): b.set_pressed_no_signal(true))
		else:
			b.pressed.connect(func():
				b.set_pressed_no_signal(false)
				other.call())
		tabs.add_child(b)
	return {"head": head, "title": title, "tabs": tabs}


## An icon in a sunken square box, `px` wide.
static func icon_box(tex: Texture2D, px: int, border := OUTLINE) -> PanelContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", flat(INK, border, 3, 0, 0))
	box.custom_minimum_size = Vector2(px, px)
	box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if tex:
		box.add_child(icon_rect(tex, px - px / 4))
	return box


## A Label of variation `variation` (or plain), `text`, optional size and color.
static func label(text: String, variation := "", size := 0, color := Color.TRANSPARENT) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if size:
		l.add_theme_font_size_override("font_size", size)
	if color.a > 0:
		l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A small light tag ("HOST", "EQUIPPED"...), on gold when `gold`.
static func tag(text: String, gold := false) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "Badge"
	if gold:
		p.add_theme_stylebox_override("panel", flat(GOLD, OUTLINE, 2, 6, 0))
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := label(text, "", 13, ON_GOLD if gold else OUTLINE)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 0)
	p.add_child(l)
	return p


## The mage's portrait, `px` wide: its 3D octopus (game/mage3d.gd) rendered live
## in a transparent SubViewport of its own world, seen from the front and above,
## its tentacles idling (a still frame when not `animate`), dyed in the color
## `hat` ("": the default; null: the profile's, followed as it changes).
## On the web's launch, empty until its model comes with the data pack (View.fetch).
static func octo(px: int, animate := true, hat: Variant = null) -> TextureRect:
	if not View.has_data():
		var empty := icon_rect(null, px)
		var ref: WeakRef = weakref(empty)  # maybe gone by then (a loading screen faded)
		View.world.fetched.connect(func():
			if ref.get_ref():
				var full := octo(px, animate, hat)
				full.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				ref.get_ref().add_child(full), CONNECT_ONE_SHOT)
		return empty
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.size = Vector2i.ONE * clampi(px * 2, 128, 640)  # supersampled: crisp at any UI scale
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.45, 0.6)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var cam := Camera3D.new()
	cam.environment = env
	cam.fov = 30.0
	cam.position = Vector3(0, 3.5, 5.0)
	vp.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3(0, 0.75, 0))
	var key := DirectionalLight3D.new()  # warm, from the front left
	key.light_color = Color(1.0, 0.92, 0.8)
	key.light_energy = 1.1
	key.rotation = Vector3(deg_to_rad(-50), deg_to_rad(-35), 0)
	vp.add_child(key)
	var rim := DirectionalLight3D.new()  # cold, from behind: the outline
	rim.light_color = Color(0.55, 0.7, 1.0)
	rim.light_energy = 1.4
	rim.rotation = Vector3(deg_to_rad(-25), deg_to_rad(160), 0)
	vp.add_child(rim)
	var mage := Mage3D.new()
	vp.add_child(mage)
	var shade := MeshInstance3D.new()  # a soft shadow: it stands on something
	var plane := PlaneMesh.new()
	plane.size = Vector2(3.0, 3.0)
	shade.mesh = plane
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0, 0, 0, 0.55)
	sm.albedo_texture = Mage3D.dot_tex()
	shade.material_override = sm
	vp.add_child(shade)
	var r := icon_rect(vp.get_texture(), px)
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	r.add_child(vp)
	var paint := func():
		var c: Variant = Profile.look.hat if hat == null else hat
		mage.set_dye(Color(c) if Color.html_is_valid(c) else Color(Profile.COLORS[0]))
	paint.call()
	if hat == null:
		Profile.changed.connect(paint)
		r.tree_exiting.connect(func(): if Profile.changed.is_connected(paint): Profile.changed.disconnect(paint))
	var clock := [0.0]
	var step := func(delta: float):
		clock[0] += delta
		mage.step(Vector2.ZERO, PI / 2.0, delta, clock[0])  # facing the camera
	for i in 40:  # the tentacles settle into their idle curl
		step.call(1.0 / 30.0)
	if not animate:
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		return r
	var sway := Timer.new()
	sway.wait_time = 1.0 / 30.0
	sway.autostart = true
	sway.process_mode = Node.PROCESS_MODE_ALWAYS  # the menus pause the tree
	sway.timeout.connect(func(): if r.is_visible_in_tree(): step.call(sway.wait_time))  # a hidden screen's (the shop's in a run) waits
	r.add_child(sway)
	return r
## A painted frame of assets/ui (tools/paint_ui.py) 9-sliced: its corners kept,
## the rest stretched; `margin` around the content (sunk by `nudge`),
## lit or tinted by `tint`.
static func painted(id: String, margin: int, tint := Color.WHITE, nudge := 0) -> StyleBoxTexture:
	var tex: Texture2D = load("res://assets/ui/%s.png" % id)
	var b := StyleBoxTexture.new()
	b.texture = tex
	b.set_texture_margin_all(roundf(tex.get_width() * CORNER))
	b.modulate_color = tint
	b.set_content_margin_all(margin)
	b.content_margin_top += nudge
	b.content_margin_bottom -= nudge
	return b


## A bar fill colored like `color`, a lighter band on top, for ProgressBar "fill".
static func fill(color: Color) -> StyleBoxFlat:
	var b := flat(color, color.lightened(0.35), 0, 0, 0)
	b.border_width_top = 4
	return b


## A gamepad/keyboard focus ring, 4 px out of the control.
static func focus(color: Color) -> StyleBoxFlat:
	var f := flat(Color.TRANSPARENT, color, 4, 0, 0)
	f.set_expand_margin_all(8)
	return f


## A flat box: `width` outline, slightly rounded, a soft shadow `drop` px below.
static func flat(bg: Color, border: Color, width: int, margin: int, drop: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(width)
	b.set_content_margin_all(margin)
	b.set_corner_radius_all(RADIUS / 2)
	b.anti_aliasing = true
	if drop:
		b.shadow_color = SHADOW
		b.shadow_size = 4 + drop
		b.shadow_offset = Vector2(0, drop / 2)
	return b


## A panel or button box: rounded, a thin rim (the bevel's top color, else
## the first of `o.rings` that is not the dark outline: gold on a hover), `o.bg`, a soft shadow (`o.drop`
## sets how far it falls: 0 for a pressed button). `nudge` sinks the content
## (pressed buttons). Smooth, to sit over the 3D world (no pixel frames).
static func frame(o: Dictionary, margin: int, nudge := 0) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = o.bg
	b.border_color = Color(o.bg).lightened(0.18)
	for ring in o.rings:
		if ring[0] != OUTLINE:
			b.border_color = ring[0]
			break
	b.border_color = o.get("top", b.border_color)
	b.set_border_width_all(2)
	if o.has("bottom"):
		b.border_width_bottom = 3
	b.set_corner_radius_all(RADIUS)
	b.anti_aliasing = true
	var drop: int = o.get("drop", 0)
	b.shadow_color = Color(0, 0, 0, 0.45 if drop else 0.25)
	b.shadow_size = 4 + drop * 2
	b.shadow_offset = Vector2(0, 2 + drop / 2)
	b.set_content_margin_all(margin + 2 if margin else 0)
	if margin:
		b.content_margin_top += nudge
		b.content_margin_bottom -= nudge
	return b


static func _label(t: Theme, variation: String, font: Font, size: int, color: Color, shadow: int) -> void:
	t.set_type_variation(variation, "Label")
	t.set_font("font", variation, font)
	t.set_font_size("font_size", variation, size)
	t.set_color("font_color", variation, color)
	t.set_color("font_shadow_color", variation, Color(OUTLINE, 0.8))
	t.set_constant("shadow_offset_x", variation, 0)
	t.set_constant("shadow_offset_y", variation, shadow)
	t.set_color("font_outline_color", variation, OUTLINE)  # embossed: readable over the world and paintings
	t.set_constant("outline_size", variation, maxi(4, size / 10))


static func _weight(w: int) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = BODY_FILE
	var ts := TextServerManager.get_primary_interface()
	v.variation_opentype = {ts.name_to_tag("wght"): w}
	return v


## A solid block with a 3 px outline (slider grabber).
static func _block(w: int, h: int, color: Color) -> ImageTexture:
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(OUTLINE)
	img.fill_rect(Rect2i(3, 3, w - 6, h - 6), color)
	return ImageTexture.create_from_image(img)


## The on/off switch of a CheckButton, 72x36.
static func _toggle(on: bool) -> ImageTexture:
	var img := Image.create_empty(72, 36, false, Image.FORMAT_RGBA8)
	img.fill(OUTLINE)
	img.fill_rect(Rect2i(4, 4, 64, 28), GOLD if on else BUTTON)
	img.fill_rect(Rect2i(42 if on else 6, 6, 24, 24), ON_GOLD if on else TEXT_DIM)
	return ImageTexture.create_from_image(img)
