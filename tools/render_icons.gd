extends SceneTree
## Renders the UI icons (assets/icons/<id>.png, 256 px) from 3D subjects built
## in code: one camera angle, one light rig (warm key, cold rim, glow), a dark
## outline, transparent background. Needs a display (`xvfb-shot` in front):
##   godot --audio-driver Dummy --path . --script tools/render_icons.gd [-- id ...]
## The spell icons (game/spells.json ids) are not made here.

const OUT := "res://assets/icons/%s.png"
const RENDER := 512  # px rendered, then halved: supersampled edges
const SIZE := 256  # px written
const OUTLINE := Color("#05080f")  # UITheme.OUTLINE
const OUTLINE_PX := 10  # at RENDER size

## The account screen's "Log in with Google" button: the Google G (48x48 view box).
const GOOGLE := '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48">' \
	+ '<path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"/>' \
	+ '<path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"/>' \
	+ '<path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"/>' \
	+ '<path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"/></svg>'

var vp: SubViewport
var cam: Camera3D


func _initialize() -> void:
	var only := OS.get_cmdline_user_args()
	vp = SubViewport.new()
	vp.size = Vector2i.ONE * RENDER
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	_rig()
	for id in ICONS:
		if only and id not in only:
			continue
		var subject: Node3D = call("_" + id)
		vp.add_child(subject)
		await process_frame  # CSG shapes build their mesh
		_frame(subject)
		for i in 3:
			await process_frame
		var lit := vp.get_texture().get_image()
		_glow_pass(subject)
		for i in 3:
			await process_frame
		var img := _finish(lit, vp.get_texture().get_image())
		img.save_png(ProjectSettings.globalize_path(OUT % id))
		print("ok ", id)
		subject.free()
	if not only or "google" in only:  # a brand mark stays flat: its official shape
		var img := Image.new()
		img.load_svg_from_string(GOOGLE, SIZE / 48.0)
		img.save_png(ProjectSettings.globalize_path(OUT % "google"))
		print("ok google")
	quit()


## The camera (from the front and above, like the game's), lights, glow.
func _rig() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.45, 0.62)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var sky := ProceduralSkyMaterial.new()  # metals and glass reflect a night sky, a warm horizon
	sky.sky_top_color = Color("#3b5a9a")
	sky.sky_horizon_color = Color("#9a7c5c")
	sky.ground_horizon_color = Color("#6a5040")
	sky.ground_bottom_color = Color("#101420")
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	cam = Camera3D.new()
	cam.environment = env
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.rotation = Vector3(deg_to_rad(-32), 0, 0)
	vp.add_child(cam)
	for l in [[Color(1.0, 0.9, 0.75), 1.25, -45, -40], [Color(0.5, 0.68, 1.0), 1.6, -20, 155], [Color(0.9, 0.85, 1.0), 0.35, 30, 0]]:
		var d := DirectionalLight3D.new()  # key warm front left, rim cold behind, a weak fill from below
		d.light_color = l[0]
		d.light_energy = l[1]
		d.rotation = Vector3(deg_to_rad(l[2]), deg_to_rad(l[3]), 0)
		vp.add_child(d)


## Fits the orthographic camera to the subject's bounds, a margin around.
func _frame(subject: Node3D) -> void:
	var box := AABB()
	var first := true
	for n in subject.find_children("*", "VisualInstance3D", true, false):
		var b: AABB = n.global_transform * n.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var basis := cam.global_transform.basis
	var lo := Vector2.INF
	var hi := -Vector2.INF
	for i in 8:
		var p := box.get_endpoint(i)
		var q := Vector2(p.dot(basis.x), p.dot(basis.y))
		lo = lo.min(q)
		hi = hi.max(q)
	var c := (lo + hi) / 2.0
	cam.size = maxf(hi.x - lo.x, hi.y - lo.y) * 1.22
	cam.global_position = basis.x * c.x + basis.y * c.y + basis.z * (box.get_center().dot(basis.z) + 20.0)


## The bloom source: glowing parts as they shine, the rest black (it hides
## the glow behind it). The viewport's own glow leaves no alpha.
func _glow_pass(subject: Node3D) -> void:
	var black := StandardMaterial3D.new()
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black.albedo_color = Color.BLACK
	for n: GeometryInstance3D in subject.find_children("*", "GeometryInstance3D", true, false):
		var m: Material = n.material_override if n.material_override else n.get("material")
		if m and m.has_meta("bloom"):
			var c: Color = m.get_meta("bloom")
			n.material_override = glow(c)
			n.material_override.albedo_color = c
		else:
			n.material_override = black


## The lit render, its bloom (the glow pass blurred at two radii) added as
## light (alpha: the light's strength over the clear background), a dark
## outline under the solid shape, then the halving.
func _finish(lit: Image, shine: Image) -> Image:
	lit.convert(Image.FORMAT_RGBAF)
	var w := lit.get_width()
	var blur: Array[Image] = [_blur(shine, 16), _blur(shine, 64)]
	var alpha := PackedFloat32Array()
	alpha.resize(w * w)
	var out := Image.create_empty(w, w, false, Image.FORMAT_RGBAF)
	for y in w:
		for x in w:
			var c := lit.get_pixel(x, y)
			alpha[y * w + x] = c.a  # the solid shape only: the glow gets no outline
			var g: Color = (blur[0] as Image).get_pixel(x, y) * 0.55 + (blur[1] as Image).get_pixel(x, y) * 0.45
			var r := c.r * c.a + g.r
			var gg := c.g * c.a + g.g
			var b := c.b * c.a + g.b
			var a := clampf(maxf(c.a, maxf(r, maxf(gg, b))), 0.0, 1.0)
			out.set_pixel(x, y, Color(minf(r / a, 1.0), minf(gg / a, 1.0), minf(b / a, 1.0), a) if a > 0.0 else Color(0, 0, 0, 0))
	var grown := _dilate(alpha, w, OUTLINE_PX)
	for y in w:
		for x in w:
			out.set_pixel(x, y, Color(OUTLINE, grown[y * w + x]).blend(out.get_pixel(x, y)))
	out.convert(Image.FORMAT_RGBA8)
	out.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return out


## `img` blurred: halved down to w/`factor` (each halving averages), back up smooth.
func _blur(img: Image, factor: int) -> Image:
	var b: Image = img.duplicate()
	b.convert(Image.FORMAT_RGBAF)
	var w := b.get_width()
	var s := w
	while s > w / factor:
		s /= 2
		b.resize(s, s, Image.INTERPOLATE_BILINEAR)
	b.resize(w, w, Image.INTERPOLATE_CUBIC)
	return b


## The max of `a` over a disc of radius r (two passes: a square, cheap and close enough).
func _dilate(a: PackedFloat32Array, w: int, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(w * w)
	for y in w:
		for x in w:
			var m := 0.0
			for d in range(maxi(0, x - r), mini(w, x + r + 1)):
				m = maxf(m, a[y * w + d])
			tmp[y * w + x] = m
	var out := PackedFloat32Array()
	out.resize(w * w)
	for y in w:
		for x in w:
			var m := 0.0
			for d in range(maxi(0, y - r), mini(w, y + r + 1)):
				m = maxf(m, tmp[d * w + x])
			out[y * w + x] = m
	return out


# --- the kit -------------------------------------------------------------------

## A lit material: metal and roughness, an emission above 1 blooms.
static func mat(color: Color, metal := 0.0, rough := 0.6, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
		m.set_meta("bloom", color * minf(emit, 1.0))
	return m


## A glowing unshaded material, for crystals, flames, magic: `energy` is how
## much it blooms (its own color stays: above 1 it would wash out to white).
static func glow(color: Color, energy := 1.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.set_meta("bloom", color * energy * 0.6)
	return m


## A primitive mesh under `parent`, at `pos`, turned by `rot` (degrees), scaled.
static func part(parent: Node3D, mesh: Mesh, m: Material, pos := Vector3.ZERO, rot := Vector3.ZERO, scale := Vector3.ONE) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = m
	n.position = pos
	n.rotation_degrees = rot
	n.scale = scale
	parent.add_child(n)
	return n


static func cyl(r_top: float, r_bottom: float, h: float, sides := 32) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bottom
	c.height = h
	c.radial_segments = sides
	return c


static func ball(r: float, h := -1.0) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0 if h < 0.0 else h
	s.radial_segments = 48
	s.rings = 24
	return s


static func torus(inner: float, outer: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 48
	t.ring_segments = 24
	return t


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


## A gem: a faceted double cone (few sides: crisp facets catch the light).
static func gem(r: float, h: float, sides := 8) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0, h * 0.35, 0)
	var bot := Vector3(0, -h * 0.65, 0)
	for i in sides:
		var a := Vector3(cos(TAU * i / sides) * r, 0, sin(TAU * i / sides) * r)
		var b := Vector3(cos(TAU * (i + 1) / sides) * r, 0, sin(TAU * (i + 1) / sides) * r)
		for t in [[top, b, a], [bot, a, b]]:
			for p in t:
				st.add_vertex(p)
	st.generate_normals()
	return st.commit()


## A 2D outline (x right, y up) extruded `depth` deep along z, centered.
static func slab(parent: Node3D, points: PackedVector2Array, depth: float, m: Material, pos := Vector3.ZERO, rot := Vector3.ZERO, scale := Vector3.ONE) -> CSGPolygon3D:
	var p := CSGPolygon3D.new()
	p.polygon = points
	p.depth = depth
	p.material = m
	p.position = pos + Vector3(0, 0, depth / 2.0)
	p.rotation_degrees = rot
	p.scale = scale
	parent.add_child(p)
	return p


## A 2D profile (x: radius, y: height) turned around the y axis: flasks, vases.
static func lathe(parent: Node3D, profile: PackedVector2Array, m: Material, pos := Vector3.ZERO, sides := 40) -> CSGPolygon3D:
	var p := CSGPolygon3D.new()
	p.polygon = profile
	p.mode = CSGPolygon3D.MODE_SPIN
	p.spin_sides = sides
	p.smooth_faces = true
	p.material = m
	p.position = pos
	parent.add_child(p)
	return p


## A star of `n` points, radii `big` and `small`, a point up.
static func star(n: int, big: float, small: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n * 2:
		var a := PI / 2.0 + PI * i / n
		pts.append(Vector2(cos(a), sin(a)) * (big if i % 2 == 0 else small))
	return pts


static func heart(size: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 48:
		var t := TAU * i / 48.0
		pts.append(Vector2(16 * pow(sin(t), 3), 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)) * size / 16.0)
	return pts


## An arc of a ring (radii r0 < r1) from angle a0 to a1 (radians), as a closed outline.
static func arc(r0: float, r1: float, a0: float, a1: float, steps := 32) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in steps + 1:
		var a := lerpf(a0, a1, float(i) / steps)
		pts.append(Vector2(cos(a), sin(a)) * r1)
	for i in steps + 1:
		var a := lerpf(a1, a0, float(i) / steps)
		pts.append(Vector2(cos(a), sin(a)) * r0)
	return pts


## A lightning bolt, about 1 wide and 2 tall, centered.
static func bolt() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0.15, 1.0), Vector2(-0.45, -0.05), Vector2(-0.02, -0.05), Vector2(-0.25, -1.0),
		Vector2(0.45, 0.2), Vector2(0.03, 0.2), Vector2(0.35, 1.0)])


## A teardrop profile for lathe(): round bottom of radius r, a point `h` up.
static func drop_profile(r: float, h: float) -> PackedVector2Array:
	var pts := PackedVector2Array([Vector2(0, -r)])
	for i in range(1, 13):
		var a := -PI / 2.0 + PI * 0.75 * i / 12.0
		pts.append(Vector2(cos(a) * r, sin(a) * r))
	pts.append(Vector2(0, h))
	return pts


## A flame: a glowing teardrop, a hotter core inside.
static func flame(parent: Node3D, pos: Vector3, size: float, tilt := 0.0, color := Color("#ff6a1a")) -> void:
	var f := Node3D.new()
	f.position = pos
	f.rotation_degrees.z = tilt
	parent.add_child(f)
	lathe(f, drop_profile(0.3 * size, 1.1 * size), glow(color, 1.4), Vector3.ZERO, 20)
	lathe(f, drop_profile(0.15 * size, 0.5 * size), glow(Color("#ffc04a"), 1.4), Vector3(0, -0.08 * size, 0.14 * size), 16)


static func snowflake(parent: Node3D, pos: Vector3, size: float, m: Material) -> void:
	for i in 3:
		var arm := part(parent, box(Vector3(size * 2.0, size * 0.16, size * 0.1)), m, pos, Vector3(0, 0, 60 * i))
		for side in [-1, 1]:
			for k in [-1, 1]:
				var twig := part(arm, box(Vector3(size * 0.5, size * 0.1, size * 0.08)), m, Vector3(side * size * 0.6, k * size * 0.15, 0), Vector3(0, 0, -side * k * 50))
				twig.position.x += side * size * 0.08


## A glass vessel turned from `profile`, its liquid (the same shape shrunk,
## glowing) inside, a cork on top.
static func flask(parent: Node3D, profile: PackedVector2Array, liquid: Color, fill := 0.75, pos := Vector3.ZERO) -> void:
	var glass := mat(Color(0.75, 0.9, 1.0, 0.28), 0.0, 0.05)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.rim_enabled = true
	glass.rim = 0.6
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var top := 0.0
	for p in profile:
		top = maxf(top, p.y)
	var inner := PackedVector2Array()
	for p in profile:
		if p.y <= top * fill:
			inner.append(Vector2(p.x * 0.9, p.y * 0.95 + top * 0.03))
	inner.append(Vector2(0, top * fill))
	lathe(parent, inner, mat(liquid, 0.0, 0.2, 0.6), pos)
	lathe(parent, profile, glass, pos)
	var neck := profile[profile.size() - 2].x
	part(parent, cyl(neck * 1.05, neck * 0.9, 0.22), mat(Color("#9a6b3c"), 0.0, 0.9), pos + Vector3(0, top + 0.06, 0))


## A round-bellied flask outline: belly radius r, a neck.
static func round_flask(r: float, neck: float) -> PackedVector2Array:
	var pts := PackedVector2Array([Vector2(0, 0)])
	for i in range(1, 17):
		var a := -PI / 2.0 + PI * 0.85 * i / 16.0
		pts.append(Vector2(cos(a) * r, r + sin(a) * r))
	pts.append(Vector2(neck, r * 2.0 + r * 0.35))
	pts.append(Vector2(neck * 1.25, r * 2.0 + r * 0.45))
	pts.append(Vector2(0, r * 2.0 + r * 0.45))
	return pts


static func coin(parent: Node3D, pos: Vector3, rot: Vector3, r := 0.5) -> void:
	var c := part(parent, cyl(r, r, r * 0.22, 40), GOLD, pos, rot)
	part(c, cyl(r * 0.78, r * 0.78, r * 0.24, 40), GOLD_DEEP)
	slab(c, star(5, r * 0.55, r * 0.24), r * 0.1, GOLD, Vector3(0, r * 0.12, 0), Vector3(-90, 0, 0))


## A heater shield outline, about 1.6 wide.
static func shield_outline(s: float) -> PackedVector2Array:
	var pts := PackedVector2Array([Vector2(-0.8, 0.8), Vector2(0.8, 0.8)])
	for i in range(1, 12):
		var t := float(i) / 12.0
		pts.append(Vector2(0.8 * cos(t * PI / 2.0), 0.8 - 1.9 * pow(t, 1.6)))
	for i in range(11, 0, -1):
		var t := float(i) / 12.0
		pts.append(Vector2(-0.8 * cos(t * PI / 2.0), 0.8 - 1.9 * pow(t, 1.6)))
	for i in pts.size():
		pts[i] *= s
	return pts


static func orb(parent: Node3D, color: Color, core: Color, pos := Vector3.ZERO, r := 0.5) -> void:
	var shell := mat(Color(color, 0.55), 0.0, 0.05, 0.5)
	shell.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shell.rim_enabled = true
	shell.rim = 1.0
	shell.rim_tint = 0.3
	part(parent, ball(r * 0.6), glow(core, 2.0), pos)
	part(parent, ball(r), shell, pos)
	part(parent, ball(r * 1.02), mat(Color(color.darkened(0.5), 0.6), 0.0, 0.3), pos + Vector3(0, -r * 0.05, -r * 0.1))
	part(parent, ball(r * 0.13), glow(Color.WHITE, 2.5), pos + Vector3(-r * 0.4, r * 0.45, r * 0.6))


## A ring of `count` glowing beads (dust, sparks), radius r, at height y.
static func sparks(parent: Node3D, count: int, r: float, y: float, color: Color, size := 0.06) -> void:
	for i in count:
		var a := TAU * i / count + 0.4
		part(parent, ball(size * (1.0 + 0.5 * sin(i * 2.7))), glow(color, 2.5), Vector3(cos(a) * r, y + sin(i * 1.9) * 0.2, sin(a) * r))


# --- the subjects --------------------------------------------------------------

static var GOLD := mat(Color("#ffc94a"), 0.85, 0.28)
static var GOLD_DEEP := mat(Color("#d8961c"), 0.9, 0.35)
static var SILVER := mat(Color("#c8d2e0"), 0.9, 0.22)
static var IRON := mat(Color("#5d6878"), 0.8, 0.45)
static var WOOD := mat(Color("#7a5236"), 0.0, 0.85)
static var LEATHER := mat(Color("#6b4226"), 0.0, 0.7)
static var ICE := _ice()
static var FIRE := Color("#ff4a12")
static var FROST := Color("#7fdcff")
static var ARCANE := Color("#b366ff")
static var MANA := Color("#3f8cff")
static var SPARK := Color("#fff07a")

## Every icon made here, each by the method "_" + its id.
const ICONS := ["gold", "scroll", "drop_life", "drop_mana", "drop_grimoire_hero", "drop_grimoire_spell", "fire_nova",
	"staff_oak", "staff_ember", "staff_willow", "staff_crystal",
	"robe_novice", "robe_warden", "robe_wind", "robe_archmage",
	"ring_copper", "ring_gold", "ring_ruby", "ring_sapphire",
	"up_toughness", "up_thrift", "up_inspiration", "up_haste", "up_fireproof", "up_flow", "up_reservoir",
	"up_channeling", "up_antidote", "up_fleetness", "up_magnetism", "up_damage", "up_harden", "up_potent_missiles",
	"up_more_missiles", "up_stun", "up_chaining", "up_hurricane", "up_ether_charge", "up_chill_wind", "up_cone_of_ice",
	"up_embers", "up_immolation", "up_explode", "up_cooldown", "up_mana", "up_ward", "up_fortune", "up_insight",
	"up_precision"]


func _gold() -> Node3D:
	var n := Node3D.new()
	for i in 5:
		coin(n, Vector3(sin(i * 1.7) * 0.05, i * 0.12, cos(i * 2.3) * 0.05), Vector3.ZERO)
	coin(n, Vector3(0.62, 0.3, 0.35), Vector3(65, 0, -20))
	coin(n, Vector3(-0.55, 0.0, 0.45), Vector3(10, 0, 12))
	return n


func _scroll() -> Node3D:
	var n := Node3D.new()
	n.rotation_degrees = Vector3(0, 0, 18)
	var paper := mat(Color("#ecd9a8"), 0.0, 0.9)
	part(n, cyl(0.3, 0.3, 1.6, 32), paper, Vector3.ZERO, Vector3(0, 0, 90))
	for side in [-1, 1]:  # the rolled ends, a darker spiral
		part(n, cyl(0.31, 0.31, 0.04, 32), mat(Color("#b89660"), 0.0, 0.9), Vector3(side * 0.8, 0, 0), Vector3(0, 0, 90))
	part(n, box(Vector3(1.5, 0.02, 0.7)), paper, Vector3(0, -0.28, 0.45), Vector3(12, 0, 0))  # the unrolled tongue
	part(n, cyl(0.31, 0.31, 0.12, 32), mat(Color("#a01d1d"), 0.0, 0.5), Vector3(0, 0, 0), Vector3(0, 0, 90))  # the ribbon
	part(n, cyl(0.17, 0.2, 0.08, 20), mat(Color("#c42a22"), 0.1, 0.35), Vector3(0, -0.06, 0.33), Vector3(80, 0, 0))  # the seal
	return n


func _drop_life() -> Node3D:
	var n := Node3D.new()
	orb(n, Color("#d0182b"), Color("#ff8a7a"))
	return n


func _drop_mana() -> Node3D:
	var n := Node3D.new()
	orb(n, Color("#1f5fe0"), Color("#9fe4ff"))
	return n


func _grimoire(cover: Color, metal: Material, rune: Color) -> Node3D:
	var n := Node3D.new()
	n.rotation_degrees = Vector3(0, -25, 0)
	var leather := mat(cover, 0.0, 0.55)
	part(n, box(Vector3(1.3, 0.1, 1.7)), leather, Vector3(0, 0.0, 0))
	part(n, box(Vector3(1.2, 0.3, 1.6)), mat(Color("#efe2bf"), 0.0, 0.9), Vector3(0.04, 0.2, 0))
	part(n, box(Vector3(1.3, 0.1, 1.7)), leather, Vector3(0, 0.4, 0))
	part(n, cyl(0.25, 0.25, 1.7, 20), leather, Vector3(-0.62, 0.2, 0), Vector3(90, 0, 0), Vector3(0.6, 1, 1))  # the spine
	for x in [-1, 1]:
		for z in [-1, 1]:
			part(n, box(Vector3(0.25, 0.14, 0.25)), metal, Vector3(x * 0.55, 0.42, z * 0.75))
	slab(n, star(4, 0.42, 0.12), 0.05, glow(rune, 1.4), Vector3(0, 0.48, 0), Vector3(-90, 0, 0))
	part(n, torus(0.3, 0.36), glow(rune, 1.6), Vector3(0, 0.46, 0))
	return n


func _drop_grimoire_hero() -> Node3D:
	return _grimoire(Color("#a3182a"), GOLD, Color("#ffcf5a"))


func _drop_grimoire_spell() -> Node3D:
	return _grimoire(Color("#1d3f9e"), SILVER, Color("#6fe8ff"))


func _fire_nova() -> Node3D:
	var n := Node3D.new()
	part(n, torus(0.95, 1.1), glow(FIRE, 1.2))
	for i in 10:
		var a := TAU * i / 10.0
		flame(n, Vector3(cos(a), 0, sin(a)) * 1.02, 0.55 + 0.15 * (i % 2), 0.0)
	return n


# Staffs: a shaft at a slant, a crown holding a glowing crystal.
func _staff(wood: Color, crystal: Color, crown: Material, extra := "") -> Node3D:
	var n := Node3D.new()
	var shaft := Node3D.new()
	shaft.rotation_degrees = Vector3(0, 0, -42)
	n.add_child(shaft)
	var w := mat(wood, 0.0, 0.8)
	part(shaft, cyl(0.14, 0.18, 2.8, 12), w, Vector3(0, -0.3, 0))
	part(shaft, cyl(0.15, 0.15, 0.12, 16), crown, Vector3(0, -1.6, 0))
	part(shaft, cyl(0.16, 0.13, 0.22, 16), crown, Vector3(0, 0.9, 0))
	part(shaft, cyl(0.14, 0.14, 0.1, 16), crown, Vector3(0, 0.2, 0))
	for i in 4:  # the prongs holding the crystal
		var claw := part(shaft, cyl(0.03, 0.06, 0.55, 8), crown)
		claw.transform = Transform3D(Basis(Vector3.UP, TAU * i / 4 + 0.4) * Basis(Vector3.BACK, deg_to_rad(-22)), Vector3(0, 1.2, 0)) \
			* Transform3D(Basis.IDENTITY, Vector3(0.14, 0, 0))
	part(shaft, gem(0.38, 1.25, 6), glow(crystal, 1.6), Vector3(0, 1.55, 0))
	if extra == "leaves":
		for i in 5:
			var leaf := slab(shaft, PackedVector2Array([Vector2(0, 0), Vector2(0.12, 0.15), Vector2(0, 0.4), Vector2(-0.12, 0.15)]), 0.03,
				mat(Color("#7cc96a"), 0.0, 0.6), Vector3(0.1, 0.7 - i * 0.18, 0.05), Vector3(0, 30 * i, -60 + 30 * (i % 2) * 4))
			leaf.scale = Vector3.ONE * 1.1
	if extra == "embers":
		for i in 3:
			flame(shaft, Vector3((i - 1) * 0.2, 1.3, 0.1), 0.35, (i - 1) * -25.0)
	return n


## Ice: translucent pale blue, a faint inner glow.
static func _ice() -> StandardMaterial3D:
	var m := mat(Color(0.45, 0.78, 1.0, 0.75), 0.1, 0.1, 0.25)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.rim_enabled = true
	m.rim = 0.8
	return m


func _staff_oak() -> Node3D:
	return _staff(Color("#8d6e63"), Color("#ffb04a"), IRON)


func _staff_ember() -> Node3D:
	return _staff(Color("#4a2e22"), Color("#ff5a1a"), GOLD_DEEP, "embers")


func _staff_willow() -> Node3D:
	return _staff(Color("#c9b98a"), Color("#7dff9a"), mat(Color("#5f8f4e"), 0.0, 0.7), "leaves")


func _staff_crystal() -> Node3D:
	return _staff(Color("#9fb6c8"), Color("#80deea"), SILVER)


# Robes: a bell-shaped gown, sleeves, a hood behind, a belt, a trim.
func _robe(cloth: Color, trim: Material, emblem: Color) -> Node3D:
	var n := Node3D.new()
	n.rotation_degrees = Vector3(0, -18, 0)
	var c := mat(cloth, 0.0, 0.8)
	var body := PackedVector2Array([Vector2(0, 0), Vector2(0.72, 0), Vector2(0.62, 0.5), Vector2(0.45, 1.1), Vector2(0.36, 1.55),
		Vector2(0.42, 1.75), Vector2(0.2, 1.9), Vector2(0, 1.9)])
	lathe(n, body, c)
	part(n, torus(0.66, 0.76), trim, Vector3(0, 0.05, 0), Vector3.ZERO, Vector3(1, 1.4, 1))
	part(n, torus(0.36, 0.46), trim, Vector3(0, 1.2, 0), Vector3.ZERO, Vector3(1, 1.6, 1))  # the belt
	part(n, ball(0.38), mat(cloth.darkened(0.25), 0.0, 0.8), Vector3(0, 1.85, -0.18), Vector3.ZERO, Vector3(1, 0.9, 0.8))  # the hood
	for side in [-1, 1]:  # the sleeves
		var s := part(n, cyl(0.24, 0.12, 0.9, 20), c, Vector3(side * 0.55, 1.35, 0.05), Vector3(0, 0, side * 40))
		part(s, torus(0.2, 0.27), trim, Vector3(0, -0.45, 0))
	part(n, box(Vector3(0.08, 1.15, 0.04)), trim, Vector3(0, 0.6, 0.6), Vector3(-22, 0, 0))  # the opening's trim
	slab(n, star(5, 0.17, 0.07), 0.04, glow(emblem, 2.0), Vector3(0, 1.5, 0.37), Vector3(-10, 0, 0))
	return n


func _robe_novice() -> Node3D:
	return _robe(Color("#6a4cff"), mat(Color("#d9d2ff"), 0.0, 0.6), Color("#c9b8ff"))


func _robe_warden() -> Node3D:
	return _robe(Color("#2e7d32"), LEATHER, Color("#a8ff7a"))


func _robe_wind() -> Node3D:
	return _robe(Color("#b0bec5"), SILVER, Color("#8ff0ff"))


func _robe_archmage() -> Node3D:
	return _robe(Color("#b71c1c"), GOLD, Color("#ffd75a"))


# Rings: a band, tilted, a gem in a setting.
func _ring(band: Material, stone: Color) -> Node3D:
	var n := Node3D.new()
	part(n, torus(0.55, 0.72), band, Vector3.ZERO, Vector3(75, 0, -15), Vector3(1, 1.5, 1))
	var set := part(n, cyl(0.24, 0.16, 0.22, 16), band, Vector3(0, 0.7, 0.1), Vector3(10, 0, -15))
	part(set, gem(0.34, 0.5, 8), mat(stone, 0.2, 0.1, 0.5), Vector3(0, 0.24, 0))
	return n


func _ring_copper() -> Node3D:
	return _ring(mat(Color("#d08b4b"), 0.85, 0.3), Color("#3fd6c0"))


func _ring_gold() -> Node3D:
	return _ring(GOLD, Color("#ffe27a"))


func _ring_ruby() -> Node3D:
	return _ring(SILVER, Color("#ff2a3a"))


func _ring_sapphire() -> Node3D:
	return _ring(SILVER, Color("#3f7dff"))


# --- skills (up_*: game/upgrades.gd, also used by augments) --------------------

func _up_toughness() -> Node3D:
	var n := Node3D.new()
	slab(n, heart(0.8), 0.45, mat(Color("#d81f36"), 0.0, 0.45, 0.15))
	part(n, box(Vector3(1.75, 0.3, 0.6)), IRON, Vector3(0, 0.05, 0.22), Vector3(0, 0, -15))
	for x in [-0.6, 0.0, 0.6]:  # rivets
		part(n, ball(0.07), SILVER, Vector3(x, 0.05 - x * 0.27, 0.52))
	return n


func _up_thrift() -> Node3D:
	var n := Node3D.new()
	part(n, ball(0.6), LEATHER, Vector3(0, 0.5, 0), Vector3.ZERO, Vector3(1, 0.85, 1))
	part(n, cyl(0.15, 0.28, 0.35, 16), LEATHER, Vector3(0, 1.0, 0))
	part(n, torus(0.14, 0.2), GOLD, Vector3(0, 0.95, 0))
	part(n, gem(0.3, 0.8, 6), glow(MANA, 1.4), Vector3(0.3, 1.35, 0.3), Vector3(0, 0, -20))
	part(n, gem(0.15, 0.4, 6), glow(Color("#8fd0ff"), 1.4), Vector3(-0.35, 1.2, 0.4), Vector3(0, 0, 25))
	return n


func _up_inspiration() -> Node3D:
	var n := Node3D.new()
	for i in 4:  # a fan of cards, the last one golden
		var card := part(n, box(Vector3(0.75, 1.1, 0.04)), mat(Color("#5b3a9e") if i < 3 else Color("#ffd75a"), 0.0 if i < 3 else 0.7, 0.45),
			Vector3(0, 0, i * 0.05), Vector3(0, 0, 40 - i * 27))
		card.position += card.transform.basis.y * 0.55
		slab(card, star(4, 0.18, 0.06), 0.02, glow(ARCANE if i < 3 else Color("#fff0a0"), 1.8), Vector3(0, 0.05, 0.02))
	return n


func _up_haste() -> Node3D:
	var n := Node3D.new()
	part(n, gem(0.5, 1.5, 6), glow(MANA, 1.6), Vector3(0.45, 0.2, 0), Vector3(0, 0, -70))
	for i in 3:  # speed streaks
		part(n, cyl(0.12 - i * 0.02, 0.0, 1.5, 8), glow(Color("#9fd8ff"), 1.6), Vector3(-0.7, 0.6 - i * 0.4, 0), Vector3(0, 0, 90))
	return n


func _up_fireproof() -> Node3D:
	var n := Node3D.new()
	for i in 5:  # fire licking up behind the shield
		flame(n, Vector3(-0.7 + i * 0.35, 0.3 - absf(i - 2) * 0.2, -0.3), 1.1 - absf(i - 2) * 0.15, -40 + i * 20)
	part(n, cyl(0.75, 0.75, 0.16, 40), mat(Color("#b3202a"), 0.1, 0.4), Vector3(0, 0.3, 0.1), Vector3(80, 0, 0))
	part(n, torus(0.7, 0.82), GOLD, Vector3(0, 0.3, 0.12), Vector3(80, 0, 0))
	slab(n, star(6, 0.35, 0.15), 0.06, glow(Color("#ffcf5a"), 1.8), Vector3(0, 0.3, 0.2))
	return n


func _up_flow() -> Node3D:
	var n := Node3D.new()
	for i in 7:  # droplets on a rising spiral
		var a := i * 0.95
		var d := Node3D.new()
		d.position = Vector3(cos(a) * 0.6, i * 0.22, sin(a) * 0.6)
		d.scale = Vector3.ONE * (0.6 + i * 0.07)
		n.add_child(d)
		lathe(d, drop_profile(0.25, 0.6), mat(MANA, 0.0, 0.1, 1.0), Vector3.ZERO, 20)
	part(n, torus(0.55, 0.65), glow(Color("#8fd0ff"), 1.2), Vector3(0, -0.1, 0))
	return n


func _up_reservoir() -> Node3D:
	var n := Node3D.new()
	flask(n, round_flask(0.75, 0.2), MANA, 0.85)
	return n


func _up_mana() -> Node3D:
	var n := Node3D.new()
	flask(n, PackedVector2Array([Vector2(0, 0), Vector2(0.45, 0), Vector2(0.5, 0.1), Vector2(0.5, 0.9), Vector2(0.2, 1.25),
		Vector2(0.15, 1.5), Vector2(0.2, 1.6), Vector2(0, 1.6)]), MANA, 0.6)
	return n


func _up_antidote() -> Node3D:
	var n := Node3D.new()
	flask(n, round_flask(0.5, 0.14), Color("#ffc93a"), 0.7)
	for i in 2:  # a green herb tied to the neck
		slab(n, PackedVector2Array([Vector2(0, 0), Vector2(0.15, 0.2), Vector2(0, 0.55), Vector2(-0.15, 0.2)]), 0.03,
			mat(Color("#5fd35a"), 0.0, 0.5, 0.3), Vector3(0.12, 1.2, 0.15), Vector3(0, 0, -50 - 40 * i))
	return n


func _up_channeling() -> Node3D:
	var n := Node3D.new()
	part(n, torus(0.9, 1.0), glow(MANA, 1.4))
	part(n, torus(0.55, 0.6), glow(Color("#8fd0ff"), 1.4))
	for i in 8:  # runes on the circle
		var a := TAU * i / 8.0
		part(n, box(Vector3(0.12, 0.03, 0.22)), glow(Color("#cfeeff"), 1.8), Vector3(cos(a), 0, sin(a)) * 0.78, Vector3(0, -rad_to_deg(a), 0))
	for i in 12:  # mana spiraling up into the center
		var a := i * 0.7
		var r := 0.8 - i * 0.06
		part(n, ball(0.07 + i * 0.005), glow(Color("#6fb8ff"), 2.0), Vector3(cos(a) * r, i * 0.12, sin(a) * r))
	return n


func _up_fleetness() -> Node3D:
	var n := Node3D.new()
	n.rotation_degrees = Vector3(0, -25, 0)
	var boot := PackedVector2Array([Vector2(-0.35, 1.2), Vector2(0.2, 1.2), Vector2(0.22, 0.45), Vector2(0.8, 0.3), Vector2(0.95, 0.12),
		Vector2(0.9, 0), Vector2(-0.4, 0), Vector2(-0.42, 0.3)])
	slab(n, boot, 0.5, LEATHER)
	part(n, box(Vector3(0.6, 0.15, 0.55)), mat(Color("#3a2416"), 0.0, 0.8), Vector3(-0.08, 1.15, 0))  # the cuff
	part(n, box(Vector3(1.4, 0.08, 0.55)), mat(Color("#2a1a10"), 0.0, 0.8), Vector3(0.27, 0.02, 0))  # the sole
	var feather := mat(Color("#f4f6ff"), 0.0, 0.5, 0.2)
	for i in 4:  # the wing at the heel
		slab(n, PackedVector2Array([Vector2(0, -0.08), Vector2(0.75 - i * 0.1, 0), Vector2(0, 0.1)]), 0.04, feather,
			Vector3(-0.3, 0.75, 0.3), Vector3(0, 0, 160 - i * 22))
	for i in 3:  # speed lines
		part(n, cyl(0.03, 0.0, 0.9, 6), glow(Color("#bfe8ff"), 1.5), Vector3(-1.0, 0.3 + i * 0.25, 0.1), Vector3(0, 0, 90))
	return n


func _up_magnetism() -> Node3D:
	var n := Node3D.new()
	n.rotation_degrees = Vector3(0, 0, -30)
	slab(n, arc(0.35, 0.75, 0, PI, 24), 0.4, mat(Color("#d32f2f"), 0.3, 0.35))
	for side in [-1, 1]:
		part(n, box(Vector3(0.4, 0.4, 0.4)), SILVER, Vector3(side * 0.55, -0.2, 0.2))
	for i in 6:  # gold pulled in
		part(n, cyl(0.1, 0.1, 0.03, 16), GOLD, Vector3((i % 3 - 1) * 0.4, -0.75 - (i / 3) * 0.35, 0.2), Vector3(70, i * 30, 0))
	sparks(n, 6, 0.45, -0.6, Color("#ffd75a"), 0.05)
	return n


func _up_damage() -> Node3D:
	var n := Node3D.new()
	n.rotation_degrees = Vector3(0, 0, -40)
	slab(n, PackedVector2Array([Vector2(-0.13, 0), Vector2(0.13, 0), Vector2(0.13, 1.6), Vector2(0, 1.85), Vector2(-0.13, 1.6)]), 0.07,
		mat(Color("#dfe6f0"), 0.9, 0.18))
	part(n, box(Vector3(0.04, 1.5, 0.08)), glow(Color("#ff3a3a"), 1.8), Vector3(0, 0.85, 0.02))  # a glowing fuller
	part(n, box(Vector3(0.8, 0.12, 0.16)), GOLD)
	part(n, cyl(0.07, 0.07, 0.5, 12), LEATHER, Vector3(0, -0.3, 0))
	part(n, ball(0.12), GOLD, Vector3(0, -0.58, 0))
	part(n, gem(0.08, 0.16, 6), glow(Color("#ff3a3a"), 2.0), Vector3(0, 0, 0.1), Vector3(90, 0, 0))
	return n


func _up_harden() -> Node3D:
	var n := Node3D.new()
	part(n, box(Vector3(1.1, 1.1, 1.1)), ICE, Vector3(0, 0.55, 0), Vector3(0, 30, 0))
	part(n, box(Vector3(0.6, 0.6, 0.6)), glow(Color("#bff4ff"), 1.1), Vector3(0, 0.55, 0), Vector3(15, 30, 10))
	for i in 5:  # frost spikes
		part(n, cyl(0.0, 0.08, 0.4, 6), ICE, Vector3(-0.5 + i * 0.25, 1.2, 0.2), Vector3(0, 0, 20 - i * 10))
	return n


func _up_potent_missiles() -> Node3D:
	var n := Node3D.new()
	var head := Node3D.new()  # a big arrowhead flying up right, its trail behind
	head.rotation_degrees = Vector3(0, 0, -45)
	n.add_child(head)
	slab(head, PackedVector2Array([Vector2(0, 1.0), Vector2(0.55, 0.0), Vector2(0.18, 0.15), Vector2(0, -0.1), Vector2(-0.18, 0.15),
		Vector2(-0.55, 0.0)]), 0.25, glow(ARCANE, 1.8))
	slab(head, PackedVector2Array([Vector2(0, 0.7), Vector2(0.25, 0.12), Vector2(0, 0.05), Vector2(-0.25, 0.12)]), 0.3, glow(Color("#f0dcff"), 1.5))
	part(head, cyl(0.2, 0.0, 1.6, 12), glow(Color("#c58cff"), 1.2), Vector3(0, -0.85, 0), Vector3(0, 0, 180))
	sparks(n, 7, 0.75, 0.0, Color("#e7c2ff"), 0.08)
	return n


func _up_more_missiles() -> Node3D:
	var n := Node3D.new()
	part(n, ball(0.3), glow(ARCANE, 1.6), Vector3(-0.7, 0, 0))
	for i in 5:  # a fan of small missiles
		var a := deg_to_rad(-50 + i * 25)
		var d := Vector3(cos(a), sin(a), 0)
		part(n, ball(0.13), glow(Color("#e0b0ff"), 2.0), Vector3(-0.7, 0, 0) + d * 1.3)
		var trail := part(n, cyl(0.1, 0.0, 0.8, 8), glow(ARCANE, 1.2), Vector3(-0.7, 0, 0) + d * 0.85)
		trail.rotation = Vector3(0, 0, a - PI / 2.0)
	return n


func _up_stun() -> Node3D:
	var n := Node3D.new()
	part(n, torus(0.75, 0.82), glow(SPARK, 1.0), Vector3.ZERO, Vector3(-15, 0, 0))
	for i in 5:  # stars circling
		var a := TAU * i / 5.0
		slab(n, star(5, 0.25, 0.11), 0.1, mat(Color("#ffd23a"), 0.3, 0.3, 1.0), Vector3(cos(a) * 0.8, sin(a) * 0.2 - 0.05, sin(a) * 0.8))
	slab(n, bolt(), 0.1, glow(SPARK, 1.8), Vector3(0, 0.15, 0), Vector3.ZERO, Vector3.ONE * 0.35)
	return n


func _up_chaining() -> Node3D:
	var n := Node3D.new()
	var at := [Vector3(-0.9, -0.4, 0), Vector3(0, 0.45, 0.1), Vector3(0.9, -0.3, 0)]
	for p in at:
		orb(n, Color("#3f9cff"), Color("#e6fbff"), p, 0.24)
	for i in 2:  # zigzag arcs between them
		var a: Vector3 = at[i]
		var b: Vector3 = at[i + 1]
		var prev := a
		for k in range(1, 5):
			var t := k / 4.0
			var p := a.lerp(b, t) + (Vector3(0.12 * (1 if k % 2 else -1), 0.1, 0) if k < 4 else Vector3.ZERO)
			var seg := part(n, cyl(0.035, 0.035, prev.distance_to(p), 6), glow(Color("#d8f4ff"), 2.0), (prev + p) / 2.0)
			seg.look_at_from_position(seg.position, p, Vector3.FORWARD)
			seg.rotate_object_local(Vector3.RIGHT, PI / 2.0)
			prev = p
	return n


func _up_hurricane() -> Node3D:
	var n := Node3D.new()
	for i in 7:  # a funnel of wind rings
		part(n, torus(0.15 + i * 0.12, 0.22 + i * 0.13), mat(Color(0.75, 0.95, 1.0, 0.8), 0.0, 0.2, 0.7),
			Vector3(sin(i * 0.9) * 0.1, i * 0.25, 0), Vector3(8 * sin(i), 0, 6 * cos(i)))
	for i in 3:
		snowflake(n, Vector3(-0.9 + i * 0.9, 0.6 + (i % 2) * 0.8, 0.6), 0.16, glow(Color("#e6fbff"), 1.6))
	return n


func _up_ether_charge() -> Node3D:
	var n := Node3D.new()
	part(n, gem(0.45, 1.6, 6), mat(Color("#2f8cff"), 0.2, 0.1, 0.6), Vector3(0, 0.5, 0))
	part(n, gem(0.2, 0.7, 6), glow(Color("#bfe8ff"), 1.2), Vector3(0, 0.45, 0.3))
	for i in 2:
		slab(n, bolt(), 0.06, glow(Color("#fff7c0"), 2.0), Vector3(-0.6 + i * 1.2, 0.5, 0.2), Vector3(0, 0, -20 + 40 * i), Vector3.ONE * 0.35)
	return n


func _up_chill_wind() -> Node3D:
	var n := _hourglass(mat(Color("#cfeeff"), 0.6, 0.2), Color("#bff4ff"))
	for i in 5:  # icicles under the top plate
		part(n, cyl(0.06, 0.0, 0.25 + (i % 2) * 0.15, 6), ICE, Vector3(-0.4 + i * 0.2, 1.47, 0.45))
	snowflake(n, Vector3(0.75, 1.3, 0.3), 0.2, glow(Color("#e6fbff"), 1.6))
	return n


func _up_cooldown() -> Node3D:
	return _hourglass(GOLD, Color("#5fb8ff"))


func _hourglass(frame: Material, sand: Color) -> Node3D:
	var n := Node3D.new()
	n.rotation_degrees = Vector3(0, 0, -12)
	var glass := mat(Color(0.85, 0.95, 1.0, 0.25), 0.0, 0.05)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.rim_enabled = true
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var bulb := PackedVector2Array([Vector2(0, 0.1), Vector2(0.45, 0.12), Vector2(0.5, 0.35), Vector2(0.3, 0.6),
		Vector2(0.07, 0.8), Vector2(0, 0.8)])
	var g := mat(sand, 0.0, 0.3, 0.6)
	lathe(n, PackedVector2Array([Vector2(0, 0.12), Vector2(0.42, 0.14), Vector2(0.32, 0.4), Vector2(0, 0.42)]), g)
	lathe(n, PackedVector2Array([Vector2(0, 1.25), Vector2(0.15, 1.25), Vector2(0.05, 1.45), Vector2(0, 1.45)]), g)
	part(n, cyl(0.03, 0.03, 0.7, 6), glow(sand, 1.2), Vector3(0, 0.75, 0))
	lathe(n, bulb, glass)
	var top := lathe(n, bulb, glass, Vector3(0, 1.6, 0))
	top.scale = Vector3(1, -1, 1)
	for y in [0.05, 1.55]:
		part(n, cyl(0.62, 0.62, 0.12, 6), frame, Vector3(0, y, 0))
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		part(n, cyl(0.05, 0.05, 1.5, 8), frame, Vector3(cos(a) * 0.52, 0.8, sin(a) * 0.52))
	return n


func _up_cone_of_ice() -> Node3D:
	var n := Node3D.new()
	for i in 7:  # shards fanning out from a point
		var a := deg_to_rad(-30 + i * 10)
		var len := 0.9 + (i % 3) * 0.35
		part(n, gem(0.15 + (i % 2) * 0.05, len, 5), ICE, Vector3(cos(a), sin(a), 0) * (0.4 + len * 0.45) + Vector3(-0.9, 0, (i % 2) * 0.2),
			Vector3(0, 0, rad_to_deg(a) - 90))
	snowflake(n, Vector3(-0.9, 0, 0.1), 0.18, glow(Color("#e6fbff"), 1.8))
	return n


func _up_embers() -> Node3D:
	var n := Node3D.new()
	var coal := mat(Color("#2a1a14"), 0.0, 0.9)
	var hot := mat(Color("#ff4a12"), 0.0, 0.6, 0.9)
	for i in 11:  # a heap of coals, glowing between the dark ones
		var a := i * 2.4
		var r := 0.1 + 0.07 * i
		part(n, gem(0.3, 0.4, 5), coal if i % 2 else hot, Vector3(cos(a) * r, 0.35 - r * 0.35, sin(a) * r), Vector3(i * 20, i * 40, i * 15))
	flame(n, Vector3(0, 0.35, 0.1), 0.7)
	flame(n, Vector3(0.35, 0.25, 0.2), 0.45, -15)
	sparks(n, 7, 0.6, 1.1, Color("#ffb347"), 0.05)
	return n


func _up_immolation() -> Node3D:
	var n := Node3D.new()
	part(n, cyl(0.25, 0.3, 1.6, 8), WOOD, Vector3(0, 0.8, 0))
	part(n, box(Vector3(1.2, 0.18, 0.18)), WOOD, Vector3(0, 1.2, 0))
	part(n, ball(0.28), WOOD, Vector3(0, 1.75, 0))
	for i in 6:
		flame(n, Vector3(-0.5 + i * 0.2, 0.15 + (i % 2) * 0.3, 0.3), 0.9 - abs(i - 2.5) * 0.12, -15 + i * 6)
	return n


func _up_explode() -> Node3D:
	var n := Node3D.new()
	part(n, ball(0.5), glow(Color("#ffb03a"), 1.6))
	for i in 12:  # spikes of fire bursting out
		var dir := Vector3(cos(i * 2.4) * sin(i * 0.9 + 0.3), cos(i * 0.9 + 0.3), sin(i * 2.4) * sin(i * 0.9 + 0.3)).normalized()
		var spike := part(n, cyl(0.0, 0.2, 0.8, 8), glow(FIRE, 1.6), dir * 0.65)
		spike.basis = Basis(Quaternion(Vector3.UP, dir))
	part(n, torus(1.0, 1.1), glow(Color("#ff9a3a"), 1.2), Vector3.ZERO, Vector3(-60, 0, 0))
	return n


func _up_ward() -> Node3D:
	var n := Node3D.new()
	part(n, cyl(0.8, 0.8, 0.2, 40), mat(Color("#3a5f9a"), 0.6, 0.4), Vector3.ZERO, Vector3(75, 0, 0))
	part(n, torus(0.75, 0.88), IRON, Vector3.ZERO, Vector3(75, 0, 0))
	part(n, torus(0.35, 0.42), glow(MANA, 1.8), Vector3(0, 0, 0.12), Vector3(75, 0, 0))
	slab(n, star(4, 0.32, 0.1), 0.05, glow(Color("#9fe4ff"), 2.0), Vector3(0, 0.0, 0.1), Vector3(-15, 0, 0))
	return n


func _up_fortune() -> Node3D:
	var n := Node3D.new()
	coin(n, Vector3(0, 0, 0), Vector3(55, 0, 0), 0.7)
	for i in 4:  # a four-leaf clover in front, the leaves' points to its heart
		var a := deg_to_rad(90 * i + 45)
		slab(n, heart(0.36), 0.06, mat(Color("#3fbf4a"), 0.0, 0.45, 0.25),
			Vector3(0.55, -0.15, 0.6) + Vector3(cos(a), sin(a), 0) * 0.3, Vector3(0, 0, rad_to_deg(a) - 90))
	part(n, cyl(0.04, 0.04, 0.6, 8), mat(Color("#2f8f3a"), 0.0, 0.5), Vector3(0.75, -0.6, 0.62), Vector3(0, 0, 30))
	return n


func _up_insight() -> Node3D:
	var n := Node3D.new()
	slab(n, star(6, 1.0, 0.55), 0.15, mat(Color("#ffc94a"), 0.7, 0.55))
	part(n, ball(0.55), mat(Color("#f4f0e6"), 0.0, 0.35), Vector3(0, 0, 0.1), Vector3.ZERO, Vector3(1.25, 0.75, 0.6))
	part(n, ball(0.3), glow(Color("#2f9cff"), 1.6), Vector3(0, 0, 0.27), Vector3.ZERO, Vector3(1, 1, 0.5))
	part(n, ball(0.13), mat(Color("#05080f")), Vector3(0, 0, 0.4), Vector3.ZERO, Vector3(1, 1, 0.5))
	part(n, ball(0.06), glow(Color.WHITE, 2.0), Vector3(-0.09, 0.09, 0.45))
	return n


func _up_precision() -> Node3D:
	var n := Node3D.new()
	var t := Node3D.new()
	t.rotation_degrees = Vector3(75, 0, 0)
	n.add_child(t)
	for i in 4:  # rings, outside in
		part(t, cyl(0.9 - i * 0.22, 0.9 - i * 0.22, 0.15 + i * 0.02, 40), mat(Color("#d32f2f") if i % 2 == 0 else Color("#f4ece0"), 0.0, 0.5))
	var arrow := Node3D.new()
	arrow.position = Vector3(0, 0.05, 0.12)
	arrow.rotation_degrees = Vector3(-20, 0, 35)
	n.add_child(arrow)
	var shaft := part(arrow, cyl(0.07, 0.07, 1.5, 8), mat(Color("#e8c890"), 0.0, 0.6), Vector3(-0.75, 0, 0), Vector3(0, 0, 90))
	for k in 3:  # the fletching
		part(shaft, box(Vector3(0.03, 0.4, 0.3)), glow(Color("#ffcf5a"), 1.3), Vector3(0, 0.65, 0), Vector3(0, 60 * k, 0))
	return n
