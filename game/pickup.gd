extends Node2D
## A drop: gold heap, mana or life orb, blank scroll, grimoire (red: hero
## stats, blue: spell stats; Run opens its upgrade choice), or Quad Damage
## (the mage's spells hit QUAD times as hard for QUAD_TIME s). Flies to the player once within
## its pickup stat, then reports itself.
## Coop: simulated on the host, flies to the nearest mage; peers get its position.

signal collected(kind: String, value: int)

## A gold heap looks as rich as it is: (min value, coins, px wide), the last one reached wins.
const GOLD_TIERS := [[1, 1, 18.0], [2, 3, 22.0], [3, 6, 24.0], [10, 14, 36.0]]
const RADIUS := 6.0  # px: its body against the obstacles as it flies
const REFILL := 0.25  # a mana or life orb gives back this share of the max
const QUAD := 4.0
const QUAD_TIME := 10.0  # s
const HOPS := [[0.32, 26.0], [0.18, 7.0]]  # gold pops out of the enemy: (duration s, height px) per hop
## Drops that light the ground through the night: kind -> [radius world px, color].
const GROUND_LIGHT := {
	"scroll": [120.0, Color(0.6, 0.42, 0.12)],
	"grimoire_hero": [110.0, Color(0.6, 0.12, 0.08)],
	"grimoire_spell": [110.0, Color(0.12, 0.3, 0.6)],
	"quad": [90.0, Color(0.45, 0.15, 0.6)],
}
const MAX_LIGHTS := 6  # drop lights at once: the rest only glow
## Each kind's glow, under it and in it.
const GLOW := {"gold": Color(1.0, 0.75, 0.25), "mana": Color(0.3, 0.6, 1.0), "life": Color(1.0, 0.2, 0.25),
	"scroll": Color(1.0, 0.7, 0.25), "grimoire_hero": Color(1.0, 0.25, 0.15), "grimoire_spell": Color(0.3, 0.55, 1.0),
	"quad": Color(0.75, 0.3, 1.0)}
const FLOAT := {"mana": 0.45, "life": 0.45, "grimoire_hero": 0.55, "grimoire_spell": 0.55, "quad": 0.7, "scroll": 0.15}  # m: hovering
const ORB := preload("res://game/orb.gdshader")

## Meshes and materials shared by every drop: they are many.
static var _shared := {}
static var _lights := 0

var kind := "gold"
var value := 1
var target: Node2D
var speed := 0.0
var age := 0.0  # drawn only: the synced position stays on the floor


var _look: Node3D  # the drop in 3D, hopping and floating
var _light: OmniLight3D


func _ready() -> void:
	_look = _build(kind, value)
	add_child(_look)
	var gl = GROUND_LIGHT.get(kind)
	if gl and _lights < MAX_LIGHTS:
		_lights += 1
		_light = OmniLight3D.new()
		_light.light_color = gl[1].lightened(0.3)
		_light.omni_range = gl[0] * View.PX
		_light.position = Vector3(0, 0.6, 0)
		_look.add_child(_light)
	_process(0.0)


func _exit_tree() -> void:
	if _light:
		_lights -= 1
		_light = null


func _process(delta: float) -> void:
	var total: float = HOPS[0][0] + HOPS[1][0]
	if kind == "gold" and age < total:
		age += delta
		if age >= total:  # settled: the heap glints once
			var g := MeshInstance3D.new()
			g.mesh = Mage3D.star_mesh()
			g.material_override = _mat("glint")
			g.position = View.at(position, 0.25)
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			g.scale = Vector3.ZERO
			get_parent().add_child(g)
			var tw := g.create_tween()
			tw.tween_property(g, "scale", Vector3.ONE * 1.6, 0.12).set_ease(Tween.EASE_OUT)
			tw.tween_property(g, "scale", Vector3.ZERO, 0.3).set_ease(Tween.EASE_IN)
			tw.tween_callback(g.queue_free)
	if not _look:
		return
	var t := Arena.clock + get_instance_id() % 628 * 0.01  # each drop on its own phase
	var hop := _hop()
	var h: float = FLOAT.get(kind, 0.0) + hop.x * View.PX
	if FLOAT.has(kind):
		h += 0.08 * sin(t * 2.2)
	_look.position = View.at(position, 0.0)
	var item: Node3D = _look.get_child(0)
	item.position.y = h
	item.scale = Vector3(1.0 + hop.y * 0.3, 1.0 - hop.y * 0.4, 1.0 + hop.y * 0.3)  # squashed as it lands
	if kind.begins_with("grimoire") or kind == "quad":
		item.rotation.y = t * 1.2
	if _light:
		_light.light_energy = 1.2 + 0.3 * sin(t * 2.5) * sin(t * 7.0)


## Gold's lift and squash while it bounces: (lift px, squash 0..1).
func _hop() -> Vector2:
	var t := age
	for h in HOPS:
		if t < h[0]:
			var k: float = t / h[0]
			return Vector2(h[1] * sin(PI * k), 1.0 - absf(sin(PI * k)))
		t -= h[0]
	return Vector2.ZERO


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	target = preload("res://game/enemy.gd").nearest_player(self, wants)
	if not is_instance_valid(target):
		return
	var to := target.position - position
	if to.length() < target.radius + 6.0:
		give(target)
		collected.emit(kind, value)
		queue_free()
	elif to.length() < target.stats.pickup:
		speed = minf(speed + 1200.0 * delta, 700.0)
		# Around the obstacles, as a monster walks: down the flow field, sliding along them.
		position = Arena.slide(position, Arena.way(position, target.position) * minf(speed * delta, to.length()), RADIUS)


## A mana or life orb stays on the floor for a mage whose gauge is full.
func wants(p: Node2D) -> bool:
	if kind == "life":
		return p.hp < p.stats.hp
	if kind == "mana":
		return p.mana < p.stats.mana
	return true


## Mana and life orbs refill the mage who takes them (the rest goes to Run).
func give(p: Node2D) -> void:
	if kind == "life":
		p.heal(p.stats.hp * REFILL * p.stats.orbs)
	elif kind == "mana":
		p.mana = minf(p.stats.mana, p.mana + p.stats.mana * REFILL * p.stats.orbs)
	elif kind == "quad":
		p.afflict("quad", QUAD, QUAD_TIME)


## The gold tier for `value` (see GOLD_TIERS).
static func gold_tier(v: int) -> Array:
	var tier: Array = GOLD_TIERS[0]
	for t in GOLD_TIERS:
		if v >= t[0]:
			tier = t
	return tier


## The drop's 3D look: the item (first child, hopping and floating) and a
## glow on the ground under it.
static func _build(k: String, v: int) -> Node3D:
	var root := Node3D.new()
	var item := Node3D.new()
	root.add_child(item)
	var c: Color = GLOW[k]
	match k:
		"gold":
			item.add_child(_inst(_heap(gold_tier(v)), "gold"))
		"mana", "life":
			item.add_child(_inst(_cached("orb", func(): return _sphere(0.2)), "orb_" + k))
		"scroll":
			var roll := Node3D.new()
			roll.rotation = Vector3(0, 0.5, PI / 2.0)  # lying on its side
			item.add_child(roll)
			roll.add_child(_inst(_cached("roll", func(): return _cylinder(0.09, 0.09, 0.5)), "parchment"))
			for e in [-1.0, 1.0]:
				var knob := _inst(_cached("knob", func(): return _cylinder(0.045, 0.045, 0.08)), "wood")
				knob.position.y = 0.28 * e
				roll.add_child(knob)
			roll.add_child(_inst(_cached("seal", func(): return _cylinder(0.095, 0.095, 0.07)), "seal"))
		"grimoire_hero", "grimoire_spell":
			var book := Node3D.new()
			book.rotation = Vector3(0.35, 0, 0.15)  # tilted to the camera
			item.add_child(book)
			var cover := _inst(_cached("cover", func(): return _box(Vector3(0.42, 0.12, 0.54))), "cover_" + k)
			book.add_child(cover)
			var pages := _inst(_cached("pages", func(): return _box(Vector3(0.4, 0.09, 0.5))), "pages")
			pages.position.x = 0.02
			book.add_child(pages)
			var rune := _inst(_cached("rune", func(): return _box(Vector3(0.16, 0.02, 0.16))), "rune_" + k)
			rune.position.y = 0.065
			rune.rotation.y = PI / 4.0
			book.add_child(rune)
		"quad":
			var gem := _inst(_cached("quad", func():
				var s := SphereMesh.new()
				s.radius = 0.18
				s.height = 0.6
				s.radial_segments = 4
				s.rings = 2
				return s), "quad")
			gem.rotation.x = 0.35  # tipped: a gem, not a cube from above
			item.add_child(gem)
	if k in ["scroll", "grimoire_hero", "grimoire_spell", "quad"]:  # rare: motes rising off them
		var m := Mage3D.motes([Color(c.r * 3, c.g * 3, c.b * 3, 0.0), Color(c.r * 3, c.g * 3, c.b * 3), Color(c.r, c.g, c.b, 0.0)],
			10, 1.6, 0.09, Vector3(0, 0.1, 0), 0.35, Vector3(0, 0.5, 0), 0.1)
		m.emitting = true
		root.add_child(m)
	var halo := _inst(_cached("halo", func():
		var p := PlaneMesh.new()
		p.size = Vector2(1.0, 1.0)
		return p), "halo_" + k)
	halo.scale = Vector3.ONE * (2.4 if k == "scroll" else 1.1)
	halo.position.y = 0.02
	root.add_child(halo)
	return root


## A heap of `tier`'s coins, as one mesh (one draw call a heap).
static func _heap(tier: Array) -> Mesh:
	return _cached("heap_%d" % tier[1], func():
		var coin := _cylinder(0.12, 0.12, 0.03)
		var st := SurfaceTool.new()
		var n: int = tier[1]
		var spread: float = tier[2] * View.PX * 0.35
		var rng := RandomNumberGenerator.new()
		rng.seed = n
		for i in n:
			var a := i * 2.4
			var r := spread * sqrt(float(i) / n)
			var lift := 0.015 + 0.03 * (n - i) / n * minf(n, 6) / 2.0  # the middle stacked higher
			var b := Basis.from_euler(Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3)))
			st.append_from(coin, 0, Transform3D(b, Vector3(cos(a) * r, lift, sin(a) * r)))
		return st.commit())


static func _inst(m: Mesh, mat: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = _mat(mat)
	if mat.begins_with("halo"):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _cached(key: String, make: Callable) -> Variant:
	if not _shared.has(key):
		_shared[key] = make.call()
	return _shared[key]


## The shared material `key`: "gold", "orb_mana", "halo_scroll"...
static func _mat(key: String) -> Material:
	return _cached("mat_" + key, func():
		var kind := key.get_slice("_", 1) + ("_" + key.get_slice("_", 2) if key.get_slice_count("_") > 2 else "")
		if key.begins_with("halo_"):
			var h := View.glow(GLOW[kind], 0.9, 0.5 if kind == "gold" else 0.8)
			h.albedo_texture = Mage3D.dot_tex()
			return h
		if key.begins_with("orb_"):
			var o := ShaderMaterial.new()
			o.shader = ORB
			o.set_shader_parameter("color", GLOW[kind])
			return o
		if key.begins_with("rune_"):
			return View.glow(GLOW[kind], 3.0, 1.0, false)
		var m := StandardMaterial3D.new()
		match key:
			"gold":
				m.albedo_color = Color(1.0, 0.78, 0.3)
				m.metallic = 1.0
				m.roughness = 0.25
				m.emission_enabled = true  # catches the eye at night
				m.emission = Color(1.0, 0.65, 0.2)
				m.emission_energy_multiplier = 0.6
			"parchment", "pages":
				m.albedo_color = Color(0.93, 0.85, 0.66)
				m.roughness = 0.9
				m.emission_enabled = true
				m.emission = Color(1.0, 0.75, 0.35)
				m.emission_energy_multiplier = 0.25
			"wood":
				m.albedo_color = Color(0.4, 0.25, 0.15)
			"seal":
				m.albedo_color = Color(0.7, 0.1, 0.1)
				m.roughness = 0.4
			"cover_grimoire_hero", "cover_grimoire_spell":
				m.albedo_color = Color(0.55, 0.1, 0.08) if key.ends_with("hero") else Color(0.1, 0.22, 0.6)
				m.roughness = 0.6
				m.rim_enabled = true
				m.emission_enabled = true
				m.emission = GLOW[kind]
				m.emission_energy_multiplier = 0.2
			"quad":
				m.albedo_color = Color(0.6, 0.25, 1.0)
				m.metallic = 0.4
				m.roughness = 0.1
				m.emission_enabled = true
				m.emission = Color(0.7, 0.3, 1.0)
				m.emission_energy_multiplier = 2.5
			"glint":
				m = View.glow(Color(1.0, 0.9, 0.6), 4.0)
				m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		return m)


static func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 20
	s.rings = 10
	return s


static func _cylinder(top: float, bottom: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = 14
	c.rings = 1
	return c


static func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b
