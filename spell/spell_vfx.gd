class_name SpellVfx
extends Node3D
## The 3D look of one SpellBody, built from its data alone (element, color,
## shape, size, motion): a forged spell gets one as rich as the base ones.
## A sibling of its body (the 2D world is hidden), in world space, following
## it every frame; once the body is gone it stops emitting and lingers until
## its trails and mist have faded. Also the one-shot effects: impacts (burst),
## hits (hit), Displosio (blast) and the level-up halo (halo).
## Materials, meshes and particle settings are shared (cached by key); lights
## are capped (MAX_LIGHTS): past it a bolt flies without one.

const H := 1.0  # m: a flying bolt's height
const GEM_H := 1.3  # m: the staff's gem height, where arcs and cones leave
const HIT_H := 0.7  # m: where an arc strikes an enemy
const MAX_LIGHTS := 16  # spell lights alive at once
const LINGER := 1.0  # s: a vfx outlives its body this long, its particles fading
const ARC_EVERY := 2  # frames between two redraws of a lightning arc's jags
const TAIL := 0.07  # s: how far back in time a bolt's comet tail reaches (times vfx.trail)
const VIEW_DIR := Vector3(0.0, -0.866, -0.5)  # the camera's forward (View.PITCH 60): ribbons face it
const BONE := Color(0.86, 0.82, 0.7)  # chips knocked off the undead by a hit

static var lights := 0
static var bursts := 0
static var _cache := {}

var body: SpellBody
var color: Color
var hot: Color  # the white-hot heart of the color
var tint: Color  # what trails and particles fade to: the spell's vfx.color2, else its color
var trail := 1.0  # the spell's vfx knobs (Spell._vfx): trail strength,
var bits := 1.0  # element particles amount,
var glow := 1.0  # glow size and light
var element: String
var shape: String
var size := 0.1  # m: the body's radius
var core: Node3D  # the body's own glow, hidden once it is gone
var light: OmniLight3D
var ribbons: ImmediateMesh  # comet tail, arcs and crackles, rebuilt in world space
var impacts: Array[Node3D] = []  # beam: a glow and sparks where each arc strikes
var emitters: Array[GPUParticles3D] = []
var tail: PackedVector3Array = []  # the bolt's past positions, newest first...
var tail_t: PackedFloat32Array = []  # ...and when it was there (_clock)
var _clock := 0.0
var jags: Array = []  # beam / lightning: the current jagged polylines, renewed every ARC_EVERY frames
var reach := 0.0  # cone: m, its particle settings follow it (Conus Glaciei)
var _frame := 0
var _gone := 0.0


## Its look, joining the world next to its body (deferred: added from the
## body's _ready, its parent still busy).
static func of(b: SpellBody) -> void:
	var v := SpellVfx.new()
	v.body = b
	var id := b.get_instance_id()  # not the body itself: a lambda capture freed is an error
	(func():
		var o := instance_from_id(id) as Node
		if o and o.is_inside_tree():
			o.get_parent().add_child(v)
		else:  # gone before its first frame (tests, a new run)
			v.free()).call_deferred()


func _ready() -> void:
	if not is_instance_valid(body):
		queue_free()
		return
	color = body.color
	hot = color.lerp(Color.WHITE, 0.65)
	var v: Dictionary = body.spell.get("vfx", {})
	tint = Color.html(v.color2) if v.get("color2", "") else color
	trail = v.get("trail", 1.0)
	bits = v.get("particles", 1.0)
	glow = v.get("glow", 1.0)
	element = body.spell.get("element", "arcane")
	shape = body.body.shape
	size = maxf(body.body.size, 2.0) * View.PX
	ribbons = ImmediateMesh.new()
	var r := MeshInstance3D.new()
	r.mesh = ribbons  # its materials set per surface: the tail's flat, the arcs' soft-edged
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(r)
	r.top_level = true  # its points are in world space, whatever this node's move
	core = Node3D.new()
	add_child(core)
	match shape:
		"zone": _zone()
		"beam": _beam()
		"cone": _cone()
		_: _bolt()
	_follow()


func _process(delta: float) -> void:
	_frame += 1
	_clock += delta
	if is_instance_valid(body) and not body.is_queued_for_deletion():
		_follow()
		return
	if _gone == 0.0:  # the body just left: its particles live out, nothing new
		for p in emitters:
			p.emitting = false
		core.visible = false
		if light:
			light.queue_free()
		for i in impacts:
			i.visible = false
	_gone += delta
	if tail.size() > 1:  # the comet tail catches up with where the bolt ended
		_draw_tail()
	elif not jags.is_empty():
		jags.clear()
		ribbons.clear_surfaces()
	if _gone > LINGER:
		queue_free()


func _follow() -> void:
	var weak := lerpf(0.4, 1.0, body.modulate.a)  # cast short of mana: a faint ghost of it
	match shape:
		"zone":
			position = View.at(body.global_position, 0.03)
			var left: float = body.body.lifetime - body.age
			scale = Vector3.ONE * weak * clampf(left / 0.3, 0.02, 1.0) * clampf(body.age / 0.12, 0.2, 1.0)
			if element == "lightning" and _frame % ARC_EVERY == 0:
				_zone_crackle()
		"beam":
			_beam_follow()
		"cone":
			position = View.at(body.global_position, GEM_H)
			rotation.y = View.yaw(body.dir.angle())
			scale = Vector3.ONE * weak
			var k := body._cone_scale()
			if not is_equal_approx(reach, body.body.speed * k * View.PX):
				_cone_mats()
		_:
			position = View.at(body.global_position, H)
			core.scale = Vector3.ONE * weak
			tail.insert(0, position)
			tail_t.insert(0, _clock)
			_draw_tail()
			if element == "lightning" and _frame % ARC_EVERY == 0:
				_crackle()


# --- bodies -------------------------------------------------------------

## A glowing core (white-hot heart, colored halo), a comet tail, a trail of
## particles and its element's flavour, a light while the pool allows.
func _bolt() -> void:
	_glow_quad(core, hot, 5.0, size * 3.0 * sqrt(glow))
	_glow_quad(core, color, 1.6, size * 7.5 * glow)
	var fast: float = body.body.speed / 400.0
	if trail > 0.0:
		_add(_particles("dot", clampi(int(28 * fast * trail), 8, 80), 0.3 * sqrt(trail), _pm(hot, tint,
			{"vel": Vector2(0.0, 0.25), "scale": Vector2(size * 2.2, size * 3.2), "radius": size * 0.3})))
	if body.depth == 0:  # sub-casts come in numbers (radial bursts...): core, tail and trail only
		_flavour(size * 0.5, 1.0, false)
	light = _light(self, color, maxf(3.5, size * 16.0) * sqrt(glow), 3.0 * glow)  # a bolt lights its way through the dark
	if body.depth == 0:  # the cast's flash at the staff
		SpellVfx.burst(body.get_parent(), View.at(body.origin, H), color, element, 0.6, false)


## A ground mark (a disc of swirling light) and its element rising from it.
func _zone() -> void:
	var r: float = body.body.size * View.PX
	var disc := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * 2.0 * r
	disc.mesh = plane
	disc.material_override = _ground_mat(color, element)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(disc)
	_flavour(r, clampf(r * r * 3.0, 0.3, 3.0), true)
	if r > 0.8:
		light = _light(self, color, r * 2.5, 1.2 * glow)
		if light:
			light.position.y = 0.8


## A lightning arc from the gem, jagged anew every ARC_EVERY frames, with a
## glow and sparks where it strikes and on the gem.
func _beam() -> void:
	_glow_quad(core, hot, 4.0, 0.35)
	_glow_quad(core, color, 1.5, 0.9)


func _beam_follow() -> void:
	var weak := lerpf(0.4, 1.0, body.modulate.a)
	core.position = View.at(body.global_position, GEM_H)
	core.scale = Vector3.ONE * weak * randf_range(0.8, 1.2)
	var paths: Array = body.paths
	while impacts.size() < paths.size():  # one per arc end: the target, then each Catena link
		var i := Node3D.new()
		add_child(i)
		_glow_quad(i, hot, 4.0, 0.4)
		_glow_quad(i, color, 1.6, 1.1)
		var sp := _particles("spark", 14, 0.3, _pm(hot, color, {"vel": Vector2(2.0, 4.5), "grav": Vector3(0, -6, 0),
			"scale": Vector2(0.4, 0.8), "damp": 3.0, "align": true}))
		sp.local_coords = true  # they go with it: not strewn along the way when it jumps to a new target
		i.add_child(sp)
		emitters.append(sp)
		if impacts.is_empty():
			light = _light(i, color, 4.0, 2.5)
		impacts.append(i)
	for k in impacts.size():
		var gripped: bool = k < paths.size() and (k > 0 or is_instance_valid(body.target))
		impacts[k].visible = gripped
		(impacts[k].get_child(2) as GPUParticles3D).emitting = gripped
		if gripped:
			impacts[k].position = View.at(paths[k][-1], HIT_H)
			impacts[k].scale = Vector3.ONE * weak * randf_range(0.7, 1.3)
	if light:
		light.light_energy = randf_range(1.5, 3.2) if impacts[0].visible else 0.0
	if _frame % ARC_EVERY and not jags.is_empty():
		return
	jags.clear()
	var amp := 1.0 if element == "lightning" else 0.4
	for k in paths.size():
		var pts: PackedVector2Array = paths[k]
		var line := PackedVector3Array()
		for j in pts.size():
			var u := float(j) / maxf(1.0, pts.size() - 1.0)
			var h := lerpf(GEM_H, HIT_H if is_instance_valid(body.target) else 0.5, u) if k == 0 else HIT_H
			line.append(View.at(pts[j], h))
		var main := _jag(line, 0.08, 0.15 * amp)
		jags.append([main, 1.0, false])
		if randf() < 0.7:  # a fainter twin strand, wandering its own way: the arc writhes
			jags.append([_jag(line, 0.1, 0.2 * amp), 0.45, false])
		for b in randi_range(2, 4):  # forks off the arc, thinning out to nothing
			_fork(main, randf_range(0.15, 0.85), randf_range(0.4, 1.1) * amp, 0.55, true)
	_draw_jags(weak)


## A branch off the polyline `from` at `u` (0..1 along it), `length` m long,
## veering 20-55 degrees off its course; `deep`: it may fork once more.
func _fork(from: PackedVector3Array, u: float, length: float, w: float, deep: bool) -> void:
	var i := clampi(int(u * (from.size() - 1)), 0, from.size() - 2)
	var along := (from[i + 1] - from[i]).normalized()
	var turn := deg_to_rad(randf_range(20.0, 55.0)) * (1.0 if randf() < 0.5 else -1.0)
	var to := from[i] + along.rotated(Vector3.UP, turn) * length + Vector3(0, randf_range(-0.25, 0.1), 0) * length
	var b := _jag(PackedVector3Array([from[i], to]), 0.06, 0.18)
	jags.append([b, w, true])
	if deep and randf() < 0.5:
		_fork(b, randf_range(0.3, 0.7), length * 0.5, w * 0.6, false)


## A cold wind: frost mist and sparkles blown out from the gem, filling the
## cone to its reach, a light in it. Another element blows its own: fire
## flames, poison gas...
func _cone() -> void:
	_glow_quad(core, hot, 3.0, 0.3)
	for i in 3:
		var p := GPUParticles3D.new()
		_add(p)
	_cone_mats()
	var l := Node3D.new()
	add_child(l)
	light = _light(l, color, 4.0, 1.8)


## The cone's particle settings for its reach (body speed x the "cone" stat)
## and width: launched at twice the speed they brake from, they stop at the reach.
func _cone_mats() -> void:
	var k := body._cone_scale()
	reach = body.body.speed * k * View.PX
	var half := clampf(body.body.angle * k / 2.0, 3.0, 80.0)
	var life := 0.45
	var v := 2.0 * reach / life
	var o := {"dir": Vector3(0, 0.05, -1), "spread": half, "vel": Vector2(v * 0.8, v), "damp": v / life}
	var wind := "dot" if element in ["fire", "lightning"] else "mist"
	var a := emitters
	_setup(a[0], wind, 64, life, _pm(color.lerp(Color.WHITE, 0.4), Color(color, 0.6), o.merged({"grow": true, "scale": Vector2(0.4, 1.1)})))
	_setup(a[1], "spark", 36, life * 0.8, _pm(hot, color, o.merged({"align": true, "scale": Vector2(0.4, 0.9)})))
	var bits := "shard" if element == "ice" else "dot"
	_setup(a[2], bits, 18, life, _pm(Color.WHITE, color, o.merged({"scale": Vector2(0.5, 1.0) if bits == "shard" else Vector2(0.06, 0.12)})))
	if light:
		light.get_parent().position = Vector3(0, 0, -reach * 0.5)
		light.omni_range = reach * 0.9 + 1.0


# --- element flavours -----------------------------------------------------

## What each element adds around a body of radius `r` m: fire flames, smoke
## and embers; ice mist and shards; lightning sparks; poison bubbles, drips
## and a toxic haze; arcane sparkles; physical dust. `rate` scales the
## amounts (a big zone), `disc`: emitted over a ground disc, rising.
func _flavour(r: float, rate: float, disc: bool) -> void:
	rate *= bits
	if rate <= 0.0:  # vfx.particles 0: a clean look, core and trail only
		return
	var n := func(x: int) -> int: return clampi(int(x * rate), 2, 64)
	var at := {"ring": r} if disc else {"radius": r}
	var s := size if not disc else clampf(r * 0.35, 0.12, 0.45)
	match element:
		"fire":
			_add(_particles("dot", n.call(40), 0.5, _pm(Color(1.0, 0.85, 0.4), Color(1.0, 0.3, 0.05), at.merged(
				{"dir": Vector3.UP, "spread": 25.0, "vel": Vector2(0.3, 0.9), "grav": Vector3(0, 2.0, 0), "scale": Vector2(s * 2.2, s * 3.6)}))))
			_add(_particles("smoke", n.call(10), 1.1, _pm(Color(0.2, 0.15, 0.12, 0.45), Color(0.08, 0.08, 0.08, 0.3), at.merged(
				{"dir": Vector3.UP, "spread": 20.0, "vel": Vector2(0.3, 0.6), "grav": Vector3(0, 0.6, 0), "scale": Vector2(s * 3.0, s * 4.5), "grow": true}))))
			_add(_particles("spark", n.call(10), 0.7, _pm(Color(1.0, 0.8, 0.4), Color(1.0, 0.35, 0.1), at.merged(
				{"dir": Vector3.UP, "spread": 70.0, "vel": Vector2(1.0, 2.5), "grav": Vector3(0, -2.0, 0), "scale": Vector2(0.15, 0.3), "align": true}))))
		"ice":
			_add(_particles("mist", n.call(14), 0.9, _pm(Color(0.85, 0.95, 1.0, 0.5), color, at.merged(
				{"vel": Vector2(0.05, 0.3), "grav": Vector3(0, -0.2, 0), "scale": Vector2(s * 3.0, s * 5.0), "grow": true}))))
			_add(_particles("shard", n.call(10), 0.6, _pm(Color.WHITE, color, at.merged(
				{"dir": Vector3.UP, "spread": 60.0 if disc else 180.0, "vel": Vector2(0.4, 1.4), "grav": Vector3(0, -3.0, 0), "scale": Vector2(0.5, 1.1), "align": true}))))
			_add(_particles("dot", n.call(10), 0.5, _pm(Color.WHITE, color, at.merged(
				{"vel": Vector2(0.2, 0.8), "damp": 1.0, "scale": Vector2(0.05, 0.1)}))))
		"lightning":
			_add(_particles("spark", n.call(18), 0.25, _pm(Color.WHITE, color, at.merged(
				{"vel": Vector2(2.0, 5.0), "damp": 6.0, "scale": Vector2(0.3, 0.7), "align": true}))))
		"poison":
			_add(_particles("dot", n.call(12), 0.8, _pm(color.lerp(Color.WHITE, 0.3), color, at.merged(
				{"dir": Vector3.UP, "spread": 15.0, "vel": Vector2(0.2, 0.6), "grav": Vector3(0, 0.4, 0), "scale": Vector2(s * 0.6, s * 1.2), "grow": true}))))
			_add(_particles("dot", n.call(10), 0.6, _pm(color, color.darkened(0.4), at.merged(
				{"vel": Vector2(0.0, 0.3), "grav": Vector3(0, -7.0, 0), "scale": Vector2(s * 0.5, s * 0.9)}))))
			_add(_particles("mist", n.call(8), 1.2, _pm(Color(color, 0.4), color.darkened(0.3), at.merged(
				{"vel": Vector2(0.05, 0.25), "grav": Vector3(0, 0.15, 0), "scale": Vector2(s * 4.0, s * 6.0), "grow": true}))))
		"arcane":
			_add(_particles("dot", n.call(22), 0.6, _pm(Color.WHITE, color, at.merged(
				{"vel": Vector2(0.4, 1.6), "damp": 2.5, "grav": Vector3(0, 0.3, 0) if disc else Vector3.ZERO, "scale": Vector2(0.06, 0.13)}))))
			_add(_particles("mist", n.call(8), 0.7, _pm(Color(color, 0.5), color.darkened(0.3), at.merged(
				{"vel": Vector2(0.05, 0.2), "scale": Vector2(s * 3.0, s * 4.5), "grow": true}))))
		_:
			_add(_particles("smoke", n.call(10), 0.8, _pm(Color(0.55, 0.5, 0.42, 0.4), Color(0.4, 0.37, 0.32, 0.2), at.merged(
				{"vel": Vector2(0.1, 0.4), "scale": Vector2(s * 2.5, s * 4.0), "grow": true}))))
	if disc:  # puffs born above the ground, not cut by it
		for p in emitters:
			p.position.y = maxf(p.position.y, s * 1.5)


# --- ribbons --------------------------------------------------------------

## A bolt's comet tail: its last positions as a ribbon thinning out behind it.
func _draw_tail() -> void:
	var span := TAIL * trail
	while tail.size() > 2 and _clock - tail_t[-2] > span:
		tail.resize(tail.size() - 1)
		tail_t.resize(tail.size())
	var old := _clock - tail_t[-1]
	if tail.size() > 1 and old > span:  # its end cut at exactly `span` ago, whatever the frame rate
		var young := _clock - tail_t[-2]
		tail[-1] = tail[-2].lerp(tail[-1], clampf((span - young) / maxf(old - young, 1e-4), 0.0, 1.0))
		tail_t[-1] = _clock - span
		if young >= span:
			tail.resize(1)
			tail_t.resize(1)
	ribbons.clear_surfaces()
	if tail.size() < 2:
		return
	var w := size * 1.7 * core.scale.x * minf(trail, 1.5)
	ribbons.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_strip(tail, w, Color(tint, 0.35))
	_strip(tail, w * 0.35, Color(hot, 0.5))
	ribbons.surface_end()
	ribbons.surface_set_material(ribbons.get_surface_count() - 1, _ribbon_mat())
	if element == "lightning" and not jags.is_empty():
		_draw_jags(core.scale.x, false)


## Lightning bolts crackle: short jagged strands out of the core.
func _crackle() -> void:
	jags.clear()
	for i in 3:
		var to := position + Vector3(randf_range(-1, 1), randf_range(-0.6, 0.6), randf_range(-1, 1)).normalized() * size * randf_range(3.0, 6.0)
		jags.append([_jag(PackedVector3Array([position, to]), size * 0.6, 0.25), 0.7, true])


## A lightning zone: arcs leaping between points of its disc.
func _zone_crackle() -> void:
	jags.clear()
	var r: float = body.body.size * View.PX * scale.x
	for i in 3:
		var a := position + Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * r * 0.9 + Vector3(0, 0.05, 0)
		var b := position + Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * r * 0.9 + Vector3(0, 0.05, 0)
		var mid := (a + b) / 2.0 + Vector3(0, randf_range(0.2, 0.6), 0)
		jags.append([_jag(PackedVector3Array([a, mid, b]), 0.1, 0.12), 0.6, false])
	_draw_jags(1.0)


## The jagged polylines in `jags` ([points, width factor, taper]): a wide
## soft halo of the spell's color deepened, a tighter glow and a thin
## white-hot core each, soft-edged, their brightness flickering.
func _draw_jags(weak: float, clear := true) -> void:
	if clear:
		ribbons.clear_surfaces()
	if jags.is_empty():
		return
	ribbons.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var f := randf_range(0.6, 1.2) * weak
	var deep := Color.from_hsv(color.h, minf(1.0, color.s * 1.5 + 0.25), color.v)
	for j in jags:  # the wider, along fewer of its points: a wide ribbon folds over itself at tight jags
		_strip(_every(j[0], 4), 0.5 * j[1] * f, Color(deep, 0.3 * f), j[2])
		_strip(_every(j[0], 2), 0.13 * j[1] * f, Color(color, 0.55), j[2])
		_strip(j[0], 0.035 * j[1], Color(hot.lerp(Color.WHITE, 0.6), 1.0), j[2])
	ribbons.surface_end()
	ribbons.surface_set_material(ribbons.get_surface_count() - 1, _arc_mat())


## Every `k`th point of `pts`, its last one kept.
static func _every(pts: PackedVector3Array, k: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in range(0, pts.size() - 1, k):
		out.append(pts[i])
	out.append(pts[-1])
	return out


## `line` made jagged as lightning: midpoint displacement along its length,
## each halving of the segments pushing their middles aside (across the line
## and the view) by a random share of `amp` x their length, down to ~`step`
## m segments. Its ends stay where they are.
static func _jag(line: PackedVector3Array, step: float, amp: float) -> PackedVector3Array:
	var at := PackedFloat32Array([0.0])  # the length walked to each point of `line`
	for i in range(1, line.size()):
		at.append(at[-1] + line[i - 1].distance_to(line[i]))
	var total := at[-1]
	var n := 2
	while n < 128 and total / n > step:
		n *= 2
	var off := PackedFloat32Array()
	off.resize(n + 1)
	var span := n
	while span > 1:
		var half := span >> 1
		var d := amp * minf(total * span / n, 3.0)  # a long arc's big bends no wider than a 3 m one's: it keeps its course
		for i in range(half, n, span):
			off[i] = (off[i - half] + off[i + half]) / 2.0 + randf_range(-d, d)
		span = half
	var out := PackedVector3Array()
	var seg := 0
	for i in n + 1:
		var s := total * i / n
		while seg < line.size() - 2 and at[seg + 1] < s:
			seg += 1
		var a := line[seg]
		var b := line[seg + 1]
		var p := a.lerp(b, clampf((s - at[seg]) / maxf(at[seg + 1] - at[seg], 1e-4), 0.0, 1.0))
		out.append(p + (b - a).cross(VIEW_DIR).normalized() * off[i])
	return out


## A camera-facing triangle ribbon along `pts`, `w` m wide; tapering to the
## end (`taper`) and fading with it. Each point's side is across both its
## segments: no gap at the joints.
func _strip(pts: PackedVector3Array, w: float, c: Color, taper := true) -> void:
	var n := pts.size()
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	var cols := PackedColorArray()
	for i in n:
		var along := pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]
		var u := float(i) / (n - 1)
		var side := along.cross(VIEW_DIR).normalized() * w * (1.0 - u if taper else 1.0)
		left.append(pts[i] - side)
		right.append(pts[i] + side)
		cols.append(Color(c, c.a * (1.0 - u if taper else 1.0)))
	for i in n - 1:  # two triangles a segment, spelled out: no arrays built per vertex (it runs every frame)
		ribbons.surface_set_color(cols[i])
		ribbons.surface_set_uv(Vector2(0, 0.5))  # u across: the arcs' soft edges
		ribbons.surface_add_vertex(left[i])
		ribbons.surface_set_uv(Vector2(1, 0.5))
		ribbons.surface_add_vertex(right[i])
		ribbons.surface_set_color(cols[i + 1])
		ribbons.surface_add_vertex(right[i + 1])
		ribbons.surface_set_color(cols[i])
		ribbons.surface_set_uv(Vector2(0, 0.5))
		ribbons.surface_add_vertex(left[i])
		ribbons.surface_set_color(cols[i + 1])
		ribbons.surface_set_uv(Vector2(1, 0.5))
		ribbons.surface_add_vertex(right[i + 1])
		ribbons.surface_set_uv(Vector2(0, 0.5))
		ribbons.surface_add_vertex(left[i + 1])


# --- one-shots ------------------------------------------------------------

## An impact: a flash of the spell's light and a spray of sparks, with its
## element's touch (fire puffs, ice shards, poison droplets, arcane motes).
## `power` 1 is a bolt's; a light only when asked and the pool allows.
static func burst(parent: Node, at: Vector3, color: Color, element: String, power := 1.0, lit := true) -> Node3D:
	var n := _one_shot(parent, at, 0.8)  # its sparks live half a second: no longer held against the cap
	if not n:
		return null
	var hot := color.lerp(Color.WHITE, 0.65)
	var q := _glow_quad(n, hot, 4.0, 0.01)
	var tw := q.create_tween()
	tw.tween_property(q, "scale", Vector3.ONE * 0.6 * power, 0.05)
	tw.tween_property(q, "scale", Vector3.ONE * 0.01, 0.2).set_ease(Tween.EASE_IN)
	n.add_child(_particles("spark", 4 + int(12 * power), 0.4, _pm(hot, color, {"vel": Vector2(2.0, 5.0) * sqrt(power),
		"grav": Vector3(0, -7, 0), "damp": 2.0, "scale": Vector2(0.4, 0.9), "align": true}), true))
	var bits: Variant = {"fire": ["dot", Color(1.0, 0.7, 0.2), Vector3(0, 2, 0)], "ice": ["shard", Color.WHITE, Vector3(0, -6, 0)],
		"poison": ["dot", color, Vector3(0, -7, 0)], "arcane": ["dot", Color.WHITE, Vector3.ZERO]}.get(element)
	if bits:
		n.add_child(_particles(bits[0], 3 + int(8 * power), 0.5, _pm(bits[1], color, {"vel": Vector2(0.8, 2.5) * sqrt(power),
			"grav": bits[2], "damp": 2.0, "scale": Vector2(0.5, 1.0) if bits[0] == "shard" else Vector2(0.1, 0.25) * sqrt(power)}), true))
	if lit:
		var l := _light(n, color, 3.0 * sqrt(power), 3.0)
		if l:
			l.create_tween().tween_property(l, "light_energy", 0.0, 0.3)
	return n


## An enemy struck at world pixel `at` from `from`: sparks of the spell and
## chips of bone flying back toward where it came from.
static func hit(parent: Node, at: Vector2, from: Vector2, color: Color, element: String) -> void:
	var n := burst(parent, View.at(at, HIT_H), color, element, 0.4, false)
	if not n:
		return
	var back := View.at(from - at).normalized()
	n.add_child(_particles("chip", 4, 0.5, _pm(BONE, BONE.darkened(0.3), {"dir": (back + Vector3.UP).normalized(), "spread": 50.0,
		"vel": Vector2(1.5, 3.0), "grav": Vector3(0, -12, 0), "scale": Vector2(0.6, 1.2), "spin": true}), true))


## Displosio: a fireball blast `radius` px wide at world pixel `at`: a ball
## of flame, smoke rolling up, embers raining, a shockwave ring on the
## ground, a big light and a small quake.
static func blast(parent: Node, at: Vector2, radius: float, color: Color) -> void:
	var r := radius * View.PX
	var n := _one_shot(parent, View.at(at, 0.6), 2.0, true)
	if not n:
		return
	var v := r / 0.35
	n.add_child(_particles("dot", 48, 0.6, _pm(Color(1.0, 0.9, 0.6), Color(1.0, 0.35, 0.05), {"vel": Vector2(v * 0.4, v),
		"damp": v * 1.6, "grav": Vector3(0, 2.0, 0), "scale": Vector2(r * 0.5, r * 0.9), "radius": r * 0.2}), true))
	n.add_child(_particles("smoke", 18, 1.5, _pm(Color(0.25, 0.18, 0.14, 0.6), Color(0.1, 0.1, 0.1, 0.4), {"vel": Vector2(v * 0.2, v * 0.5),
		"damp": v, "grav": Vector3(0, 1.2, 0), "scale": Vector2(r * 0.6, r * 1.0), "radius": r * 0.4, "grow": true}), true))
	n.add_child(_particles("spark", 28, 1.0, _pm(Color(1.0, 0.85, 0.5), color, {"dir": Vector3.UP, "spread": 80.0,
		"vel": Vector2(3.0, 7.0), "grav": Vector3(0, -9, 0), "scale": Vector2(0.4, 0.8), "align": true}), true))
	_ring(n, Vector3(0, -0.57, 0), r * 1.15, 0.45, Color(1.0, 0.55, 0.2))
	var l := _light(n, Color(1.0, 0.6, 0.25), r * 3.0, 6.0)
	if l:
		l.create_tween().tween_property(l, "light_energy", 0.0, 0.6).set_ease(Tween.EASE_OUT)
	View.quake(0.12)


## The level-up halo at world pixel `at`: a golden shockwave of light on the
## ground out to `radius` px in `time` s, motes of gold rising off its front.
static func halo(parent: Node, at: Vector2, radius: float, time: float) -> void:
	var gold := Color(1.0, 0.78, 0.35)
	var r := radius * View.PX
	var n := _one_shot(parent, View.at(at, 0.03), time + 1.5, true)
	if not n:
		return
	_ring(n, Vector3.ZERO, r, time, gold)
	var pm: ParticleProcessMaterial = _pm(Color(1.0, 0.95, 0.75), gold, {"ring": 0.1, "dir": Vector3.UP, "spread": 10.0,
		"vel": Vector2(1.0, 3.0), "damp": 0.8, "scale": Vector2(0.08, 0.18)}).duplicate()
	var p := _particles("dot", 160, 1.2, pm)
	n.add_child(p)
	p.create_tween().tween_property(pm, "emission_ring_radius", r, time)
	var tw := p.create_tween()
	tw.tween_interval(time)
	tw.tween_callback(func(): p.emitting = false)
	n.add_child(_particles("spark", 40, 1.4, _pm(Color.WHITE, gold, {"dir": Vector3.UP, "spread": 15.0, "radius": 0.4,
		"vel": Vector2(3.0, 6.0), "damp": 2.0, "scale": Vector2(0.5, 1.2), "align": true}), true))


## A one-shot holder at `at`, freed after `life` s; null past the graphics
## quality's bursts alive at once (Quality.s.bursts)
## (unless `always`: rare, big effects).
static func _one_shot(parent: Node, at: Vector3, life: float, always := false) -> Node3D:
	if not is_instance_valid(parent) or (bursts >= Quality.s.bursts and not always):
		return null
	var n := Node3D.new()
	n.position = at
	parent.add_child(n)
	bursts += 1
	n.tree_exited.connect(func(): bursts -= 1)
	var tw := n.create_tween()
	tw.tween_interval(life)
	tw.tween_callback(n.queue_free)
	return n


## A shockwave: a thin ring of light on the ground at `at` (local), growing
## to `r` m in `time` s, fading as it goes.
static func _ring(parent: Node3D, at: Vector3, r: float, time: float, c: Color) -> void:
	var m := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * 2.0 * r
	m.mesh = plane
	m.position = at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat: ShaderMaterial = _ground_mat(c, "").duplicate()
	mat.set_shader_parameter("ring_only", 1.0)
	mat.set_shader_parameter("energy", 3.0)
	m.material_override = mat
	parent.add_child(m)
	var tw := m.create_tween().set_parallel()
	tw.tween_method(func(x: float): mat.set_shader_parameter("progress", x), 0.05, 0.97, time).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_method(func(x: float): mat.set_shader_parameter("fade", x), 1.0, 0.0, time).set_ease(Tween.EASE_IN)


# --- shared resources -------------------------------------------------------

func _add(p: GPUParticles3D) -> void:
	add_child(p)
	emitters.append(p)


## An emitter's look and motion swapped in place (the cone's reach).
static func _setup(p: GPUParticles3D, mesh: String, amount: int, life: float, pm: ParticleProcessMaterial) -> void:
	p.draw_pass_1 = _mesh(mesh)
	p.amount = Quality.amount(amount)
	p.lifetime = life
	p.process_material = pm
	p.local_coords = false
	p.fixed_fps = 0  # emit every frame: trails stay dense behind fast bolts
	p.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 8, 16))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _particles(mesh: String, amount: int, life: float, pm: ParticleProcessMaterial, once := false) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	_setup(p, mesh, amount, life, pm)
	if once:
		p.one_shot = true
		p.explosiveness = 0.95
	return p


## A light from the pool, child of `parent`; null when MAX_LIGHTS are lit
## (unless `always`). A light in a spell icon's own viewport (SpellIcon) is
## not the arena's: outside the pool, else the HUD's live icons hold it all run.
static func _light(parent: Node, c: Color, range_m: float, energy: float, always := false) -> OmniLight3D:
	var counted := not parent.is_inside_tree() or parent.get_viewport() == parent.get_tree().root
	if counted and lights >= Quality.lights(MAX_LIGHTS) and not always:
		return null
	var l := OmniLight3D.new()
	l.light_color = c
	l.omni_range = range_m
	l.omni_attenuation = 1.6
	l.light_energy = energy
	parent.add_child(l)
	if counted:
		lights += 1
		l.tree_exited.connect(func(): lights -= 1)
	return l


## A billboard glow quad `w` m wide, child of `parent`.
static func _glow_quad(parent: Node, c: Color, energy: float, w: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _mesh("quad")
	m.material_override = _mat("glow%s%f" % [c, energy], func():
		var g := _std(true, energy, BaseMaterial3D.BILLBOARD_ENABLED)
		g.albedo_color = Color(c.r * energy, c.g * energy, c.b * energy, c.a)
		g.vertex_color_use_as_albedo = false
		return g)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.scale = Vector3.ONE * w
	parent.add_child(m)
	return m


static func _ribbon_mat() -> Material:
	return _mat("ribbon", func():
		var m := _std(true, 2.0, BaseMaterial3D.BILLBOARD_DISABLED)
		m.albedo_texture = null
		return m)


## The arcs' ribbons: additive, soft across their width.
static func _arc_mat() -> Material:
	return _mat("arc", func():
		var m := _std(true, 2.5, BaseMaterial3D.BILLBOARD_DISABLED)
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color(1, 1, 1, 0)])
		g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
		var t := GradientTexture2D.new()
		t.gradient = g
		t.width = 64
		t.height = 4
		m.albedo_texture = t
		return m)


static func _ground_mat(c: Color, el: String) -> ShaderMaterial:
	return _mat("ground%s%s" % [c, el], func():
		var m := ShaderMaterial.new()
		m.shader = preload("res://spell/ground.gdshader")
		m.set_shader_parameter("tint", c)
		m.set_shader_parameter("energy", 1.6)
		m.set_shader_parameter("swirl", {"fire": 1.6, "ice": 0.3, "lightning": 3.0, "poison": 0.7, "arcane": 0.5}.get(el, 0.5))
		m.set_shader_parameter("grain", {"fire": 2.5, "ice": 5.0, "lightning": 6.0}.get(el, 3.0))
		m.set_shader_parameter("runes", 1.0 if el == "arcane" else 0.0)
		return m)


## The particles' meshes: soft dots (additive), mist (dimmer), smoke
## (blended, dark), sparks (streaks along their flight), ice shards and bone chips.
static func _mesh(key: String) -> Mesh:
	if _cache.has("mesh" + key):
		return _cache["mesh" + key]
	var m: PrimitiveMesh
	match key:
		"shard":
			m = PrismMesh.new()
			m.size = Vector3(0.06, 0.22, 0.06)
			var s := StandardMaterial3D.new()
			s.vertex_color_use_as_albedo = true
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			s.emission_enabled = true
			s.emission = Color(0.5, 0.8, 1.0)
			s.emission_energy_multiplier = 1.5
			s.metallic_specular = 1.0
			s.roughness = 0.1
			m.material = s
		"chip":
			m = BoxMesh.new()
			m.size = Vector3(0.07, 0.05, 0.06)
			var s := StandardMaterial3D.new()
			s.vertex_color_use_as_albedo = true
			m.material = s
		_:
			m = QuadMesh.new()
			if key == "spark":
				m.size = Vector2(0.05, 0.4)
			m.material = _std(key != "smoke", {"dot": 2.5, "mist": 1.2, "spark": 5.0, "smoke": 1.0}.get(key, 1.0),
				BaseMaterial3D.BILLBOARD_FIXED_Y if key == "spark" else BaseMaterial3D.BILLBOARD_PARTICLES)
	_cache["mesh" + key] = m
	return m


## An unshaded soft-dot material: additive light or (not `add`) blended
## smoke, its vertex color (the particles' ramp) times `energy`.
static func _std(add: bool, energy: float, billboard: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if add else BaseMaterial3D.BLEND_MODE_MIX
	m.disable_fog = add  # fog added over a quad lights its whole square
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(energy, energy, energy)
	m.albedo_texture = _dot_tex()
	m.billboard_mode = billboard
	m.billboard_keep_scale = true
	return m


## A round soft falloff, white in the middle.
static func _dot_tex() -> Texture2D:
	return _mat("dottex", func():
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
		g.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 64
		t.height = 64
		return t)


static func _mat(key: String, make: Callable) -> Variant:
	if not _cache.has(key):
		_cache[key] = make.call()
	return _cache[key]


## Shared particle settings, by their parameters: `c0` fading to `c1` then
## out; options: dir, spread, vel (min, max m/s), grav, damp, scale (min,
## max m), radius (a sphere) or ring (a ground disc), grow (puffs swell
## instead of shrinking), align (streaks along their flight), spin.
static func _pm(c0: Color, c1: Color, o: Dictionary) -> ParticleProcessMaterial:
	var key := "pm%s%s%s" % [c0, c1, o]
	if _cache.has(key):
		return _cache[key]
	var m := ParticleProcessMaterial.new()
	m.direction = o.get("dir", Vector3.UP)
	m.spread = o.get("spread", 180.0)
	var vel: Vector2 = o.get("vel", Vector2(0.2, 0.6))
	m.initial_velocity_min = vel.x
	m.initial_velocity_max = vel.y
	m.gravity = o.get("grav", Vector3.ZERO)
	m.damping_min = o.get("damp", 0.0)
	m.damping_max = o.get("damp", 0.0)
	var sc: Vector2 = o.get("scale", Vector2(0.1, 0.2))
	m.scale_min = sc.x
	m.scale_max = sc.y
	if o.has("ring"):
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		m.emission_ring_axis = Vector3.UP
		m.emission_ring_radius = o.ring
		m.emission_ring_inner_radius = 0.0
		m.emission_ring_height = 0.0
	elif o.get("radius", 0.0) > 0.0:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = o.radius
	m.particle_flag_align_y = o.get("align", false)
	if o.get("spin", false):
		m.particle_flag_rotate_y = true
		m.angular_velocity_min = -720.0
		m.angular_velocity_max = 720.0
	var curve := Curve.new()
	if o.get("grow", false):
		curve.add_point(Vector2(0.0, 0.35))
		curve.add_point(Vector2(0.4, 0.85))
		curve.add_point(Vector2(1.0, 1.0))
	else:
		curve.add_point(Vector2(0.0, 1.0))
		curve.add_point(Vector2(1.0, 0.1))
	var ct := CurveTexture.new()
	ct.curve = curve
	m.scale_curve = ct
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	g.colors = PackedColorArray([c0, c1, Color(c1, 0.0)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	m.color_ramp = gt
	_cache[key] = m
	return m
