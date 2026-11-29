class_name Mage3D
extends Node3D
## The octopus mage in 3D: a painted body made with Argile Forge (mantle, hat,
## robe collar; dyed by game/octo.gdshader), glowing eyes, a staff held by a
## tentacle with a glowing crystal, and 8 ground tentacles: tubes laid along
## the Verlet chains of game/tentacle.gd (the physics stays 2D, in pixels),
## painted like the body.
## game/player.gd owns one per mage and sets its state each frame (cast,
## channel, statuses...); the UI can show one in a SubViewport: Mage3D.new(hat),
## then step() every frame. Faces -z: View.yaw turns it toward a 2D heading.

const Tentacle := preload("res://game/tentacle.gd")
const SKIN := preload("res://game/octo.gdshader")
const EYE := preload("res://game/octo_eye.gdshader")
const SHIELD := preload("res://game/shield.gdshader")
const ARMS := 8
## The body: a painted model made with the owner's Argile Forge
## (assets/models/argile/mage/), without its tentacles (they are physics).
const BODY_MODEL := "res://assets/models/argile/mage/octo.glb"
const BODY_SIZE := 1.6  # m: the model's tallest side, hat included
const LEAN_BACK := 0.2  # rad: the body leans back, its face turned up
const FACE_TURN := 0.7  # rad: at most, the body (not the arms) turned from its heading toward the camera: its face shows
const TILT := 0.35  # rad: and away from the camera (world -z), whatever its heading: seen more from the side than from the top
const HAT_Y := 1.0  # m: above it, a triangle is the hat's
const SKIN_LOW := 0.62  # m: under it, the robe
const COLLAR_Y := 0.72  # m: and under it, the collar, but in its opening: the snout
const SKIN_HIGH := 1.13  # m: over it, the hat
const HEAD_C := Vector3(0, 0.9, 0)  # m: the head's center, about
const CLOTH := Color("#3a2a99")  # the hat's and the robe's dye: a deep violet, whatever the skin's
const BASE_HUE := 0.72  # the paint's violet, turned to the dye's hue
const SKIN_PAINT := Color("#34307c")  # the body's skin as painted: the arms' color
const EYE_AT := Vector3(0.17, 0.83, -0.36)  # m: the right eye's socket in the model (glowing eyeballs: they blink)
const EYE_R := 0.085  # m
## Each staff's crystal (its flash, its light); its model is STAFF_MODEL % id.
const STAFFS := {"staff_oak": Color("#8fe9ff"), "staff_ember": Color("#ff7a2a"),
	"staff_willow": Color("#8dffa0"), "staff_crystal": Color("#6ff0ff")}
const STAFF_MODEL := "res://assets/models/argile/items/%s.glb"
## The staff, held at GRIP (body space, m): it turns about it to strike, the
## crystal STAFF_TOP above it. Player.gem() is where the crystal is over the
## ground: spells leave from there.
const GRIP := Vector3(0.85, 0.72, -0.2)
const STAFF_TOP := 1.05  # m from the grip to the crystal
const STAFF_LOW := 0.68  # m from the grip down to the staff's foot
const STRIKE := 1.15  # rad: the staff swung forward at the height of a strike
const AIMED := 0.95  # rad: the staff held out while a beam or cone channels
const ARM_ROOT_H := 0.24  # m: where the tentacles leave the body
const ARM_LIFT := 0.35  # m: how high a stepping tentacle is lifted
const ARROW_AT := 1.4  # m from the mage: the weird_eye arrows
const BLINK := 0.12  # s: eyes shut

## Set by the owner each frame.
var cast := 0.0  # 1 when a cast starts, down to 0: the staff strikes, the crystal flashes
var channel := false  # a beam or cone: the staff held out, the crystal pulsing
var meditating := false  # Meditatio: mana spirals in
var statuses := {}  # Player.statuses: name -> [power, time left]
var status_tint := Color.TRANSPARENT  # Player.STATUS_FILTERS of the first status it has
var shield := 0.0  # 0 to 1: the shield's hp left (0: none)
var dead := false
var arrows: Array = []  # Vector2 headings: weird_eye arrows to drops far away
## The staff's hand: 1 right, -1 left, swapped (smoothly) to the one away from
## the camera, so the staff never crosses the body on screen.
var hand := 1.0

var arms: Array = []  # Tentacle: their physics
var skin := ShaderMaterial.new()  # the body's; each arm has its own (its points)
var body := Node3D.new()  # what bobs and leans: the head, eyes, hat
var hat := Node3D.new()
var staff := Node3D.new()  # pivots at GRIP
var crystal := MeshInstance3D.new()
var _wood := MeshInstance3D.new()  # the staff's model, its foot STAFF_LOW under the grip
var light := OmniLight3D.new()
var bubble := MeshInstance3D.new()  # the shield
var fx := {}  # name -> GPUParticles3D: burn, poison, freeze, quad, meditate, crystal, level
var _arm_mats: Array = []
var _arm_meshes: Array = []
var _grip_mat: ShaderMaterial
var _eyes: Array = []
var _stars := Node3D.new()  # stun
var _ring := MeshInstance3D.new()  # a glow on the ground: quad (purple), meditation (blue)
var _arrows: Array = []
var _gem_mat := StandardMaterial3D.new()
var _hurt := 0.0
var _down := 0.0  # 0 to 1: collapsed
var _shield_was := 0.0
var _hit := 0.0
var _blink := 3.0
var _clock := 0.0
var _speed := 0.0  # m/s, smoothed
var _last := Vector3.ZERO
var _uniforms := {}  # what the skins were last given

static var _tube: ArrayMesh
static var _spark: StandardMaterial3D
static var _eye_mat: ShaderMaterial
static var _parts: Array  # the body's model in two meshes: the mantle, the hat


func _init(dye := Color("#3a2a99"), size := 1.2) -> void:
	name = "Mage3D"
	skin.shader = SKIN
	for i in ARMS:
		var t := Tentacle.new((i + 0.5) * TAU / ARMS, i % 2)
		t.size = size
		arms.append(t)
		_arm_meshes.append(_arm())
	var grip := _arm()
	_grip_mat = grip.material_override
	grip.material_override.set_shader_parameter("r0", 0.07)
	grip.material_override.set_shader_parameter("r1", 0.02)
	add_child(body)
	_build_body()
	_build_staff()
	_build_fx()
	set_dye(dye)


## The skin in the player's color (look.hat).
func set_dye(c: Color) -> void:
	_set_skin("dye", c)


## One frame: the body at `center` (world px) heading `heading` (rad, 2D);
## the tentacles' physics (game/tentacle.gd) inside `walls`, out of
## `obstacles` ([position, radius] circles) and of the map's zones (`map`).
func step(center: Vector2, heading: float, delta: float, t: float,
		walls := Rect2(-1e9, -1e9, 2e9, 2e9), obstacles: Array = [], map := false) -> void:
	for a in arms:
		a.follow(center, heading, delta, t, walls, obstacles, map)
	_clock += delta
	position = View.at(center)
	rotation.y = View.yaw(heading)
	if delta > 0.0:
		_speed = lerpf(_speed, (position - _last).length() / delta, minf(1.0, 6.0 * delta))
	_last = position
	var away := -signf(cos(heading)) if absf(cos(heading)) > 0.25 else signf(hand)  # facing east, the right hand is toward the camera
	hand = move_toward(hand, away, delta * 6.0)
	_pose(delta)
	_lay_arms()
	_effects(delta)


## The staff's swing (rad, forward) for a cast at `cast_k` (1 at its start, 0
## at its end) or a channel: drawn back, then struck down toward the aim.
static func tilt(cast_k: float, channeling: bool) -> float:
	if channeling:
		return AIMED
	if cast_k <= 0.0:
		return 0.0
	var p := 1.0 - cast_k
	if p < 0.2:
		return lerpf(0.0, -0.3, p / 0.2)
	if p < 0.45:
		return lerpf(-0.3, STRIKE, ease((p - 0.2) / 0.25, 0.4))
	return lerpf(STRIKE, 0.0, ease((p - 0.45) / 0.55, -1.8))


## The crystal in body space (m, facing -z) for that swing, the staff in the
## `side` hand (1 right, -1 left: `hand`).
static func crystal_at(cast_k: float, channeling: bool, side := 1.0) -> Vector3:
	return GRIP * Vector3(side, 1.0, 1.0) + Vector3(0.0, STAFF_TOP, 0.0).rotated(Vector3.RIGHT, -tilt(cast_k, channeling))


## A hit: the skin flashes red.
func hurt() -> void:
	_hurt = 1.0


## A level-up: a pillar of golden light and sparks rising off the mage.
func level_up() -> void:
	fx.level.restart()
	var pillar := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = 1.3
	m.bottom_radius = 1.0
	m.height = 5.0
	m.cap_top = false
	m.cap_bottom = false
	pillar.mesh = m
	var mat := View.glow(Color(1.0, 0.8, 0.35), 1.3, 0.7)
	mat.albedo_texture = _fade_up()
	pillar.material_override = mat
	pillar.position = Vector3(0.0, 2.5, 0.0)
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pillar)
	var tw := pillar.create_tween().set_parallel()
	pillar.scale = Vector3(0.3, 1.0, 0.3)
	tw.tween_property(pillar, "scale", Vector3(1.3, 1.0, 1.3), 1.4).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(mat, "albedo_color:a", 0.0, 1.4).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(pillar.queue_free)
	View.flash(View.flat(global_position) if is_inside_tree() else Vector2.ZERO, 260.0, 1.0, Color(1.0, 0.8, 0.4))


func _pose(delta: float) -> void:
	var moving := clampf(_speed / 4.0, 0.0, 1.0)
	_down = move_toward(_down, 1.0 if dead else 0.0, delta * 1.5)
	var breathe := sin(_clock * 2.2)
	body.position.y = 0.025 * breathe * (1.0 - moving) + 0.05 * absf(sin(_clock * 9.0)) * moving - 0.15 * _down
	var to_cam := Vector3.RIGHT.rotated(Vector3.UP, -rotation.y)  # the world's x axis, in the body's turn
	var turn := clampf(angle_difference(rotation.y, PI) * 0.5, -FACE_TURN, FACE_TURN)  # PI: facing the camera
	body.basis = Basis(to_cam, -TILT * (1.0 - _down)) * Basis(Vector3.UP, turn) \
			* Basis(Vector3.RIGHT, LEAN_BACK * (1.0 - _down) - 0.2 * moving)  # leans into its run
	body.scale = Vector3(1.0 + 0.03 * breathe + 0.15 * _down, 1.0 - 0.02 * breathe - 0.5 * _down, 1.0 + 0.15 * _down)
	hat.rotation.z = 1.1 * _down  # knocked off its head
	hat.position.x = 0.35 * _down
	hat.position.y = HAT_Y - 0.3 * _down
	_blink -= delta
	if _blink < -BLINK:
		_blink = randf_range(2.0, 6.0)
	for e in _eyes:
		e.scale.y = 0.15 if _blink < 0.0 or dead else 1.0
	staff.position = GRIP * Vector3(hand, 1.0, 1.0)
	staff.rotation.x = -tilt(cast, channel) * (1.0 - _down)
	staff.rotation.z = -1.2 * _down * signf(hand)  # dropped, outward
	var glow := 0.0
	if channel:
		glow = 0.75 + 0.25 * sin(_clock * 25.0)
	elif cast > 0.0:
		glow = cast
	glow *= 1.0 - _down
	_gem_mat.emission_energy_multiplier = 0.8 + 5.0 * glow
	light.light_energy = (2.3 + 3.5 * glow) * (1.0 - _down)
	light.omni_range = 4.5 + 2.0 * glow
	crystal.scale = Vector3.ONE * (1.0 + 0.35 * glow)
	crystal.rotation.y = _clock * 1.5
	fx.crystal.emitting = glow > 0.3


## The tentacles' chains in 3D: their base under the body, the rest along the
## ground, a stepping one lifted, the tip curled up a little.
func _lay_arms() -> void:
	for i in ARMS:
		var t: Tentacle = arms[i]
		var lift: float = t.lifted()
		var pts := PackedVector3Array()
		for k in t.chain.size():
			var u := float(k) / (t.chain.size() - 1)
			var h := lerpf(ARM_ROOT_H - 0.1 * _down, 0.06, smoothstep(0.0, 0.55, u)) + 0.05 * u * u * u
			h += ARM_LIFT * lift * sin(PI * minf(u * 1.3, 1.0))
			pts.append(View.at(t.chain[k], h))
		_arm_mats[i].set_shader_parameter("pts", pts)
	# The arm holding the staff: from the body's side, up and around the grip.
	var g := GRIP
	var grip := PackedVector3Array([Vector3(0.4, 0.3, -0.15), Vector3(0.6, 0.4, -0.2), Vector3(0.78, 0.55, -0.2),
		g + Vector3(-0.07, 0.0, 0.03), g + Vector3(0.02, 0.06, 0.08), g + Vector3(0.08, 0.12, -0.02)])
	var to_world := global_transform if is_inside_tree() else transform
	for k in grip.size():
		grip[k].x *= hand  # in the staff's hand
		grip[k] = to_world * (body.transform * grip[k] if k < 3 else grip[k])
	_grip_mat.set_shader_parameter("pts", grip)


func _effects(delta: float) -> void:
	_hurt = move_toward(_hurt, 0.0, delta * 4.0)
	_set_skin("hurt", _hurt)
	_set_skin("dead", _down)
	_set_skin("status", status_tint)
	_set_skin("frost", 1.0 if statuses.has("freeze") else 0.0)
	_set_skin("quad", (0.7 + 0.3 * sin(_clock * 6.0)) if statuses.has("quad") else 0.0)
	fx.burn.emitting = statuses.has("burn") and not dead
	fx.poison.emitting = statuses.has("poison") and not dead
	fx.freeze.emitting = statuses.has("freeze") and not dead
	fx.quad.emitting = statuses.has("quad") and not dead
	fx.meditate.emitting = meditating and not dead
	_stars.visible = statuses.has("stun") and not dead
	_stars.rotation.y = _clock * 4.0
	var ring := Color.TRANSPARENT
	if statuses.has("quad"):
		ring = Color(0.7, 0.3, 1.0, 0.45 + 0.15 * sin(_clock * 6.0))
	elif meditating:
		ring = Color(0.3, 0.6, 1.0, 0.5 + 0.2 * sin(_clock * 3.0))
	_ring.visible = ring.a > 0.0 and not dead
	if _ring.visible:
		_ring.material_override.albedo_color = Color(ring.r * 1.5, ring.g * 1.5, ring.b * 1.5, ring.a)
		_ring.rotation.y = -_clock * 0.8
	# The shield: a bubble, rippling where it is hit.
	if shield < _shield_was - 0.001:
		_hit = 1.0
		bubble.material_override.set_shader_parameter("hit_dir", Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU))
	_shield_was = shield
	_hit = move_toward(_hit, 0.0, delta * 2.0)
	bubble.visible = (shield > 0.0 or _hit > 0.0) and not dead
	bubble.material_override.set_shader_parameter("strength", shield)
	bubble.material_override.set_shader_parameter("hit", _hit)
	bubble.scale = Vector3.ONE * (1.0 + 0.04 * sin(_clock * 3.0) + 0.08 * _hit)
	# weird_eye: arrows on the ground, out of the body's turn.
	while _arrows.size() < arrows.size():
		var a := MeshInstance3D.new()
		a.mesh = _arrow_mesh()
		a.material_override = View.glow(Color(1.0, 0.7, 0.2), 1.3, 0.9)
		a.top_level = true
		a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(a)
		_arrows.append(a)
	for k in _arrows.size():
		var a: MeshInstance3D = _arrows[k]
		a.visible = k < arrows.size() and not dead
		if a.visible:
			var d: Vector2 = arrows[k]
			var bob := 0.12 * sin(_clock * 5.0 + k)
			a.global_position = global_position + Vector3(d.x, 0.0, d.y) * (ARROW_AT + bob) + Vector3(0.0, 0.06, 0.0)
			a.rotation = Vector3(0.0, View.yaw(d.angle()), 0.0)


## A skin uniform on the body and every arm, when it changes.
func _set_skin(key: String, v: Variant) -> void:
	if _uniforms.get(key) == v:
		return
	_uniforms[key] = v
	skin.set_shader_parameter(key, v)
	for m in _arm_mats:
		m.set_shader_parameter(key, v)
	_grip_mat.set_shader_parameter(key, v)


## A tentacle tube (shared mesh) with its own skin: the shader lays it along its points.
func _arm() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _tube_mesh()
	var mat := ShaderMaterial.new()
	mat.shader = SKIN
	mat.set_shader_parameter("arm", true)
	m.material_override = mat
	m.custom_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 4, 6))  # the shader moves its vertices: never culled near the mage
	add_child(m)
	_arm_mats.append(mat)
	return m


func _build_body() -> void:
	if not _parts:
		_parts = _split(ArgileModel.mesh(BODY_MODEL, BODY_SIZE), HAT_Y)
	skin.set_shader_parameter("tex", (_parts[0].surface_get_material(0) as StandardMaterial3D).albedo_texture)
	_set_skin("base_hue", BASE_HUE)
	_set_skin("cloth", CLOTH)
	_set_skin("skin_paint", SKIN_PAINT)
	body.add_child(_mesh(_parts[0], skin, Vector3.ZERO))
	if not _eye_mat:
		_eye_mat = ShaderMaterial.new()
		_eye_mat.shader = EYE
	for s in [-1.0, 1.0]:
		var e := _mesh(_sphere(EYE_R, EYE_R), _eye_mat, EYE_AT * Vector3(s, 1, 1))
		e.rotation = Vector3(0.35, -0.3 * s, 0.0)  # looking up and a little outward: at the camera
		body.add_child(e)
		_eyes.append(e)
	# The hat, a mesh of its own pivoting on its brim: knocked off when down.
	hat.position = Vector3(0, HAT_Y, 0)
	body.add_child(hat)
	hat.add_child(_mesh(_parts[1], skin, Vector3(0, -HAT_Y, 0)))
	_stars.position = Vector3(0, 1.75, 0.08)
	body.add_child(_stars)
	for k in 3:
		var star := View.glow(Color(1.0, 0.9, 0.3), 3.0, 1.0, false)
		star.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		var s := _mesh(star_mesh(), star, Vector3.FORWARD.rotated(Vector3.UP, k * TAU / 3.0) * 0.45)
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_stars.add_child(s)


func _build_staff() -> void:
	staff.position = GRIP
	add_child(staff)
	_wood.position.y = -STAFF_LOW
	_wood.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	staff.add_child(_wood)
	var gem := SphereMesh.new()  # the flash of a cast, over the model's own crystal
	gem.radius = 0.07
	gem.height = 0.22
	gem.radial_segments = 6
	gem.rings = 2  # facets
	_gem_mat.emission_enabled = true
	_gem_mat.roughness = 0.1
	_gem_mat.metallic = 0.3
	crystal.mesh = gem
	crystal.material_override = _gem_mat
	crystal.position = Vector3(0, STAFF_TOP, 0)
	crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	staff.add_child(crystal)
	light.omni_attenuation = 1.2
	light.position = Vector3(0, STAFF_TOP, 0)
	staff.add_child(light)
	set_staff("staff_oak")


## The staff in hand: an item of Profile.ITEMS ("staff_ember"...), its model
## and its crystal's light.
func set_staff(id: String) -> void:
	if not STAFFS.has(id) or not ResourceLoader.exists(STAFF_MODEL % id):
		id = "staff_oak"
	_wood.mesh = ArgileModel.mesh(STAFF_MODEL % id, STAFF_LOW + STAFF_TOP + 0.08)
	_gem_mat.albedo_color = STAFFS[id]
	_gem_mat.emission = STAFFS[id]
	light.light_color = STAFFS[id]


func _build_fx() -> void:
	bubble.mesh = _sphere(0.95, 0.95)
	var sm := ShaderMaterial.new()
	sm.shader = SHIELD
	bubble.material_override = sm
	bubble.position = Vector3(0, 0.55, 0)
	bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bubble.visible = false
	add_child(bubble)
	var plane := PlaneMesh.new()
	plane.size = Vector2(3.2, 3.2)
	_ring.mesh = plane
	var rm := View.glow(Color.WHITE, 1.0)
	rm.albedo_texture = ring_tex()
	_ring.material_override = rm
	_ring.position.y = 0.03
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)
	# Statuses: flames, green drips, frost glints, purple motes.
	fx.burn = motes([Color(3.0, 2.4, 1.0), Color(2.6, 0.9, 0.15), Color(0.8, 0.1, 0.0, 0.0)], 60, 0.7, 0.45,
		Vector3(0, 0.5, 0), 0.5, Vector3(0, 3.0, 0), 0.4)
	fx.poison = motes([Color(0.9, 2.6, 0.4), Color(0.4, 1.4, 0.15, 0.0)], 24, 0.9, 0.16,
		Vector3(0, 0.6, 0), 0.5, Vector3(0, -2.5, 0), 0.3)
	fx.freeze = motes([Color(2.4, 3.0, 3.5), Color(0.6, 1.2, 2.0, 0.0)], 30, 1.2, 0.13,
		Vector3(0, 0.5, 0), 0.6, Vector3(0, 0.15, 0), 0.15)
	fx.quad = motes([Color(2.0, 0.9, 3.0), Color(0.8, 0.2, 1.5, 0.0)], 30, 1.0, 0.16,
		Vector3(0, 0.2, 0), 0.7, Vector3(0, 1.8, 0), 0.2)
	# Meditatio: mana drawn in from a ring, spiralling to the mage.
	var med := motes([Color(0.6, 1.4, 3.0, 0.0), Color(0.5, 1.2, 3.0), Color(1.5, 2.5, 3.0, 0.0)], 40, 1.3, 0.13,
		Vector3(0, 0.4, 0), 0.0, Vector3(0, 0.4, 0), 0.0)
	var pm: ParticleProcessMaterial = med.process_material
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 1.6
	pm.emission_ring_inner_radius = 1.3
	pm.emission_ring_height = 0.4
	pm.orbit_velocity_min = 0.35
	pm.orbit_velocity_max = 0.45
	pm.radial_accel_min = -2.6
	pm.radial_accel_max = -2.2
	fx.meditate = med
	# Sparks off the crystal while it shines.
	fx.crystal = motes([Color(1.5, 3.0, 3.5), Color(0.4, 1.2, 2.0, 0.0)], 16, 0.5, 0.07,
		Vector3.ZERO, 0.08, Vector3(0, -0.5, 0), 0.8)
	crystal.add_child(fx.crystal)
	# A level-up: golden sparks shoot up.
	var lv := motes([Color(3.0, 2.4, 1.0), Color(2.0, 1.2, 0.3), Color(1.0, 0.5, 0.1, 0.0)], 70, 1.2, 0.14,
		Vector3(0, 0.3, 0), 0.6, Vector3(0, -1.5, 0), 4.0)
	lv.one_shot = true
	lv.explosiveness = 0.85
	(lv.process_material as ParticleProcessMaterial).direction = Vector3.UP
	(lv.process_material as ParticleProcessMaterial).spread = 35.0
	fx.level = lv
	for k in fx:
		if not fx[k].get_parent():
			add_child(fx[k])


## Glowing particles (additive soft dots) going through `colors` over their
## `life` s: from a sphere of `radius` at `at`, pulled by `gravity`, launched at `speed` m/s.
static func motes(colors: Array, amount: int, life: float, size: float, at: Vector3, radius: float,
		gravity: Vector3, speed: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = Quality.amount(amount)
	p.lifetime = life
	p.emitting = false
	p.position = at
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-3, -2, -3), Vector3(6, 6, 6))
	var pm := ParticleProcessMaterial.new()
	if radius > 0.0:  # a ring around the body: inside it they would be hidden
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_axis = Vector3.UP
		pm.emission_ring_radius = radius
		pm.emission_ring_inner_radius = radius * 0.6
		pm.emission_ring_height = 0.6
	else:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	pm.gravity = gravity
	pm.direction = Vector3.UP
	pm.spread = 180.0
	pm.initial_velocity_min = speed * 0.5
	pm.initial_velocity_max = speed
	pm.damping_min = 0.5
	pm.damping_max = 1.0
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	for k in colors.size():
		offsets.append(float(k) / (colors.size() - 1))
	g.offsets = offsets
	g.colors = PackedColorArray(colors)
	var ramp := GradientTexture1D.new()
	ramp.gradient = g
	pm.color_ramp = ramp
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(0.2, 1.0))
	curve.add_point(Vector2(1, 0.2))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = spark()
	p.draw_pass_1 = q
	return p


## The particles' material, shared: a soft round dot, added light, facing the camera.
static func spark() -> StandardMaterial3D:
	if not _spark:
		_spark = StandardMaterial3D.new()
		_spark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spark.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_spark.disable_fog = true
		_spark.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_spark.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_spark.vertex_color_use_as_albedo = true
		_spark.albedo_texture = dot_tex()
		_spark.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _spark


static func dot_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 32
	t.height = 32
	return t


## A thin glowing ring with a soft inside, for the ground.
static func ring_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.6, 0.82, 0.9, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.1), Color(1, 1, 1, 0.2), Color(1, 1, 1, 1), Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 128
	t.height = 128
	return t


## Bright at the bottom, gone at the top (a cylinder's UV.y runs top to bottom).
static func _fade_up() -> GradientTexture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(0, 1)
	t.width = 4
	t.height = 64
	return t


static func _sphere(r: float, half_h: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = half_h * 2.0
	s.radial_segments = 24
	s.rings = 12
	return s


## `m` cut in two at the height `y`: [the triangles under it, those over it],
## turned to face -z (the forge's models face +z). Each vertex's color says
## whose paint it is (skin_mask): red 1 the octopus's skin, 0 its clothes.
static func _split(m: Mesh, y: float) -> Array:
	var arrays := m.surface_get_arrays(0)
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var flip := PackedVector3Array()
	for p in v:
		flip.append(Vector3(-p.x, p.y, -p.z))
	var mask := skin_mask(flip, idx)
	var out := []
	for over in [false, true]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for t in range(0, idx.size(), 3):
			if (v[idx[t]].y + v[idx[t + 1]].y + v[idx[t + 2]].y > 3.0 * y) != over:
				continue
			for k in 3:
				var i: int = idx[t + k]
				st.set_color(Color(mask[t / 3], 0, 0))
				st.set_normal(Vector3(-n[i].x, n[i].y, -n[i].z))
				st.set_uv(uv[i])
				st.add_vertex(flip[i])
		st.index()
		var part := st.commit()
		part.surface_set_material(0, m.surface_get_material(0))
		out.append(part)
	return out


## Which of the body's triangles (`v` facing -z, m) are the octopus's skin (1)
## and which its clothes (0): its paint does not tell them apart (both violet),
## the shape does. The skin is the head under the brim, seen from the front:
## its normals point away from the head's center (the brim's, a sheet over
## it, do not), the robe and collar are under SKIN_LOW, the hat over
## SKIN_HIGH and the crown's foot narrower than the forehead; the head's back
## is under the brim, never seen. Then each triangle takes its
## neighbors' clear majority, so no stray speck of the wrong paint stays.
static func skin_mask(v: PackedVector3Array, idx: PackedInt32Array) -> PackedFloat32Array:
	var tris := idx.size() / 3
	var mask := PackedFloat32Array()
	mask.resize(tris)
	for t in tris:
		var a := v[idx[3 * t]]
		var b := v[idx[3 * t + 1]]
		var c := v[idx[3 * t + 2]]
		var p := (a + b + c) / 3.0
		var r := Vector2(p.x, p.z).length()
		var out := (c - a).cross(b - a).normalized().dot((p - HEAD_C).normalized())  # 1: facing away from the head's center
		var skin := p.y > SKIN_LOW and p.y < SKIN_HIGH and p.z < 0.1 and r < 0.48 and not (p.y > 1.0 and r < 0.42 and p.z > -0.3) \
			and (p.y > COLLAR_Y or absf(p.x) < 0.15) \
			and (out > 0.82 or (p.z < -0.1 and p.y < 1.02))  # the eye sockets and the snout: facing forward
		mask[t] = 1.0 if skin else 0.0
	# Neighbors: the triangles sharing a vertex (welded by position: UV seams split them).
	var weld := {}
	var near := []  # per welded vertex, its triangles
	var ids := PackedInt32Array()
	ids.resize(idx.size())
	for k in idx.size():
		var key := v[idx[k]].snapped(Vector3.ONE * 1e-4)
		if not weld.has(key):
			weld[key] = near.size()
			near.append([])
		ids[k] = weld[key]
		near[ids[k]].append(k / 3)
	for pass_i in 2:
		var next := mask.duplicate()
		for t in tris:
			var sum := 0.0
			var cnt := 0
			for k in 3:
				for o in near[ids[3 * t + k]]:
					sum += mask[o]
					cnt += 1
			var f := sum / cnt
			if f > 0.7 or f < 0.3:  # a clear majority: a border stays where it is
				next[t] = roundf(f)
		mask = next
	return mask


func _mesh(m: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = at
	return mi


## The tentacles' tube, shared: rings along UV.y (0 base, 1 tip), around UV.x;
## its shape comes from the shader.
static func _tube_mesh() -> ArrayMesh:
	if _tube:
		return _tube
	const RINGS := 22
	const SIDES := 8
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in RINGS:
		for s in SIDES + 1:
			st.set_uv(Vector2(float(s) / SIDES, float(r) / (RINGS - 1)))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(0, float(r) / RINGS, 0))
	for r in RINGS - 1:
		for s in SIDES:
			var a := r * (SIDES + 1) + s
			var b := a + SIDES + 1
			for i in [a, a + 1, b, a + 1, b + 1, b]:
				st.add_index(i)
	_tube = st.commit()
	return _tube


## A flat arrow pointing -z, for the ground.
static func _arrow_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3(0, 0, -0.32), Vector3(0.2, 0, 0.05), Vector3(-0.2, 0, 0.05),
			Vector3(0.08, 0, 0.0), Vector3(0.08, 0, 0.2), Vector3(-0.08, 0, 0.0),
			Vector3(-0.08, 0, 0.0), Vector3(0.08, 0, 0.2), Vector3(-0.08, 0, 0.2)]:
		st.set_normal(Vector3.UP)
		st.add_vertex(v)
	return st.commit()


## A flat five-pointed star (stun), lying on its back toward the camera.
static func star_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 10:
		var a0 := k * TAU / 10.0
		var a1 := (k + 1) * TAU / 10.0
		var r0 := 0.16 if k % 2 == 0 else 0.07
		var r1 := 0.07 if k % 2 == 0 else 0.16
		st.set_normal(Vector3.BACK)
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(sin(a0) * r0, cos(a0) * r0, 0))
		st.add_vertex(Vector3(sin(a1) * r1, cos(a1) * r1, 0))
	return st.commit()
