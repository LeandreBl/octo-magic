class_name Map3D
extends Node3D
## The graveyard in 3D, on the 2D map's layout (map.json's obstacles are what
## stands here): a shader ground (grass, dirt, cobbled paths from
## ground_mask.png, tools/ground_mask.py), the props of props.json (tombs,
## graves, trees, crypts, lamps... in ground.png's pixels), the outer wall on
## the out-of-bounds polygon, the woods beyond it, mist, the lamps' flickering
## lights. What stands between the camera and the local mage (crowns, roofs)
## turns see-through around it. Child of the Arena; nothing here plays.

const ART := "res://assets/maps/graveyard/"
const ARGILE := "res://assets/models/argile/map/"  # the owner's Argile Forge models (README there)
const TWO_SIDED := ["dirt"]  # models with faces turned inside out (drawn from both sides)
const TOMBS := ["grave_round", "grave_cross", "grave_gothic", "grave_broken", "grave_obelisk"]
const M := Arena.SCALE * View.PX  # meters per pixel of the map's pictures
const OUT := 40.0  # m of ground and woods around the arena, as far as the camera sees
const CHUNK := 12.0  # m: the ground's and grass's tiles: each one a draw, lit by the lamps near it (up to 11: project.godot's max_lights_per_object)
const LAMP_COLOR := Color(1.0, 0.6, 0.28)
const LAMP_RANGE := 9.5  # m: an island of light, the dark between lamps
const LAMP_ENERGY := 7.0
const LAMP_HEIGHT := 3.0  # m, a lamp post
const LAMP_GLASS := 0.8  # of its height: its lantern's middle
const FENCE := 2.0  # m: an iron fence's sections, post to post
const FENCE_HEIGHT := 1.3  # m
const WALL_SECTION := 4.0  # m: the outer wall's stretches of stone
const WOODS_CHUNK := 16.0  # m: the woods' squares, culled one by one
const TREE_SPREAD := 1.7  # a tree's crown, times its trunk's polygon
const WALL_HEIGHT := 2.4  # m
const SEE_RADIUS := 2.4  # m around the mage, at its distance, where what is in front turns see-through
const MIST := Color(0.42, 0.5, 0.68)
const CASTLE := Rect2(470, 0, 600, 312)  # picture px: the wall's notch at the top, where the castle's gate stands
const GATEHOUSE_HEIGHT := 11.0  # m: its spires' tips just in view from the stairs
## The castle's ramparts along the top walls, out of the notch: their towers'
## spots (picture px), a curtain wall between each two, a few meters beyond the
## graveyard's wall.
const RAMPARTS := [
	[[520, 10], [399, 36], [255, 60], [109, 98], [-90, 130]],
	[[1021, 12], [1169, 64], [1399, 110], [1626, 150]],
]
const CASTLE_BACK := 330.0  # world px: no woods above this line, the castle's ground (ramparts, keep)
const WINDOWS := 3.0  # the castle's painted windows, their glow (emission of the warm bright texels)
const STONE := Color(1.5, 1.5, 1.6)  # the castle's dark painted stone and slate, lifted so it reads at night
const PILLAR_EVERY := 7.0  # m along the wall
const MAGES_LIT := 8
const MAGE_LIGHT := Color(0.6, 0.7, 1.0)
const TUFTS := 10.0  # grass tufts per square meter of grass

static var _meshes := {}  # model path -> its Mesh
static var _mats := {}  # [texture, tint] -> the shared see-through material

var lamps: Array[OmniLight3D] = []
var _mage_lights: Array[OmniLight3D] = []
var _grass_mat := ShaderMaterial.new()
var _tufts: Array[MultiMesh] = []  # the grass, per ground tile: its share shown at the graphics quality
var _flowers: Array[Vector2] = []  # world m: the angel's flower bed, besides the mask's flowers
static var _halo_mesh := _make_halo()
var reticle := MeshInstance3D.new()
var _props: Array = JSON.parse_string(FileAccess.get_file_as_string(ART + "props.json"))
var _holes := PackedVector4Array()  # open graves' pits, world m: center x, z, half sizes, for the ground to open
var _hole_turns := PackedFloat32Array()


## A picture pixel of the map (ground.png) as a 3D point.
static func at(p: Array, h := 0.0) -> Vector3:
	return View.at(Vector2(p[0], p[1]) * Arena.SCALE, h)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # lamps and the mage's light behind the title menu (the world paused)
	for e in _props:
		call("_" + e.kind, e)
	_wall()
	_woods()
	_ground()
	_grass()
	Quality.hub.changed.connect(_quality)
	_quality()
	_blossoms()
	_mist()
	reticle.mesh = TorusMesh.new()
	reticle.mesh.inner_radius = 0.32
	reticle.mesh.outer_radius = 0.38
	reticle.mesh.rings = 32
	reticle.material_override = View.glow(Color(0.6, 0.85, 1.0), 2.5, 0.8)
	reticle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(reticle)


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0  # real time: they flicker behind the menus too
	for i in lamps.size():  # a candle's flicker: two beats, and now and then a dip
		var l := lamps[i]
		var dip := 0.75 if sin(t * 1.7 + i * 2.3) > 0.97 else 1.0
		l.light_energy = LAMP_ENERGY * dip * (1.0 + 0.07 * sin(t * 9.0 + i) * sin(t * 5.3 + i * 1.7))
	var main := get_parent().get_parent()
	var p: Node2D = main.local_player() if main and main.has_method("local_player") else null
	var mage := View.at(p.global_position) if p else Vector3(0, -100, 0)
	for m in _mats.values():
		m.set_shader_parameter("mage", mage)
	_grass_mat.set_shader_parameter("mage", mage)
	var mages := get_tree().get_nodes_in_group("players")
	for i in MAGES_LIT:  # a soft cold light over every mage: the night never swallows them
		if i >= _mage_lights.size():
			var l := OmniLight3D.new()
			l.light_color = MAGE_LIGHT
			l.omni_range = 8.0  # the graves and paths around it: the lamps and spells light the rest
			l.omni_attenuation = 1.1
			l.light_energy = 3.0
			add_child(l)
			_mage_lights.append(l)
		_mage_lights[i].visible = i < mages.size()
		if i < mages.size():
			_mage_lights[i].position = View.at(mages[i].global_position, 2.6)
	reticle.visible = p != null and View.world != null and View.world.title == 0.0 and not get_tree().paused and not Settings.pad
	if reticle.visible:
		reticle.position = View.at(View.world.ground(), 0.04)
		reticle.rotation.y = t * 1.5


## A model's mesh (each model of the packs is one mesh), loaded once.
static func mesh(path: String) -> Mesh:
	if not _meshes.has(path):
		var scene: Node = load(path).instantiate()
		var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D")[0] if not scene is MeshInstance3D else scene
		_meshes[path] = mi.mesh
		scene.free()
	return _meshes[path]


## The see-through material of a texture (the packs' atlases) or a plain
## color (null: built in code, a stone grain added), shared by every prop of it.
static func material(tex: Texture2D, tint := Color.WHITE, sway := 0.0, two_sided := false, windows := 0.0) -> ShaderMaterial:
	var key := [tex, tint, sway, two_sided, windows]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = _PROP_TWO_SIDED if two_sided else _PROP
		if tex:
			m.set_shader_parameter("albedo_tex", tex)
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("grain", 0.0 if tex else 0.35)
		m.set_shader_parameter("sway", sway)
		m.set_shader_parameter("windows", windows)
		m.set_shader_parameter("radius", SEE_RADIUS * (2.6 if sway > 0.0 else 1.0))  # trees clear a wider way: their limbs slash across the view
		_mats[key] = m
	return _mats[key]


## An Argile model (ARGILE/<name>.glb) at a world point (see place()).
func model(name: String, pos: Vector3, turn: float, size: Vector3, tint := Color.WHITE, sway := 0.0, windows := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh(ARGILE + name + ".glb")
	var src := mi.mesh.surface_get_material(0)
	mi.material_override = material(src.albedo_texture if src is BaseMaterial3D else null, tint, sway, name in TWO_SIDED, windows)
	mi.transform = place(name, pos, turn, size)
	add_child(mi)
	return mi


## Where an Argile model stands at a world point: its base on the ground,
## centered, turned `turn` around y (its front is +z). `size`: the meters it
## spans along its x, y, z; a 0 keeps the proportions (x's scale, or y's when
## x is 0).
static func place(name: String, pos: Vector3, turn: float, size: Vector3) -> Transform3D:
	var box := mesh(ARGILE + name + ".glb").get_aabb()
	var s := size / box.size
	var k := s.x if size.x > 0.0 else s.y
	var b := Basis(Vector3.UP, turn).scaled_local(Vector3(k, s.y if size.y > 0.0 else k, s.z if size.z > 0.0 else k))
	return Transform3D(b, pos - b * Vector3(box.get_center().x, box.position.y, box.get_center().z))


## The turn of a model facing a 2D heading (degrees; 90 is down the screen,
## toward the camera).
static func facing(deg: float) -> float:
	return View.yaw(deg_to_rad(deg)) + PI


## A box or other primitive of plain stone, at a world point.
func block(m: Mesh, pos: Vector3, turn := 0.0, tint := Color(0.42, 0.42, 0.48)) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = material(null, tint)
	mi.position = pos
	mi.rotation.y = turn
	add_child(mi)
	return mi


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


## A row of a model from a to b (world), in sections of about `section` m,
## each `h` m high and `d` m deep.
func row(name: String, a: Vector3, b: Vector3, section: float, h: float, d: float, tint := Color.WHITE) -> void:
	var n := maxi(1, roundi(a.distance_to(b) / section))
	var w := a.distance_to(b) / n
	for k in n:
		model(name, a.lerp(b, (k + 0.5) / n), -atan2(b.z - a.z, b.x - a.x), Vector3(w, h, d), tint)


## A lit lantern centered at a world point: its flickering light, a halo, a
## flame that blooms; with `lantern`, its own glass, iron base and cap (else
## a model's lantern holds the flame).
func light(pos: Vector3, lantern := true) -> void:
	var l := OmniLight3D.new()
	l.light_color = LAMP_COLOR
	l.omni_range = LAMP_RANGE
	l.omni_attenuation = 1.0
	l.light_energy = LAMP_ENERGY
	l.position = pos
	add_child(l)
	lamps.append(l)
	var glass := MeshInstance3D.new()
	glass.mesh = box(Vector3(0.34, 0.46, 0.34) * (1.0 if lantern else 0.6))
	glass.material_override = View.glow(LAMP_COLOR, 3.0, 1.0, false)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glass.position = pos
	add_child(glass)
	var halo := MeshInstance3D.new()  # the glow around it, a soft disc facing the camera
	halo.mesh = _halo_mesh
	halo.position = pos
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)
	if not lantern:
		return
	var iron := Color(0.1, 0.1, 0.11)
	block(box(Vector3(0.44, 0.07, 0.44)), pos - Vector3(0, 0.26, 0), PI / 4.0, iron)
	var cap := CylinderMesh.new()
	cap.top_radius = 0.02
	cap.bottom_radius = 0.32
	cap.height = 0.22
	cap.radial_segments = 4
	block(cap, pos + Vector3(0, 0.34, 0), PI / 4.0, iron)


# --- props.json, by kind ---------------------------------------------------

## A gravestone on its slab's polygon, facing down the screen (the camera).
func _tomb(e: Dictionary) -> void:
	model(TOMBS[absi(hash(e.at)) % TOMBS.size()], at(e.at), facing(e.turn + 90.0), Vector3(e.size[0] * M, 0, 0))


## A flat ledger stone over a tomb.
func _slab(e: Dictionary) -> void:
	model("slab", at(e.at), -deg_to_rad(e.turn), Vector3(e.size[0] * M, 0, e.size[1] * M))


## An iron fence from at to to, in sections between stone posts.
func _fence(e: Dictionary) -> void:
	row("fence", at(e.at), at(e.to), FENCE, FENCE_HEIGHT, 0.5)


## An open grave: its pit (the ground opens over it), the lid shoved aside,
## a heap of dirt.
func _grave(e: Dictionary) -> void:
	var turn := -deg_to_rad(e.turn)
	var c := at(e.at)
	var size := Vector2(e.size[0], e.size[1]) * M
	var pit := Vector2(size.x * 0.55, size.y * 0.5)
	var dir := Vector3(cos(-turn), 0.0, sin(-turn))  # the long side, in the ground plane
	var pc := c - dir * size.x * 0.18
	_holes.append(Vector4(pc.x, pc.z, pit.x / 2.0, pit.y / 2.0))
	_hole_turns.append(turn)
	var depth := 1.2
	var deep := Color(0.06, 0.045, 0.035)
	for s in [-1, 1]:  # the pit's walls and floor, dirt darkening downward
		block(box(Vector3(pit.x, depth, 0.05)), pc + Vector3(0, -depth / 2.0, 0) + dir.rotated(Vector3.UP, PI / 2.0) * s * pit.y / 2.0, turn, deep)
		block(box(Vector3(0.05, depth, pit.y)), pc + Vector3(0, -depth / 2.0, 0) + dir * s * pit.x / 2.0, turn, deep)
	block(box(Vector3(pit.x, 0.05, pit.y)), pc + Vector3(0, -depth, 0), turn, Color(0.05, 0.035, 0.03))
	var lid := model("lid", c, turn, Vector3.ONE)  # the model stands up: laid down on its back, across the pit's end
	var lb := lid.mesh.get_aabb()
	var b := Basis(Vector3.UP, turn + PI / 2.0) * Basis(Vector3.RIGHT, -PI / 2.0 + 0.2) * Basis.from_scale(Vector3(size.y * 0.6 / lb.size.x, size.x * 0.32 / lb.size.y, 1.0))
	lid.transform = Transform3D(b, c + dir * size.x * 0.28 + Vector3(0, 0.15, 0) - b * lb.get_center())
	var heap := size.y * 0.5  # m wide, in the model's own proportions (stretched, it reads as a slab)
	var side := pit.y / 2.0 + heap * 0.55  # beside the pit, clear of its edge (nothing of it shows down the hole)
	model("dirt", pc + dir.rotated(Vector3.UP, PI / 2.0) * side - Vector3(0, heap * 0.08, 0), turn, Vector3(heap, 0, 0), Color(2.2, 2.0, 1.9))  # a tall heap of fresh soil that catches the moonlight, its square base plate sunk under the ground
	var glow := OmniLight3D.new()  # what crawls out glows a little green, deep down
	glow.light_color = Color(0.4, 1.0, 0.5)
	glow.light_energy = 0.5
	glow.omni_range = 1.6
	glow.position = pc + Vector3(0, -0.6, 0)
	add_child(glow)


## A dead tree, its canopy about TREE_SPREAD times its trunk's polygon.
func _dead_tree(e: Dictionary) -> void:
	var k := absi(hash(e.at))
	model(["dead_tree", "dead_tree2"][k % 2], at(e.at), float(k % 360), Vector3(e.size * M * TREE_SPREAD, 0, 0), Color.WHITE, 0.012)


func _tree(e: Dictionary) -> void:
	model("pine", at(e.at), float(absi(hash(e.at)) % 360), Vector3(e.size * M * TREE_SPREAD, 0, 0), Color.WHITE, 0.01)


## A slender dark cypress (no collision: the 2D map had them up in the air).
func _cypress(e: Dictionary) -> void:
	model("cypress", at(e.at), float(absi(hash(e.at)) % 360), Vector3(0, 5.0, 0), Color.WHITE, 0.008)


## A lamp post, its lantern lit.
func _lamp(e: Dictionary) -> void:
	model("lamp", at(e.at), 0.0, Vector3(0, LAMP_HEIGHT, 0))
	light(at(e.at, LAMP_HEIGHT * LAMP_GLASS), false)


## A lantern hung on a building or a pillar, at its height; or on a short
## lamp post ("post").
func _lantern(e: Dictionary) -> void:
	var h: float = e.get("h", 1.5)
	if e.get("post", false):
		model("lamp", at(e.at), 0.0, Vector3(0, (h + 0.3) / LAMP_GLASS, 0))
	light(at(e.at, h + 0.3), not e.get("post", false))


## A gothic mausoleum on its polygon (one of two), its door toward face.
func _crypt(e: Dictionary) -> void:
	model(["mausoleum", "mausoleum2"][absi(hash(e.at)) % 2], at(e.at), facing(e.face), Vector3(minf(e.size[0], e.size[1]) * M, 0, 0))


## The angel in the middle on her pedestal, a flower bed around.
func _angel(e: Dictionary) -> void:
	var c := at(e.at)
	var w: float = e.size[0] * M
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	for k in 140:  # the flower bed around the pedestal
		var a := rng.randf() * TAU
		var r := rng.randf_range(w * 0.62, w * 0.62 + 1.1)
		_flowers.append(Vector2(c.x, c.z) + Vector2.from_angle(a) * Vector2(r, r * 0.8))
	model("angel", c, facing(90.0), Vector3(w, 0, e.size[1] * M))


## The round temple: gothic columns under a dome, an angel on top, its
## brazier and the dome's lantern glowing (its light: a lantern of props.json).
func _rotunda(e: Dictionary) -> void:
	model("rotunda", at(e.at), facing(90.0), Vector3(e.size * M * 2.0, 0, 0), Color(1.3, 1.3, 1.4), 0.0, WINDOWS)


# --- the rest of the world ---------------------------------------------------

## The outer wall on the out-of-bounds polygon's inner edges: stone, with
## pillars at its corners and every few meters; an iron fence along the
## bottom, the gate in its middle. The castle stands in the notch at the top.
func _wall() -> void:
	var ring := _ring()
	var inside := Rect2(Vector2.ZERO, Arena.RECT.size).grow(-2.0)
	var castle := Rect2(CASTLE.position * Arena.SCALE, CASTLE.size * Arena.SCALE)
	var bottom := Arena.RECT.size.y * 0.85
	var gate := Arena.RECT.size.x / 2.0
	var pillars: Array[Vector2] = []
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		if not (inside.has_point(a) and inside.has_point(b)) or a.distance_to(b) < 4.0 or (castle.has_point(a) and castle.has_point(b)):
			continue
		var n := (b - a).orthogonal().normalized()
		if not Geometry2D.is_point_in_polygon((a + b) / 2.0 + n * 6.0, ring):
			n = -n  # out, into the solid side
		var fence := (a.y + b.y) / 2.0 > bottom
		var thick := 10.0 if fence else 20.0
		var a3 := View.at(a + n * thick / 2.0)
		var b3 := View.at(b + n * thick / 2.0)
		var turn := -(b - a).angle()
		if fence and minf(a.x, b.x) < gate and maxf(a.x, b.x) > gate:  # the gate: an arch, its own pillars at its ends
			for q in [a, b]:
				pillars.append(q + n * thick / 2.0)
			model("gate", (a3 + b3) / 2.0, turn, Vector3(a3.distance_to(b3), 0, 1.2))
		elif fence:
			row("fence", a3, b3, FENCE * 1.6, FENCE_HEIGHT * 1.3, 0.6)
		else:
			row("wall", a3, b3, WALL_SECTION, WALL_HEIGHT, thick * View.PX)
		var n_mid := floori(a.distance_to(b) * View.PX / PILLAR_EVERY)
		for k in n_mid + 1:
			var q := a.lerp(b, float(k) / (n_mid + 1)) + n * thick / 2.0
			if pillars.all(func(o): return o.distance_to(q) > 1.5 / View.PX):
				pillars.append(q)
				pillar(View.at(q), turn)


## A stone pillar with a pointed top, a wall's or the fence's.
func pillar(p: Vector3, turn: float) -> void:
	model("pillar", p, turn, Vector3(1.0, WALL_HEIGHT + 1.2, 1.0))


## The castle: its gatehouse in the wall's notch at the top, the gate at the
## top of the stairs; towers at the notch's corners, curtain walls between;
## the keep behind; ramparts and towers along the top walls (RAMPARTS). It
## stands on solid ground only (the notch, beyond the wall): nothing plays.
func _castle(_e: Dictionary) -> void:
	var rect := PackedVector2Array([CASTLE.position, Vector2(CASTLE.end.x, CASTLE.position.y), CASTLE.end, Vector2(CASTLE.position.x, CASTLE.end.y)])
	for k in rect.size():
		rect[k] *= Arena.SCALE
	for poly in Geometry2D.intersect_polygons(_ring(), rect):
		var terrace := MeshInstance3D.new()
		terrace.mesh = extrude(poly, 0.6)
		terrace.material_override = material(null, Color(0.3, 0.3, 0.34))
		add_child(terrace)
	var front := facing(90.0)
	model("castle_keep", at([771, 40]), front, Vector3(0, 24.0, 0), STONE, 0.0, WINDOWS)
	model("castle_gatehouse", at([771, 168]), front, Vector3(0, GATEHOUSE_HEIGHT, 0), STONE, 0.0, WINDOWS)
	for x in [560, 985]:  # the notch's corners
		model("castle_tower", at([x, 230]), front, Vector3(0, 13.0, 0), STONE, 0.0, WINDOWS)
	for side in [[[590, 262], [700, 262]], [[842, 262], [955, 262]], [[522, 10], [538, 200]], [[1021, 12], [1004, 200]]]:  # curtain walls, gatehouse to corner tower; the notch's sides, ramparts to corner tower (no outer wall there)
		row("castle_wall", at(side[0]), at(side[1]), 7.0, 6.0, 1.6, STONE)
	for side in RAMPARTS:
		for k in side.size() - 1:
			row("castle_wall", at(side[k]), at(side[k + 1]), 7.0, 6.0, 1.6, STONE)
		for k in range(1, side.size()):
			model("castle_tower", at(side[k]), front, Vector3(0, 10.0, 0), STONE, 0.0, WINDOWS)
			_window_light(at(side[k]) + Vector3(0, 3.0, 2.2))
	for x in [560, 985]:
		_window_light(at([x, 230]) + Vector3(0, 3.5, 2.6))
	var gate := OmniLight3D.new()  # firelight from the gateway, down the stairs
	gate.light_color = Color(1.0, 0.55, 0.25)
	gate.omni_range = 7.0
	gate.light_energy = 1.5
	gate.position = at([771, 214], 2.0)
	add_child(gate)
	lamps.append(gate)
	for k in 4:  # the stairs, barely raised: the mages walk them flat
		block(box(Vector3(96 * M, 0.05 * (4 - k), 16 * M)), at([769, 290 - k * 18], 0.025 * (4 - k)), 0.0, Color(0.4, 0.4, 0.44))


## The warm spill of a tower's lit windows on what stands below it.
func _window_light(pos: Vector3) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.62, 0.3)
	l.omni_range = 6.0
	l.light_energy = 1.2
	l.position = pos
	add_child(l)


## A prism of a polygon (world px), h m high: its top and its sides.
static func extrude(poly: PackedVector2Array, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tris := Geometry2D.triangulate_polygon(poly)
	var cw := Geometry2D.is_polygon_clockwise(poly)
	for k in range(0, tris.size(), 3):
		for j in ([0, 2, 1] if cw else [0, 1, 2]):
			st.add_vertex(View.at(poly[tris[k + j]], h))
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var quad := [View.at(a), View.at(b), View.at(b, h), View.at(a), View.at(b, h), View.at(a, h)]
		if not cw:
			quad = [quad[0], quad[2], quad[1], quad[3], quad[5], quad[4]]
		for v in quad:
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## The out-of-bounds polygon: the biggest one, all around the arena.
static func _ring() -> PackedVector2Array:
	return Arena.polygons.reduce(func(a, p): return p if p.size() > a.size() else a, PackedVector2Array())


## Woods beyond the wall, as far as the camera sees: pines and dead trees
## (light models) on a jittered grid, none on the arena's ground; one
## MultiMesh per kind and WOODS_CHUNK square, so what is off screen is culled.
func _woods() -> void:
	var ring := _ring()
	var area := Arena.RECT.grow(OUT / View.PX)
	var step := 3.2 / View.PX
	var kinds := ["pine_lo", "dead_lo"]
	var chunks := {}  # [chunk, kind] -> its trees' transforms
	var rng := RandomNumberGenerator.new()
	rng.seed = 521
	var y := area.position.y
	while y < area.end.y:
		var x := area.position.x
		while x < area.end.x:
			var p := Vector2(x, y) + Vector2(rng.randf(), rng.randf()) * step * 0.8
			var road := absf(p.x - Arena.RECT.size.x / 2.0) < 160.0 and p.y > Arena.RECT.end.y - 200.0  # the way out of the gate stays open
			var k := 0 if rng.randf() < 0.7 else 1
			var turn := rng.randf() * TAU
			var h := rng.randf_range(0.8, 1.3) * (6.5 if k == 0 else 4.5)
			if not road and _clear(p, ring):
				var key := [Vector2i((p * View.PX / WOODS_CHUNK).floor()), k]
				if not chunks.has(key):
					chunks[key] = []
				chunks[key].append(place(kinds[k], View.at(p), turn, Vector3(0, h, 0)))
			x += step
		y += step
	for key in chunks:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh(ARGILE + kinds[key[1]] + ".glb")
		mm.instance_count = chunks[key].size()
		for i in chunks[key].size():
			mm.set_instance_transform(i, chunks[key][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		var src := mm.mesh.surface_get_material(0)
		mmi.material_override = material(src.albedo_texture if src is BaseMaterial3D else null, Color(0.8, 0.8, 0.85), 0.01)
		add_child(mmi)


## Whether a tree may stand at p (world px) outside the wall: off the walkable
## ground and the wall's foot, and off the castle's ground (the top).
func _clear(p: Vector2, ring: PackedVector2Array) -> bool:
	if p.y < CASTLE_BACK:
		return false
	if not Arena.RECT.has_point(p):
		return true
	if not Geometry2D.is_point_in_polygon(p, ring):
		return false
	for k in 8:
		if not Geometry2D.is_point_in_polygon(p + Vector2.from_angle(k * TAU / 8.0) * 90.0, ring):
			return false
	return true


## The ground: tiles of one shader (grass, dirt, cobbles, flowers from the
## mask; forest floor beyond the arena), open over the graves' pits.
func _ground() -> void:
	var m := ShaderMaterial.new()
	m.shader = _GROUND
	m.set_shader_parameter("mask", load(ART + "ground_mask.png"))
	m.set_shader_parameter("rect_m", Arena.RECT.size * View.PX)
	_holes.resize(8)
	_hole_turns.resize(8)
	m.set_shader_parameter("holes", _holes)
	m.set_shader_parameter("hole_turns", _hole_turns)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * CHUNK
	var lo := View.at(Arena.RECT.position) - Vector3(OUT, 0, OUT)
	var hi := View.at(Arena.RECT.end) + Vector3(OUT, 0, OUT)
	var x := lo.x
	while x < hi.x:
		var z := lo.z
		while z < hi.z:
			var tile := MeshInstance3D.new()
			tile.mesh = plane
			tile.material_override = m
			tile.position = Vector3(x + CHUNK / 2.0, 0.0, z + CHUNK / 2.0)
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(tile)
			z += CHUNK
		x += CHUNK


## Tufts of grass blades where the mask is grass (not on paths, dirt nor
## under the obstacles), one MultiMesh per ground tile; they sway, and bend
## away from the local mage.
func _grass() -> void:
	_grass_mat.shader = _GRASS
	var tuft := _tuft()
	var mask: Image = load(ART + "ground_mask.png").get_image()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var arena := Rect2(Vector2.ZERO, Arena.RECT.size * View.PX)
	var x := 0.0
	while x < arena.size.x:
		var z := 0.0
		while z < arena.size.y:
			var spots: Array[Transform3D] = []
			for k in int(CHUNK * CHUNK * TUFTS):
				var p := Vector2(x, z) + Vector2(rng.randf(), rng.randf()) * CHUNK
				if not arena.has_point(p):
					continue
				var m := mask.get_pixelv(Vector2i(p / arena.size * Vector2(mask.get_size())).clamp(Vector2i.ZERO, mask.get_size() - Vector2i.ONE))
				var w := p / View.PX
				if m.r > 0.3 or m.g > 0.4 or rng.randf() < 0.25 or Arena.slide(w, Vector2.ZERO, 6.0) != w and Arena.boxes.any(func(b): return b.has_point(w)):
					continue
				if m.b > 0.3 and rng.randf() < 0.5:
					_flowers.append(p)
				var sc := rng.randf_range(0.7, 1.3) * (1.4 if m.b > 0.3 else 1.0)
				spots.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.8, 1.3), sc)), Vector3(p.x, 0.0, p.y)))
			if spots:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = tuft
				mm.instance_count = spots.size()
				for i in spots.size():
					mm.set_instance_transform(i, spots[i])
				_tufts.append(mm)
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.material_override = _grass_mat
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mmi)
			z += CHUNK
		x += CHUNK


## The grass at the graphics quality: a share of each tile's tufts (in a
## random order: an even thinning), none drawn at all on low.
func _quality() -> void:
	for mm in _tufts:
		mm.visible_instance_count = roundi(mm.instance_count * Quality.s.grass)


## Red blossoms over the grass: the mask's flower patches and the angel's bed.
func _blossoms() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bud := SphereMesh.new()
	bud.radius = 0.055
	bud.height = 0.08
	bud.radial_segments = 6
	bud.rings = 3
	mm.mesh = bud
	mm.instance_count = _flowers.size() * 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in mm.instance_count:
		var f := _flowers[i / 3] + Vector2(rng.randf_range(-0.15, 0.15), rng.randf_range(-0.15, 0.15))
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * rng.randf_range(0.7, 1.3)), Vector3(f.x, rng.randf_range(0.2, 0.4), f.y)))
		mm.set_instance_color(i, Color(0.5, 0.03, 0.03).lerp(Color(0.75, 0.2, 0.06), rng.randf() * 0.5))
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.emission_enabled = true
	m.emission = Color(0.1, 0.01, 0.005)  # they still read red under the moon
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


## A lamp's halo: a camera-facing disc, warm, fading out from its middle.
static func _make_halo() -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 2.2
	var m := ShaderMaterial.new()
	m.shader = _shader("""
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;  // fog over an additive quad lights its whole square
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float a = pow(max(0.0, 1.0 - d), 2.5) * (0.9 + 0.1 * sin(TIME * 9.0) * sin(TIME * 5.3));
	ALBEDO = vec3(1.0, 0.55, 0.22) * a * 0.7;
}
""")
	q.material = m
	return q


## A tuft: a few thin curved blades, their tips up (UV.y 0 at the tip).
static func _tuft() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in 6:
		var a := b * TAU / 6.0 + 0.4 * sin(b * 7.0)
		var out := Vector3(cos(a), 0, sin(a))
		var side := out.cross(Vector3.UP) * 0.04
		var base := out * 0.06
		var h := 0.36 + 0.12 * sin(b * 3.3)
		var tip := base + out * 0.12 + Vector3(0, h, 0)
		for v in [[base - side, 1.0], [base + side, 1.0], [tip, 0.0]]:
			st.set_uv(Vector2(0.5, v[1]))
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	return st.commit()


## Low drifting mist over the whole graveyard, lit by the lamps.
func _mist() -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = (Arena.RECT.size * View.PX) + Vector2.ONE * OUT * 2.0
	mi.mesh = plane
	var m := ShaderMaterial.new()
	m.shader = _MIST
	m.set_shader_parameter("color", MIST)
	mi.material_override = m
	mi.position = View.at(Arena.RECT.get_center(), 0.35)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# --- shaders -------------------------------------------------------------------

const _NOISE := """
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) { return 0.5 * noise(p) + 0.25 * noise(p * 2.03) + 0.125 * noise(p * 4.01) + 0.0625 * noise(p * 8.1); }
"""

## Props: an atlas (or a plain stone with grain), tinted; trees sway in the
## wind; painted windows (warm bright texels) glow and flicker; dithered away where they hide the mage (nearer the camera than it,
## around it on screen).
static var _PROP := _shader("""
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform float grain = 0.0;
uniform float sway = 0.0;
uniform float windows = 0.0;
uniform vec3 mage = vec3(0.0, -100.0, 0.0);
uniform float radius = 2.4;
varying vec3 wpos;
#NOISE
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = max(VERTEX.y, 0.0);
	VERTEX.x += sway * h * h * sin(TIME * 1.3 + wpos.x * 0.5 + wpos.z * 0.3);
}
void fragment() {
	vec3 t = texture(albedo_tex, UV).rgb;
	vec3 c = t * tint.rgb;
	if (grain > 0.0) c *= 1.0 + grain * (fbm(wpos.xz * 2.5 + wpos.y * 1.7) - 0.5);
	ALBEDO = c;
	if (windows > 0.0) {  // amber glass: bright, red over blue, some green (not the red banners)
		float lit = smoothstep(0.5, 0.75, t.r) * smoothstep(0.3, 0.5, t.g) * smoothstep(0.2, 0.4, t.r - t.b);
		EMISSION = t * lit * windows * (0.85 + 0.15 * sin(TIME * 7.0 + wpos.x * 3.0) * sin(TIME * 4.3 + wpos.y * 2.0));
		float up = clamp((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y, 0.0, 1.0);
		EMISSION += c * vec3(0.3, 0.36, 0.55) * up;  // moonlit roofs and battlements: the slate reads from above
	}
	ROUGHNESS = 0.85;
	vec3 mv = (VIEW_MATRIX * vec4(mage + vec3(0.0, 0.6, 0.0), 1.0)).xyz;
	if (VERTEX.z > mv.z + 0.8) {
		float r = length(VERTEX.xy / -VERTEX.z - mv.xy / -mv.z) * -mv.z / radius;
		float see = 1.0 - smoothstep(0.7, 1.0, r);
		ivec2 q = ivec2(FRAGCOORD.xy) % 4;
		int i = q.x + q.y * 4;
		float b[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
		if (see * 0.8 > (b[i] + 0.5) / 16.0) discard;
	}
}
""")

static var _PROP_TWO_SIDED := _shader(_PROP.code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode cull_disabled;"))

## The ground: grass (patches, glowing specks), dirt, red flowers and
## cobbles (Voronoi stones, bumped) from the mask's channels.
static var _GROUND := _shader("""
shader_type spatial;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform vec2 rect_m;
uniform vec4 holes[8];
uniform float hole_turns[8];
varying vec3 wpos;
#NOISE
vec2 hash2(vec2 p) { return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453); }
// the nearest stone: distance to its edge, its id, its middle
vec4 stones(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	float d1 = 8.0, d2 = 8.0;
	float id = 0.0;
	vec2 mid = vec2(0.0);
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 g = vec2(float(x), float(y));
		vec2 o = g + 0.15 + 0.7 * hash2(i + g) - f;
		float d = dot(o, o);
		if (d < d1) { d2 = d1; d1 = d; id = hash(i + g); mid = p + o; } else if (d < d2) { d2 = d; }
	}
	return vec4(sqrt(d2) - sqrt(d1), id, mid);
}
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wpos.xz;
	for (int k = 0; k < 8; k++) {
		vec4 h = holes[k];
		if (h.z <= 0.0) break;
		float a = hole_turns[k];
		vec2 d = p - h.xy;
		d = vec2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a));
		if (abs(d.x) < h.z && abs(d.y) < h.w) discard;
	}
	vec2 uv = p / rect_m;
	bool in_arena = uv.x > 0.0 && uv.y > 0.0 && uv.x < 1.0 && uv.y < 1.0;
	vec3 m = in_arena ? texture(mask, uv).rgb : vec3(0.0);
	float n = fbm(p * 0.9);
	float path = smoothstep(0.35, 0.6, m.r + (n - 0.5) * 0.3);  // the joints' mortar
	float dirt = smoothstep(0.3, 0.6, m.g + (n - 0.5) * 0.4);
	// grass: dark patches, lighter tufts
	float g = fbm(p * 0.35);
	vec3 grass = mix(vec3(0.04, 0.08, 0.045), vec3(0.14, 0.22, 0.08), smoothstep(0.25, 0.75, g));
	grass = mix(grass, vec3(0.08, 0.16, 0.1), smoothstep(0.6, 0.8, fbm(p * 1.3 + 4.0)) * 0.6);  // moss
	grass = mix(grass, vec3(0.12, 0.17, 0.07), smoothstep(0.6, 0.9, noise(p * 6.0)) * 0.5);
	grass = mix(grass, vec3(0.06, 0.05, 0.04), smoothstep(0.55, 0.8, fbm(p * 0.15 + 7.0)) * (in_arena ? 0.4 : 0.8));  // leaf litter, thicker in the woods
	vec3 soil = mix(vec3(0.13, 0.09, 0.06), vec3(0.2, 0.14, 0.09), noise(p * 3.0));
	// cobbles
	vec4 s = stones(p * 2.6);
	vec2 mid = s.zw / 2.6;  // whole stones, in or out of the path: a ragged cobbled edge
	float keep = in_arena ? step(0.5, texture(mask, mid / rect_m).r + (s.y - 0.5) * 0.35) : 0.0;
	float stone = smoothstep(0.02, 0.08, s.x) * keep;
	vec3 cob = mix(vec3(0.2, 0.2, 0.21), vec3(0.34, 0.33, 0.33), s.y) * (0.85 + 0.3 * noise(p * 9.0));
	vec3 c = mix(grass, soil, dirt);
	c = mix(c, vec3(0.07, 0.08, 0.06) + grass * 0.4, path * 0.8);  // moss in the joints
	c = mix(c, cob, stone);
	// red flowers in their beds
	vec2 fc = floor(p * 7.0);
	float fl = step(0.6, hash(fc)) * (1.0 - smoothstep(0.12, 0.2, length(fract(p * 7.0) - 0.3 - 0.4 * hash2(fc)))) * smoothstep(0.3, 0.6, m.b) * (1.0 - stone);
	c = mix(c, mix(vec3(0.55, 0.04, 0.03), vec3(0.7, 0.15, 0.05), hash(fc + 1.0)), fl);
	ALBEDO = c;
	ROUGHNESS = mix(0.95, 0.5, stone);
	// bump: cobbles' rounded tops
	float height = stone * 0.6 + (1.0 - path) * noise(p * 11.0) * 0.04;
	vec3 dpdx = dFdx(VERTEX), dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy, NORMAL), r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dFdx(height) * r1 + dFdy(height) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad * 0.5);
	// glowing specks in the grass, breathing
	vec2 cell = floor(p * 4.0);
	float speck = step(0.985, hash(cell + 3.1)) * (1.0 - path) * (1.0 - stone) * (in_arena ? 1.0 : 0.3);
	float dotm = 1.0 - smoothstep(0.03, 0.08, length(fract(p * 4.0) - 0.5));
	EMISSION = vec3(0.3, 0.8, 1.0) * speck * dotm * (0.6 + 0.4 * sin(TIME * 2.0 + hash(cell) * 30.0)) * 1.5;
}
""")

static var _GRASS := _shader("""
shader_type spatial;
render_mode cull_disabled;
uniform vec3 mage = vec3(0.0, -100.0, 0.0);
varying float tip;
varying vec3 wpos;
#NOISE
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tip = 1.0 - UV.y;
	float h = tip * tip;
	vec2 wind = vec2(sin(TIME * 1.4 + wpos.x * 0.6 + wpos.z * 0.4), cos(TIME * 1.1 + wpos.z * 0.5)) * 0.06;
	vec2 away = wpos.xz - mage.xz;
	float push = (1.0 - smoothstep(0.3, 0.9, length(away))) * 0.25;
	vec2 bend = (wind + normalize(away + 0.001) * push) * h;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(bend.x, -length(bend) * 0.5, bend.y, 0.0)).xyz;
}
void fragment() {
	float v = noise(wpos.xz * 0.7);
	vec3 base = mix(vec3(0.04, 0.08, 0.04), vec3(0.07, 0.12, 0.05), v);
	vec3 top = mix(vec3(0.18, 0.32, 0.1), vec3(0.28, 0.36, 0.12), v);
	ALBEDO = mix(base, top, tip);
	ROUGHNESS = 0.8;
	BACKLIGHT = vec3(0.2, 0.3, 0.1);
}
""")

static var _MIST := _shader("""
shader_type spatial;
render_mode depth_draw_never, cull_disabled, specular_disabled;
uniform vec4 color : source_color;
varying vec3 wpos;
#NOISE
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wpos.xz;
	float a = fbm(p * 0.06 + vec2(TIME * 0.015, TIME * 0.006));
	a *= fbm(p * 0.13 - vec2(TIME * 0.02, -TIME * 0.01) + 3.0);
	ALBEDO = color.rgb;
	EMISSION = color.rgb * 0.08;
	ALPHA = smoothstep(0.08, 0.3, a) * 0.6;
}
""")


static func _shader(code: String) -> Shader:
	var s := Shader.new()
	s.code = code.replace("#NOISE", _NOISE)
	return s
