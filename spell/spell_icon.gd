class_name SpellIcon
## A spell's icon rendered from its own 3D look (SpellVfx), for every spell,
## base or forged: a small transparent SubViewport with its own world shows
## the spell's body (bolts circling, a zone's disc, an arc, a cone) framed
## from above. `of` renders it once into a texture cached per spell; `live`
## keeps it playing (the HUD slot). Headless (tests, the server): a blank.
## Rendered on black, as light: `of` turns brightness into opacity, `live`
## is shown added (its rect's material, ADD) over whatever is under it.

const SIZE := 128  # px: icons are shown at 32-96 px
const WARM := 0.5  # s of play before the snapshot: trails and particles grown
const AT := Vector2(-1e5, -1e5)  # world px far from any enemy: a beam grips none
const ORBIT := 36.0  # px: the circle bolts fly on (a lone bolt: a third of it)
const SPIN := 4.0  # rad/s around it
const REACH := 120.0  # px: an arc's or a cone's length in the icon
const MAX_BOLTS := 6  # bolts shown for a burst of more (Plura Tela, a ring)

static var _cache := {}  # spell JSON -> ImageTexture


## The spell's icon: rendered on first use, the same texture after (blank
## until rendered, a few frames).
static func of(spell: Dictionary) -> Texture2D:
	var key := JSON.stringify(spell)
	if _cache.has(key):
		return _cache[key]
	var tex := ImageTexture.create_from_image(Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8))
	_cache[key] = tex
	var tree := Engine.get_main_loop() as SceneTree
	if DisplayServer.get_name() == "headless" or not tree:
		return tex
	var vp := _stage(spell)
	tree.root.add_child.call_deferred(vp)
	var t := tree.create_timer(WARM, true)
	t.timeout.connect(func():
		var img := vp.get_texture().get_image() if is_instance_valid(vp) else null
		if img and not img.is_empty():
			tex.set_image(_as_light(img))
		if is_instance_valid(vp):
			vp.queue_free())
	return tex


## The spell's icon playing live, its viewport a child of `host` (free it
## to stop): [texture, viewport]; show it added (ADD). Headless: the cached blank.
static func live(spell: Dictionary, host: Node) -> Array:
	if DisplayServer.get_name() == "headless":
		return [of(spell), null]
	var vp := _stage(spell)
	host.add_child(vp)
	return [vp.get_texture(), vp]


## The viewport: its own world, a camera from above at the game's slant, a
## soft light, and bodies of the spell held in place (no gameplay: physics off).
static func _stage(spell: Dictionary) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.own_world_3d = true
	vp.process_mode = Node.PROCESS_MODE_ALWAYS  # the menus pause the tree: its bodies must still fly
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color.BLACK
	e.glow_enabled = true
	e.glow_intensity = 0.3  # a 128 px frame: the game's glow would swallow it
	e.glow_bloom = 0.05
	e.glow_hdr_threshold = 0.9
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = View.AMBIENT
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.environment = e
	vp.add_child(env)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 4.6  # m: about the game's scale for a 128 px icon, arcs and glows as thin as in play
	cam.rotation = Vector3(-deg_to_rad(View.PITCH), 0.0, 0.0)
	var back := Vector3(0.0, sin(deg_to_rad(View.PITCH)), cos(deg_to_rad(View.PITCH))) * 10.0
	cam.position = View.at(AT, 0.6) + back
	cam.current = true
	vp.add_child(cam)
	var stage := Stage.new()
	stage.spell = spell
	vp.add_child(stage)
	return vp


## Holds the bodies: bolts circle AT, beams and cones point across it.
class Stage extends Node2D:
	var spell: Dictionary
	var bodies: Array[SpellBody] = []
	var t := 0.0

	func _ready() -> void:
		var b: Dictionary = spell.emit.body.duplicate(true)
		var n := 1
		b.lifetime = 99.0  # a zone stays grown, never fading out
		match b.shape:
			"zone":
				b.size = 60.0
			"beam", "cone":
				b.speed = REACH
			_:
				n = mini(int(spell.emit.get("count", 1)), MAX_BOLTS)
				b.size = clampf(b.size * 1.5, 12.0, 16.0) if n == 1 else clampf(b.size, 4.0, 10.0)  # a lone bolt fills the icon
		for i in n:
			var s := SpellBody.new()
			s.body = b
			s.spell = spell
			s.dir = Vector2(1.0, -0.6).normalized()
			s.position = _spot(i, n)
			add_child(s)
			s.set_physics_process(false)  # a look, no game: it neither moves nor hits
			s.remove_from_group("spells")
			bodies.append(s)

	func _process(delta: float) -> void:
		t += delta
		for i in bodies.size():
			bodies[i].position = _spot(i, bodies.size())
		var vp := get_viewport() as SubViewport
		if vp and Engine.get_process_frames() % 2 == 0:  # drawn at half the frame rate: a small icon, a whole scene (glow, MSAA) to draw
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	func _spot(i: int, n: int) -> Vector2:
		match spell.emit.body.shape:
			"zone":
				return AT
			"beam", "cone":
				return AT - Vector2(1.0, -0.6).normalized() * REACH * 0.5
		return AT + Vector2.from_angle(t * SPIN * (2.0 if n == 1 else 1.0) + TAU * i / n) * ORBIT / (3.0 if n == 1 else 1.0)


## Light on black as a see-through image: opacity from brightness, the color
## brought back to full (normal blending then gives what adding would).
static func _as_light(img: Image) -> Image:
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var a := maxf(c.r, maxf(c.g, c.b))
			img.set_pixel(x, y, Color(c.r / a, c.g / a, c.b / a, a) if a > 0.004 else Color(0, 0, 0, 0))
	return img
