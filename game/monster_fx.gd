class_name MonsterFx
## The monsters' effects in 3D, built in code and shared: particles (flames,
## drips, motes, smoke, sparks), ground glows, the shield bubble, the ghost
## shader, the Blight Eye. Resources are cached per kind and size: hundreds of
## monsters share a handful of materials.

const GHOST := preload("res://game/ghost.gdshader")
const EYE := preload("res://game/eye.gdshader")
const BUBBLE := preload("res://game/bubble.gdshader")
const RunState := preload("res://game/run.gd")
const ZONE := preload("res://game/zone.gdshader")
const BEAM := preload("res://game/beam.gdshader")
const ARROW := "res://assets/models/kaykit/weapons/Skeleton_Arrow.gltf"
static var _arrow: PackedScene  # held: loaded again, its material is new, its shader compiled again
const LIGHTS_MAX := 10  # lights of shots and zones alive at once (bosses' auras aside)

static var lights := 0  # alive (light)
static var bursts := 0  # a horde's death bursts alive (burst's `capped`): Quality.s.bursts at most

static var _cache := {}


## A cached resource, made by `build` the first time `key` is asked.
static func cached(key: String, build: Callable) -> Variant:
	if not _cache.has(key):
		_cache[key] = build.call()
	return _cache[key]


## A soft round dot (white, alpha fading out), for particles and glows.
static func dot() -> Texture2D:
	return cached("dot", func():
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.55))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 64
		t.height = 64
		return t)


## An additive billboard quad `size` m wide taking its particle's color.
static func spark_mesh(size: float, add := true) -> QuadMesh:
	return cached("quad%.2f%s" % [size, add], func():
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if add else BaseMaterial3D.BLEND_MODE_MIX
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = dot()
		m.disable_receive_shadows = true
		var q := QuadMesh.new()
		q.size = Vector2(size, size)
		q.material = m
		return q)


## A color ramp from `colors` (evenly spread), for particles over their life.
static func ramp(colors: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(range(colors.size()).map(func(i): return float(i) / (colors.size() - 1)))
	g.colors = PackedColorArray(colors)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


## Particles: `amount` living `life` s, from a sphere of `radius` m, going up
## at `up` m/s (gravity `fall`, spread), colored along `colors`, `size` m.
static func particles(amount: int, life: float, radius: float, up: float, colors: Array, size: float,
		fall := 0.0, spread := 25.0, add := true) -> GPUParticles3D:
	var key := "pm%d%.2f%.2f%.2f%s%.2f%.2f%.1f" % [amount, life, radius, up, colors, size, fall, spread]
	var pm: ParticleProcessMaterial = cached(key, func():
		var m := ParticleProcessMaterial.new()
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = radius
		m.direction = Vector3.UP
		m.spread = spread
		m.initial_velocity_min = up * 0.6
		m.initial_velocity_max = up
		m.gravity = Vector3(0, -fall, 0)
		m.scale_min = 0.6
		m.scale_max = 1.0
		var c := CurveTexture.new()
		c.curve = Curve.new()
		c.curve.add_point(Vector2(0, 0.6))
		c.curve.add_point(Vector2(0.3, 1.0))
		c.curve.add_point(Vector2(1, 0.1))
		m.scale_curve = c
		m.color_ramp = ramp(colors)
		return m)
	var p := GPUParticles3D.new()
	p.amount = Quality.amount(amount)
	p.lifetime = life
	p.process_material = pm
	p.draw_pass_1 = spark_mesh(size, add)
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 8, 8))
	return p


## A one-shot burst of particles at world point `at` under `parent`, freed
## once it played; `capped`: none (null) past the graphics quality's bursts
## alive at once (each emitter is a pass and a draw a frame).
static func burst(parent: Node, at: Vector3, amount: int, life: float, radius: float, speed: float,
		colors: Array, size: float, fall := 0.0, spread := 180.0, capped := false) -> GPUParticles3D:
	if capped and bursts >= Quality.s.bursts:
		return null
	var p := particles(amount, life, radius, speed, colors, size, fall, spread)
	if capped:
		bursts += 1
		p.tree_exited.connect(func(): bursts -= 1)
	p.one_shot = true
	p.explosiveness = 0.9
	p.position = at
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


## A flat glow on the ground, `radius` m, of `color`.
static func ground_glow(radius: float, color: Color, energy := 1.5) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(radius * 2.0, radius * 2.0)
	mi.mesh = q
	var m: StandardMaterial3D = cached("glow%s%.1f" % [color, energy], func():
		var g := View.glow(color, energy, 1.0)
		g.albedo_texture = dot()
		g.disable_receive_shadows = true
		return g)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 0.03
	return mi


## A lasting effect on a monster of `look` (Monster3D LOOKS fx, or
## "status_<name>"), as a child of `m` (its body, or the node following it);
## `w` its footprint radius, `h` its height (m). Null when it has none.
static func aura(fx: String, m: Node3D, look: String, w: float, h: float) -> Node3D:
	var n: Node3D
	match fx:
		"fire", "status_burn":
			n = particles(14 if w < 1.0 else 40, 0.7, w * 0.9, h * 0.9, [Color(1, 0.9, 0.5, 0.0), Color(1, 0.7, 0.2, 0.9), Color(1, 0.3, 0.05, 0.7), Color(0.3, 0.05, 0.0, 0.0)], w * 0.7)
			n.position.y = h * 0.45
			if fx == "status_burn":  # set alight: it glows, leaving some of the pool to the shots
				light(n, Color(1.0, 0.45, 0.12), 3.0, 5.0, true, LIGHTS_MAX - 4)
		"blaze":  # burning skeletons: flames licking close around the body, sparks flying up, a hot ground
			n = Node3D.new()
			var flames := particles(50 if w < 1.0 else 90, 0.6, w * 0.7, h * 1.1, [Color(1, 0.95, 0.6, 0.0), Color(1, 0.8, 0.3, 1.0), Color(1, 0.4, 0.05, 0.9), Color(0.35, 0.05, 0.0, 0.0)], w * 0.9, 0.0, 15.0)
			flames.draw_pass_1 = cached("tongue%.2f" % w, func():  # tall, thin quads: tongues of fire, not puffs
				var q: QuadMesh = spark_mesh(w * 0.9).duplicate()
				q.size = Vector2(w * 0.5, w * 1.4)
				return q)
			flames.position.y = h * 0.15
			flames.local_coords = true  # they stick to it as it walks
			n.add_child(flames)
			var smoke := particles(10, 1.2, w * 0.4, h * 0.8, [Color(0.15, 0.1, 0.08, 0.0), Color(0.12, 0.08, 0.06, 0.45), Color(0.05, 0.05, 0.05, 0.0)], w * 0.9, -0.3, 20.0, false)
			smoke.position.y = h * 0.9
			n.add_child(smoke)
			var sparks := particles(14, 1.0, w * 0.5, h * 1.2, [Color(1, 0.9, 0.5, 1.0), Color(1, 0.4, 0.05, 0.0)], w * 0.15, 0.0, 35.0)
			sparks.position.y = h * 0.5
			n.add_child(sparks)
			n.add_child(ground_glow(w * 1.2, Color(1.0, 0.4, 0.08), 0.9))
		"drip":
			n = particles(5, 0.8, w * 0.5, 0.2, [Color(0.5, 1, 0.2, 0.9), Color(0.3, 0.7, 0.1, 0.0)], w * 0.35, 3.0, 10.0, false)
			n.position.y = h * 0.5
		"status_poison":
			n = particles(6, 1.0, w * 0.6, 0.8, [Color(0.6, 1, 0.3, 0.0), Color(0.5, 1, 0.2, 0.9), Color(0.2, 0.6, 0.1, 0.0)], w * 0.4)
			n.position.y = h * 0.3
		"poison_aura", "frost_aura", "fire_aura", "spark_aura", "lich_aura", "bone_aura", "shadow_aura":
			n = _aura(fx, look, h, w)
		"shield":
			n = MeshInstance3D.new()
			var s := SphereMesh.new()
			s.radius = w * 1.25
			s.height = w * 2.5
			s.radial_segments = 24
			s.rings = 12
			n.mesh = s
			n.material_override = cached("bubble", func():
				var b := ShaderMaterial.new()
				b.shader = BUBBLE
				return b)
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.position.y = h * 0.45
		"ghost":
			n = particles(10, 0.9, w * 0.5, 0.3, [Color(0.6, 0.8, 1.0, 0.0), Color(0.5, 0.7, 1.0, 0.35), Color(0.3, 0.4, 0.8, 0.0)], w * 1.4, -0.3)
			n.position.y = h * 0.25
		"status_freeze":
			n = _ice(w, h)
		"status_stun":
			n = _stars(w)
			n.position.y = h * 1.05
	if n:
		m.add_child(n)
	return n


## Stops a lasting effect: particles fade out (their last ones live on), the rest goes.
static func stop(n: Node) -> void:
	if not is_instance_valid(n):
		return
	if n is GPUParticles3D:
		n.emitting = false
		n.get_tree().create_timer(n.lifetime).timeout.connect(n.queue_free)
	else:
		n.queue_free()


const AURAS := {  # fx -> [color, motes rising, a light (bosses)]
	"poison_aura": [Color(0.4, 1.0, 0.15), true, false],
	"frost_aura": [Color(0.45, 0.8, 1.0), true, false],
	"fire_aura": [Color(1.0, 0.45, 0.1), true, false],
	"spark_aura": [Color(0.75, 0.85, 1.0), true, false],
	"lich_aura": [Color(0.6, 0.3, 1.0), true, true],
	"bone_aura": [Color(0.4, 1.0, 0.35), true, true],
	"shadow_aura": [Color(0.35, 0.3, 0.45), true, false],
}


## A glow at its feet and motes rising around it; bosses light the ground.
static func _aura(fx: String, look: String, h: float, w: float) -> Node3D:
	var c: Color = AURAS[fx][0]
	var n := Node3D.new()
	n.add_child(ground_glow(w * 1.6, c, 0.9))
	var motes := particles(10 if w < 1.0 else 28, 1.4, w * 0.9, 0.9, [Color(c, 0.0), Color(c * 1.6, 0.9), Color(c, 0.0)], w * 0.25, -0.2, 30.0)
	motes.position.y = h * 0.2
	n.add_child(motes)
	if AURAS[fx][2] or RunState.is_boss(look):  # bosses light the ground
		var l := OmniLight3D.new()
		l.light_color = c
		l.light_energy = 1.2
		l.omni_range = w * 4.0
		l.position.y = h * 0.6
		n.add_child(l)
	return n


## An ice shell: a few translucent crystals around it.
static func _ice(w: float, h: float) -> Node3D:
	var n := Node3D.new()
	var mat: Material = cached("ice", func():
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.6, 0.85, 1.0, 0.45)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.emission_enabled = true
		m.emission = Color(0.3, 0.6, 1.0)
		m.emission_energy_multiplier = 0.8
		m.metallic_specular = 1.0
		m.roughness = 0.05
		m.rim_enabled = true
		m.rim = 1.0
		return m)
	for i in 7:
		var c := MeshInstance3D.new()
		var p := PrismMesh.new()
		p.size = Vector3(w * 0.7, h * randf_range(0.6, 1.0), w * 0.7)
		c.mesh = p
		c.material_override = mat
		var a := TAU * i / 7.0
		c.position = Vector3(cos(a) * w * 0.55, h * 0.35, sin(a) * w * 0.55)
		c.rotation = Vector3(randf_range(-0.3, 0.3), a, randf_range(-0.35, 0.35))
		n.add_child(c)
	return n


## Stars circling over its head (stunned).
static func _stars(w: float) -> Node3D:
	var n := _Spin.new()
	var mat := View.glow(Color(1.0, 0.9, 0.3), 3.0, 1.0, false)
	for i in 3:
		var s := MeshInstance3D.new()
		var p := PrismMesh.new()
		p.size = Vector3(0.18, 0.18, 0.05)
		s.mesh = p
		s.material_override = mat
		var a := TAU * i / 3.0
		s.position = Vector3(cos(a), 0.0, sin(a)) * maxf(w * 0.6, 0.3)
		n.add_child(s)
	return n


## Spins its node about the vertical axis.
class _Spin extends Node3D:
	func _process(delta: float) -> void:
		rotate_y(delta * 5.0)


## A material making the KayKit atlas a see-through, glowing ghost.
static func ghost_material(tex: Texture2D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GHOST
	m.set_shader_parameter("tex", tex)
	return m


## The Blight Eye: a huge eye ball (an iris tracking ahead, veins) in a husk of
## green flesh, tentacles writhing under it.
static func eye() -> Node3D:
	var n := Node3D.new()
	var ball := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	ball.mesh = s
	var mat := ShaderMaterial.new()
	mat.shader = EYE
	ball.material_override = mat
	ball.position.y = 1.2
	ball.rotation.x = -0.6  # looks ahead and up: the camera sees its iris
	ball.name = "Body"
	n.add_child(ball)
	var flesh := StandardMaterial3D.new()
	flesh.albedo_color = Color(0.2, 0.32, 0.12)
	flesh.roughness = 0.6
	flesh.emission_enabled = true
	flesh.emission = Color(0.1, 0.3, 0.0)
	for i in 8:
		var t := _Writhe.new()
		var c := CapsuleMesh.new()
		c.radius = 0.09
		c.height = 1.3
		t.mesh = c
		t.material_override = flesh
		var a := TAU * i / 8.0
		t.position = Vector3(cos(a) * 0.55, 0.45, sin(a) * 0.55)
		t.rotation = Vector3(sin(a) * 0.7, 0, -cos(a) * 0.7)
		t.phase = a
		n.add_child(t)
	return n


## A tentacle swaying.
class _Writhe extends MeshInstance3D:
	var phase := 0.0
	var _rest := Vector3.ZERO
	var t := 0.0

	func _ready() -> void:
		_rest = rotation

	func _process(delta: float) -> void:
		t += delta
		rotation = _rest + Vector3(sin(t * 2.3 + phase) * 0.25, 0, cos(t * 1.9 + phase) * 0.25)


# --- attacks: shots, zones, the laser, explosions ------------------------------

## The light a burning monster casts around it (under `m`, `h` m high), a lamp's
## (Map3D LAMP_*), flickering. Each one has its own: Godot culls those off screen,
## and the renderer lights a mesh with 12 at most (project.godot).
static func torch(m: Node3D, color: Color, h: float) -> void:
	var l := _Flicker.new()
	l.light_color = color
	l.light_energy = 6.5  # a little under Map3D LAMP_ENERGY
	l.omni_range = 8.0
	l.shadow_enabled = false
	l.position.y = maxf(h * 0.6, 2.0)  # high, like a lamp: its light spreads over the ground, not grazing it
	m.add_child(l)


## A fire's light: its energy wavers.
class _Flicker extends OmniLight3D:
	var t := randf() * 10.0
	var base := 0.0

	func _ready() -> void:
		base = light_energy

	func _process(delta: float) -> void:
		t += delta
		light_energy = base * (1.0 + 0.12 * sin(t * 11.0) * sin(t * 6.7))


## A light that counts against LIGHTS_MAX (null past `cap` of them), under
## `parent`; a fire's wavers.
static func light(parent: Node, color: Color, energy: float, reach: float, fire := false, cap := LIGHTS_MAX) -> OmniLight3D:
	if lights >= Quality.lights(cap):
		return null
	lights += 1
	var l: OmniLight3D = _Flicker.new() if fire else OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	l.shadow_enabled = false
	l.tree_exited.connect(func(): lights -= 1)
	parent.add_child(l)
	return l


## Each shot's look (Run.ENEMIES "shot"): [color, body ("orb", "arrow",
## "bone"), core size m, trail ("fire", "smoke", "sparks", "drops"), lit].
const SHOTS := {
	"bolt": [Color(1.0, 0.3, 0.45), "orb", 0.22, "smoke", false],
	"arrow": [Color(0.85, 0.8, 0.65), "arrow", 0.0, "", false],
	"fire_arrow": [Color(1.0, 0.5, 0.1), "arrow", 0.12, "fire", true],
	"poison_arrow": [Color(0.5, 1.0, 0.15), "arrow", 0.12, "drops", false],
	"poison_orb": [Color(0.45, 1.0, 0.15), "orb", 0.25, "drops", true],
	"frost_orb": [Color(0.5, 0.85, 1.0), "orb", 0.25, "sparks", true],
	"fireball": [Color(1.0, 0.45, 0.08), "orb", 0.3, "fire", true],
	"spark": [Color(0.75, 0.85, 1.0), "orb", 0.16, "sparks", true],
	"bone_missile": [Color(0.55, 1.0, 0.5), "bone", 0.2, "smoke", false],
}
const SHOT_HEIGHT := 1.0  # m above the ground


## The look of enemy shot `fx`, flying along +x of its 2D heading: its body
## (a glowing orb, an arrow, a spinning bone), a halo, a trail, maybe a light.
static func shot(fx: String) -> Node3D:
	var sp: Array = SHOTS.get(fx, SHOTS.bolt)
	var c: Color = sp[0]
	var n := Node3D.new()
	var size: float = sp[2]
	match sp[1]:
		"arrow":
			if not _arrow:
				_arrow = load(ARROW)
			var a: Node3D = _arrow.instantiate()
			a.scale = Vector3.ONE * 2.2
			a.rotation = Vector3(-PI / 2.0, 0, 0)  # the model points up: lay it along -z
			var holder := Node3D.new()
			holder.name = "Turn"
			holder.add_child(a)
			n.add_child(holder)
		"bone":
			var b := MeshInstance3D.new()
			b.mesh = cached("bone_mesh", func():
				var m := CapsuleMesh.new()
				m.radius = 0.08
				m.height = 0.6
				m.radial_segments = 8
				m.rings = 2
				var mat := StandardMaterial3D.new()
				mat.albedo_color = Color(0.9, 0.88, 0.8)
				mat.emission_enabled = true
				mat.emission = Color(0.4, 1.0, 0.3)
				mat.emission_energy_multiplier = 0.6
				m.material = mat
				return m)
			b.name = "Spin"
			n.add_child(b)
	if size > 0.0:
		var core := MeshInstance3D.new()
		core.mesh = cached("orb%.2f%s" % [size, c], func():
			var m := SphereMesh.new()
			m.radius = size * 0.5
			m.height = size
			m.radial_segments = 12
			m.rings = 6
			m.material = View.glow(c.lerp(Color.WHITE, 0.5), 4.0, 1.0, false)
			return m)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(core)
		var halo := MeshInstance3D.new()
		halo.mesh = cached("halo%.2f%s" % [size, c], func():
			var q := QuadMesh.new()
			q.size = Vector2.ONE * size * 4.0
			var m := View.glow(c, 2.0, 0.8)
			m.albedo_texture = dot()
			m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			q.material = m
			return q)
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(halo)
	var t: GPUParticles3D
	match sp[3]:
		"fire":
			t = particles(16, 0.35, 0.08, 0.4, [Color(1, 0.9, 0.5, 0.9), Color(1, 0.45, 0.1, 0.7), Color(0.3, 0.05, 0.0, 0.0)], 0.35, 0.0, 180.0)
		"smoke":
			t = particles(12, 0.4, 0.05, 0.2, [Color(c, 0.7), Color(c * 0.5, 0.0)], 0.3, 0.0, 180.0)
		"sparks":
			t = particles(14, 0.3, 0.1, 1.2, [Color(Color.WHITE, 1.0), Color(c, 0.8), Color(c, 0.0)], 0.12, 0.0, 180.0)
		"drops":
			t = particles(10, 0.5, 0.06, 0.3, [Color(c, 0.9), Color(c * 0.4, 0.0)], 0.16, 4.0, 180.0, false)
	if t:
		t.name = "Trail"
		n.add_child(t)
	if sp[4]:
		if sp[3] == "fire":  # a flame flying: it lights the ground under it
			light(n, c, 3.5, 5.0, true)
		else:
			light(n, c, 1.2, 2.5)
	return n


## The burst of a shot hitting (or a zone's flash) at world point `at`.
static func impact(parent: Node, at: Vector3, c: Color, size := 0.4) -> void:
	burst(parent, at, 12, 0.35, size * 0.3, size * 6.0, [Color(Color.WHITE, 1.0), Color(c, 0.9), Color(c, 0.0)], size * 0.6)


const ZONE_MODES := {"poison": 1, "fire_pool": 2, "summon": 3}


## A flat zone on the ground, `radius` m: the warning ring (mode 0) or an
## effect (ZONE_MODES), its material shared by color and mode.
static func zone_plane(radius: float, color: Color, mode: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = cached("zplane", func():
		var q := PlaneMesh.new()
		q.size = Vector2(2, 2)
		return q)
	mi.scale = Vector3(radius, 1.0, radius)
	mi.material_override = cached("zone%s%d" % [color, mode], func():
		var m := ShaderMaterial.new()
		m.shader = ZONE
		m.set_shader_parameter("color", color)
		m.set_shader_parameter("mode", mode)
		return m)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_instance_shader_parameter("seed", randf() * 50.0)
	return mi


## What lingers over a zone's effect: bubbles over poison, flames and a light
## over fire.
static func zone_life(fx: String, radius: float, n: Node3D) -> void:
	match fx:
		"poison":
			var b := particles(maxi(6, int(radius * 6.0)), 1.0, radius * 0.7, 0.5, [Color(0.6, 1, 0.3, 0.0), Color(0.55, 1, 0.25, 0.8), Color(0.3, 0.7, 0.1, 0.0)], 0.22, 0.0, 25.0, false)  # not additive: the pool gives no light
			b.position.y = 0.1
			n.add_child(b)
		"fire_pool":
			var f := particles(maxi(10, int(radius * 14.0)), 0.8, radius * 0.75, 1.8, [Color(1, 0.9, 0.5, 0.0), Color(1, 0.65, 0.2, 0.9), Color(1, 0.25, 0.05, 0.6), Color(0.2, 0.05, 0.0, 0.0)], 0.7)
			f.position.y = 0.2
			n.add_child(f)
			var l := light(n, Color(1.0, 0.5, 0.15), 2.5, radius * 3.0)
			if l:
				l.position.y = 0.8


## A one-shot effect when a zone lands: smoke where a monster vanishes or
## appears, dust and a glow where the dead rise.
static func zone_burst(fx: String, parent: Node, at: Vector3, radius: float, c: Color) -> void:
	match fx:
		"shadow":
			burst(parent, at + Vector3(0, 0.6, 0), 24, 0.7, radius * 0.5, 2.0, [Color(0.35, 0.25, 0.5, 0.9), Color(0.1, 0.05, 0.15, 0.6), Color(0, 0, 0, 0)], radius * 0.9, -1.0, 180.0)
		"summon":
			burst(parent, at + Vector3(0, 0.2, 0), 20, 0.8, radius * 0.6, 2.5, [Color(0.6, 0.5, 0.4, 0.8), Color(0.3, 0.25, 0.2, 0.0)], radius * 0.5, 3.0, 40.0)
			burst(parent, at + Vector3(0, 0.3, 0), 14, 0.6, radius * 0.3, 3.0, [Color(Color.WHITE, 1.0), Color(c, 0.9), Color(c, 0.0)], 0.15, 0.0, 30.0)
			View.flash(View.flat(at), radius / View.PX * 3.0, 0.6, c)
		"poison", "fire_pool":
			impact(parent, at + Vector3(0, 0.3, 0), c, radius * 0.6)
		"":
			impact(parent, at + Vector3(0, 0.3, 0), c, radius)


## The Blight Eye's laser from `from` (world px) toward `angle`, `length` px,
## `width` px: a warning line on the ground, then the beam itself (cores,
## sparks along it and where it ends, a light), see set_beam.
static func beam(length: float, width: float) -> Node3D:
	var n := Node3D.new()
	var len := length * View.PX
	var warn := MeshInstance3D.new()
	var wq := PlaneMesh.new()
	wq.size = Vector2(width * View.PX * 0.35, len)
	warn.mesh = wq
	warn.material_override = cached("beam_warn", func():
		var m := View.glow(Color(0.46, 1.0, 0.0), 2.0, 0.8)
		return m)
	warn.position = Vector3(0, 0.05, -len / 2.0)
	warn.name = "Warn"
	n.add_child(warn)
	var fire := Node3D.new()
	fire.name = "Fire"
	fire.visible = false
	n.add_child(fire)
	for k in 2:  # a hot core, a wide glow around it
		var c := MeshInstance3D.new()
		var cy := CylinderMesh.new()
		var r := width * View.PX * (0.18 if k == 0 else 0.6)
		cy.top_radius = r
		cy.bottom_radius = r
		cy.height = len
		cy.radial_segments = 10
		cy.rings = 1
		c.mesh = cy
		c.material_override = cached("beam%d" % k, func():
			var m := ShaderMaterial.new()
			m.shader = BEAM
			m.set_shader_parameter("color", Color(0.85, 1.0, 0.6) if k == 0 else Color(0.35, 1.0, 0.05))
			m.set_shader_parameter("energy", 2.5 if k == 0 else 0.9)
			return m)
		c.rotation = Vector3(-PI / 2.0, 0, 0)  # along -z
		c.position = Vector3(0, 1.2, -len / 2.0)
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.name = "Core%d" % k
		fire.add_child(c)
	var scorch := MeshInstance3D.new()
	var sq := PlaneMesh.new()
	sq.size = Vector2(width * View.PX * 1.4, len)
	scorch.mesh = sq
	scorch.material_override = cached("beam_scorch", func():
		var m := View.glow(Color(0.35, 1.0, 0.05), 1.2, 0.6)
		m.albedo_texture = cached("beam_line", func():
			var g := Gradient.new()
			g.set_color(0, Color(1, 1, 1, 0))
			g.set_color(1, Color(1, 1, 1, 0))
			g.add_point(0.5, Color(1, 1, 1, 1))
			var t := GradientTexture2D.new()
			t.gradient = g
			t.width = 64
			t.height = 4
			return t)
		return m)
	scorch.position = Vector3(0, 0.04, -len / 2.0)
	fire.add_child(scorch)
	var sparks := particles(40, 0.5, 0.2, 2.5, [Color(Color.WHITE, 1.0), Color(0.5, 1.0, 0.1, 0.9), Color(0.2, 0.6, 0.0, 0.0)], 0.14, 6.0, 70.0)
	var pm: ParticleProcessMaterial = sparks.process_material.duplicate()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.15, 0.15, len / 2.0)
	sparks.process_material = pm
	sparks.position = Vector3(0, 1.2, -len / 2.0)
	sparks.visibility_aabb = AABB(Vector3(-2, -2, -len / 2.0 - 2), Vector3(4, 5, len + 4))
	fire.add_child(sparks)
	var end := particles(20, 0.4, 0.3, 4.0, [Color(Color.WHITE, 1.0), Color(0.5, 1.0, 0.1, 0.9), Color(0.2, 0.6, 0.0, 0.0)], 0.25, 8.0, 80.0)
	end.position = Vector3(0, 0.3, -len)
	fire.add_child(end)
	var l := OmniLight3D.new()  # the boss's own, not pooled: one laser at a time
	l.light_color = Color(0.45, 1.0, 0.1)
	l.light_energy = 3.0
	l.omni_range = len * 0.6
	l.position = Vector3(0, 1.5, -len / 2.0)
	fire.add_child(l)
	return n


## The laser's look at age `age`: the warning line brightening for `delay` s,
## then the beam for `time` s, growing in and fading out.
static func set_beam(n: Node3D, age: float, delay: float, time: float) -> void:
	var warn: MeshInstance3D = n.get_node("Warn")
	var fire: Node3D = n.get_node("Fire")
	warn.visible = age < delay
	fire.visible = age >= delay
	if age < delay:
		warn.transparency = 1.0 - (0.3 + 0.7 * age / delay) * (0.75 + 0.25 * sin(age * 40.0))
		return
	var k := clampf(minf((age - delay) / 0.12, (delay + time - age) / 0.25), 0.0, 1.0)
	for c in ["Core0", "Core1"]:
		var core: MeshInstance3D = fire.get_node(c)
		core.set_instance_shader_parameter("power", k)
		core.scale = Vector3(0.3 + 0.7 * k + sin(age * 50.0) * 0.05, 1.0, 0.3 + 0.7 * k)


## An explosion at world point `at`, `size` m: a fireball of flames and
## sparks, smoke rising after, a flash of light.
static func explosion(parent: Node, at: Vector3, size: float, c := Color(1.0, 0.55, 0.15)) -> void:
	burst(parent, at, 24, 0.6, size * 0.3, size * 4.0, [Color(1, 1, 0.8, 1.0), Color(c, 0.95), Color(c * 0.4, 0.5), Color(0, 0, 0, 0)], size * 0.9, -1.0)
	burst(parent, at, 16, 0.5, size * 0.2, size * 9.0, [Color(Color.WHITE, 1.0), Color(c, 1.0), Color(c, 0.0)], size * 0.15, 6.0)
	var smoke := burst(parent, at + Vector3(0, size * 0.4, 0), 10, 1.4, size * 0.5, size * 1.2, [Color(0.25, 0.2, 0.2, 0.0), Color(0.15, 0.12, 0.12, 0.6), Color(0.05, 0.05, 0.05, 0.0)], size * 1.4, -0.8, 60.0)
	smoke.draw_pass_1 = spark_mesh(size * 1.4, false)
	View.flash(View.flat(at), size / View.PX * 2.5, 0.5, c)
