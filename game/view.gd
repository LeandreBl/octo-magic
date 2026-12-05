class_name View
extends Node3D
## The world seen in 3D, from above at a slant. The game itself stays on a 2D
## plane: positions, collisions, the network and the tests are in pixels
## (Arena.RECT); only the look is 3D. A world pixel (x, y) is the 3D point
## (x * PX, height, y * PX): y = 0 is the ground, +x right, +z down the screen.
## Every visual is a Node3D, child of the 2D node it shows (it then ignores the
## 2D transform: place it with View.at each frame, or once if it never moves).
## One View per game (main.gd): the camera following the local mage, the night
## (moon, fog, glow) and the flashes of light (View.flash).

const PX := 1.0 / 32.0  # meters per world pixel: a mage (radius 12 px) is ~0.75 m wide
const PITCH := 60.0  # degrees below the horizon the camera looks down
const FOV := 40.0  # vertical, degrees
## Meters from the camera to the mage: the ground seen around it spans about
## what the 2D camera showed (1280x720 / Player.ZOOM px).
const DISTANCE := 24.0
## Near the castle (the top of the arena, around its gate) the camera draws
## back and looks up at it, so its towers and keep show: fully within
## CASTLE_NEAR px of the top edge (its stairs), fading out over CASTLE_FADE px
## more, CASTLE_HALF px either side of the middle; at most
## CASTLE_BACK times farther, its aim CASTLE_LIFT m up the map; eased.
const CASTLE_NEAR := 450.0
const CASTLE_FADE := 450.0
const CASTLE_HALF := 650.0
const CASTLE_BACK := 0.55
const CASTLE_LIFT := 6.0
const WARM_FRAMES := 6  # frames what a run draws is drawn at its start (warm)
const FOLLOW := 10.0  # how fast the camera catches up with its mage, per second
const MOON := Color(0.6, 0.66, 0.85)
const AMBIENT := Color(0.24, 0.27, 0.38)
const SKY := Color(0.02, 0.025, 0.05)
const EDGE := 128.0  # world px beyond the arena the camera may show (the wall, the woods), like the 2D camera's limits
const SIDES := 0.75  # of the seen box's width held in: the view is a trapezoid, its far corners may see farther out

## Out of a run (the title menu and its screens) the camera stands low near
## the waiting mage, the castle behind it, swaying slowly; the mage stands
## right of the menu, at TITLE_RIGHT of the screen's half-width. Launching a
## run, it glides to the run's camera over TITLE_BLEND s (and back after).
const TITLE_RADIUS := 9.0  # m from the mage
const TITLE_HEIGHT := 2.6  # m above the ground
const TITLE_RIGHT := 0.5
const TITLE_BLEND := 1.8
const SOULS := 7  # lost souls drifting over the graves behind the title menu
const SOUL := Color(0.55, 0.8, 1.0)

const FLASHES_MAX := 8  # flash lights at once: each lit object pays a pass per light (Compatibility)
const Pickup := preload("res://game/pickup.gd")
static var world: View
signal loading(what: String)  # warm: what is being prepared now (the loading screens show it)
signal warmed  # warm is done
signal fetched  # the data pack is mounted (fetch): its models load
## warm's steps, in order: the loading screens list them (step: the one under way).
const WARM_STEPS := ["Monsters", "Monsters' shots and spells", "Treasures", "Spells"]
var progress := 0.0  # warm: 0 .. 1, 1 once warmed
var step := -1  # the WARM_STEPS index warm is at; WARM_STEPS.size() once warmed
var _warmed_level := ""  # the graphics quality warm drew at
var _kept := []  # the materials warm drew: their shaders live on
## The web build's heavy data (the graveyard's art and models, the monsters,
## the music) is a second pack, export preset WebData: fetched behind the
## menus (fetch), so the rune gate only waits for the engine and the menus.
const DATA_PACK := "index.data.pck"
const DATA_PROBE := "res://assets/maps/graveyard/ground.png"  # in it
const DATA_SHARE := 0.6  # of the loading bars: the download, then warm
var _from := 0.0  # progress warm starts from (the download's share, when there was one)

var camera := Camera3D.new()
## Where the world's sounds are heard from (Sfx.world_player): the local mage,
## a little above it, turned like the camera (right on screen is right in the ear).
var ear := AudioListener3D.new()
const EAR_HEIGHT := 2.0
var moon := DirectionalLight3D.new()
var env := WorldEnvironment.new()
var focus := Vector3.ZERO  # where the camera looks: its mage, eased
var shake := 0.0  # m of camera shake left, decaying (View.quake)
var stage := Vector2.ZERO  # world px the camera turns to for a moment (View.turn_to)
var stage_w := 0.0  # 0 .. 1: how far it has turned there
var _stage: Tween
var _focused := false
var _castle := 0.0  # 0 .. 1: how far the camera has drawn back toward the castle
var _flashes := 0  # View.flash lights alive
var title := 1.0  # 1: the title camera, 0: the run's; eased between (TITLE_BLEND)
var _clock := 0.0  # s of real time: the title's slow moves (the world is paused there)
var _souls := Node3D.new()


## A world pixel at height h (meters) above the ground.
static func at(p: Vector2, h := 0.0) -> Vector3:
	return Vector3(p.x * PX, h, p.y * PX)


## A 3D point back on the ground plane, in world pixels.
static func flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z) / PX


## A 2D heading (radians, 0 = +x) as a rotation about the vertical axis, for a
## model facing -z (Godot's forward).
static func yaw(angle: float) -> float:
	return -angle - PI / 2.0


func _enter_tree() -> void:
	world = self


func _exit_tree() -> void:
	if world == self:
		world = null
		Monster3D.free_templates()  # out of the tree: nothing else frees them


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # the title's camera, mage and souls move while the world is paused
	camera.fov = FOV
	camera.near = 0.5
	camera.far = 200.0
	camera.rotation = Vector3(-deg_to_rad(PITCH), 0.0, 0.0)
	add_child(camera)
	camera.make_current()
	add_child(ear)
	ear.make_current()
	moon.light_color = MOON
	moon.light_energy = 0.22  # dark: the lamps and the spells are what lights the way
	moon.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(-30.0), 0.0)
	add_child(moon)
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = AMBIENT
	e.ambient_light_energy = 0.14
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.1
	e.glow_enabled = true  # emissive spells, lamps and eyes bloom
	e.glow_intensity = 0.9
	e.glow_bloom = 0.05
	e.glow_hdr_threshold = 0.9
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.fog_enabled = true
	e.fog_light_color = Color(0.05, 0.07, 0.14)
	e.fog_density = 0.012
	env.environment = e
	add_child(env)
	_make_souls()
	Quality.hub.changed.connect(_quality)
	_quality()


## The moon's shadows and the glow at the graphics quality (Quality): two
## cascades, one map or none; each shadow map draws the casters once more.
func _quality() -> void:
	moon.shadow_enabled = Quality.s.shadows > 0
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if Quality.s.shadows > 1 else DirectionalLight3D.SHADOW_ORTHOGONAL
	moon.directional_shadow_max_distance = 40.0
	env.environment.glow_enabled = Quality.s.glow
	if _warmed_level and _warmed_level != Quality.level and progress >= 1.0:
		warm()  # another level, other variants (the moon's shadows): all of them again, now


func _process(delta: float) -> void:
	_clock += delta
	var main := get_parent()
	var p: Node2D = main.local_player() if main and main.has_method("local_player") else null
	if p:
		var m: Vector2 = p.global_position
		var near := clampf(1.0 - (m.y - Arena.RECT.position.y - CASTLE_NEAR) / CASTLE_FADE, 0.0, 1.0) \
			* clampf((CASTLE_HALF - absf(m.x - Arena.RECT.get_center().x)) / 200.0, 0.0, 1.0)
		_castle = move_toward(_castle, smoothstep(0.0, 1.0, near), delta * 0.8)
		var to := at(_held(m)) - Vector3(0.0, 0.0, CASTLE_LIFT * _castle)
		focus = to if not _focused else focus.lerp(to, minf(1.0, FOLLOW * delta))
		_focused = true
		ear.transform = Transform3D(camera.basis, at(m, EAR_HEIGHT))
	var back := Vector3(0.0, sin(deg_to_rad(PITCH)), cos(deg_to_rad(PITCH))) * DISTANCE * (1.0 + CASTLE_BACK * _castle)
	shake = move_toward(shake, 0.0, delta * 1.5)
	var jolt := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake * shake
	var look := focus.lerp(at(_held(stage)), stage_w) if stage_w > 0.0 else focus
	var pose := Transform3D(Basis.from_euler(Vector3(-deg_to_rad(PITCH), 0.0, 0.0)), look + back + jolt)
	var run := get_node_or_null(^"/root/Run")  # an autoload: not a global this class may name (tests load it without)
	var running: bool = run != null and run.active
	title = move_toward(title, 0.0 if running else 1.0, delta / TITLE_BLEND)
	_souls.visible = title > 0.0
	if title > 0.0 and p:
		var k := smoothstep(0.0, 1.0, title)
		pose = pose.interpolate_with(_title_pose(at(p.global_position)), k)
		if not running and p.hp > 0.0:  # the world is paused: the mage waits, facing the camera
			var eye := flat(pose.origin) - p.global_position
			p._angle = lerp_angle(p._angle, eye.angle(), minf(1.0, 2.0 * delta))
			p.mage.step(p.global_position, p._angle, delta, _clock, Arena.RECT, [], true)
		_drift_souls(at(p.global_position), 0.0 if not running else (1.0 - title) * 14.0)
	camera.transform = pose


## The title's camera for a mage at m: low, south-east of it and looking
## north past it to the castle, swaying slowly; shifted left so the mage
## stands right of the menu.
func _title_pose(m: Vector3) -> Transform3D:
	var a := 0.62 + 0.12 * sin(_clock * 0.05)
	var eye := m + Vector3(sin(a), 0.0, cos(a)) * TITLE_RADIUS + Vector3(0.0, TITLE_HEIGHT + 0.25 * sin(_clock * 0.13), 0.0)
	var t := Transform3D(Basis(), eye).looking_at(m + Vector3(0.0, 1.9, 0.0))
	var view := get_viewport().get_visible_rect().size
	var half_w := TITLE_RADIUS * tan(deg_to_rad(FOV) / 2.0) * view.x / view.y
	t.origin -= t.basis.x * half_w * TITLE_RIGHT
	return t


## A few pale souls, each a glowing wisp trailing motes, wandering over the
## graves around the mage (title only).
func _make_souls() -> void:
	add_child(_souls)
	var head := Mage3D.spark().duplicate() as StandardMaterial3D
	head.vertex_color_use_as_albedo = false
	head.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	head.albedo_color = Color(SOUL.r * 3.0, SOUL.g * 3.0, SOUL.b * 3.0)
	for i in SOULS:
		var s := Node3D.new()
		var q := MeshInstance3D.new()
		q.mesh = QuadMesh.new()
		q.mesh.size = Vector2(0.55, 0.55)
		q.material_override = head
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.add_child(q)
		var trail := Mage3D.motes([Color(SOUL, 0.9), Color(SOUL.r * 0.6, SOUL.g * 0.7, SOUL.b, 0.0)], 24, 1.6, 0.22,
			Vector3.ZERO, 0.0, Vector3(0.0, 0.25, 0.0), 0.15)
		trail.emitting = true
		s.add_child(trail)
		_souls.add_child(s)


## The souls on their slow loops: each its own orbit (radius, speed, height)
## around a spot a few meters behind and beside the mage; `rise` m higher
## (a run starting: they fly off into the night).
func _drift_souls(m: Vector3, rise: float) -> void:
	for i in _souls.get_child_count():
		var s := _souls.get_child(i) as Node3D
		var r := 4.0 + 2.2 * i
		var w := (0.12 + 0.03 * (i % 3)) * (1.0 if i % 2 else -1.0)
		var ang := _clock * w + i * 2.4
		var c := m + Vector3(-2.0 + (i % 3) * 2.0, 0.0, -3.0 - i * 1.2)
		s.position = c + Vector3(cos(ang) * r, 1.2 + 0.6 * sin(_clock * 0.7 + i) + 0.3 * (i % 2) + rise * (1.0 + 0.15 * i), sin(ang) * r * 0.6)


## Where the camera looks for a mage at m: moved back toward the middle so
## it shows little beyond the arena (Arena.RECT grown by EDGE).
func _held(m: Vector2) -> Vector2:
	var box := seen(m, get_viewport().get_visible_rect().size)
	box = box.grow_individual(-box.size.x * (1.0 - SIDES) / 2.0, 0.0, -box.size.x * (1.0 - SIDES) / 2.0, 0.0)
	var room := Arena.RECT.grow(EDGE)
	var out := m
	for k in 2:
		if box.size[k] >= room.size[k]:
			out[k] = m[k] + room.get_center()[k] - box.get_center()[k]
		else:
			out[k] = m[k] + maxf(0.0, room.position[k] - box.position[k]) - maxf(0.0, box.end[k] - room.end[k])
	return out


## What a run will draw, drawn once before it, far off the map (SpellIcon.AT)
## and seen by a hidden viewport of this world (its moon, its environment, a
## lamp): the web build (WebGL) compiles a shader variant at its first draw
## (by material, by pass: lit by a lamp or a spell, in the moon's shadows,
## instanced as particles...), a freeze of a quarter second each on some
## browsers; and builds a monster's body at its first spawn. Every monster
## look, its shots, ground zones, drops, every base spell flying, the hits,
## bursts, blasts, the level-up's halo and the floating numbers.
func warm() -> void:
	var vp := SubViewport.new()  # this world seen elsewhere: the same variants as the screen's, none of it on screen
	vp.size = Vector2i(320, 180)
	vp.world_3d = get_viewport().find_world_3d()
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.scaling_3d_scale = get_viewport().scaling_3d_scale
	vp.msaa_3d = get_viewport().msaa_3d
	vp.use_hdr_2d = get_viewport().use_hdr_2d
	var eye := Camera3D.new()
	eye.fov = FOV
	eye.far = 200.0
	eye.rotation = Vector3(-deg_to_rad(PITCH), 0.0, 0.0)
	eye.position = at(SpellIcon.AT) + Vector3(0.0, sin(deg_to_rad(PITCH)), cos(deg_to_rad(PITCH))) * 12.0
	vp.add_child(eye)
	add_child(vp)
	eye.make_current()
	Quality.s = Quality.s.merged({"bursts": 1000, "lights": 1.0})  # none skipped for the caps (restored after)
	var holder := Node3D.new()
	holder.position = at(SpellIcon.AT)
	vp.add_child(holder)
	var light := OmniLight3D.new()  # as a lamp or a spell: the lit variants
	light.omni_range = 8.0
	light.position = Vector3(0.0, 1.5, 0.0)
	holder.add_child(light)
	var looks := Monster3D.LOOKS.keys()
	var total := looks.size() + 3.0  # a monster each, then a unit per other step
	for i in looks.size():  # one a frame: the loading screens name it while it builds
		_warm_at(0, tr("Monsters") + " (%d/%d) · %s" % [i + 1, looks.size(), looks[i].capitalize()], i / total)
		holder.add_child(Monster3D.make(looks[i], 16.0) if not Monster3D.crowded(looks[i]) else _stand(looks[i]))
		await get_tree().process_frame
	_warm_at(1, tr("Monsters' shots and spells"), looks.size() / total)
	for fx in MonsterFx.SHOTS:
		holder.add_child(MonsterFx.shot(fx))
	for mode in MonsterFx.ZONE_MODES.values() + [0]:
		holder.add_child(MonsterFx.zone_plane(1.0, Color.RED, mode))
	for fx in MonsterFx.ZONE_MODES.keys() + ["shadow"]:
		MonsterFx.zone_burst(fx, holder, Vector3.ZERO, 1.0, Color.RED)
	MonsterFx.explosion(holder, Vector3.ZERO, 1.0)
	for fx in MonsterFx.SHOTS:
		MonsterFx.impact(holder, Vector3.ZERO, MonsterFx.SHOTS[fx][0])
	for fx in ["poison", "fire_pool"]:
		MonsterFx.zone_life(fx, 1.0, holder)
	var beam := MonsterFx.beam(4.0, 0.3)
	holder.add_child(beam)
	MonsterFx.set_beam(beam, 0.5, 0.2, 1.0)  # charged, firing
	var marked := _stand(looks[0])  # every aura and status a monster can wear
	holder.add_child(marked)
	for fx in ["fire", "drip", "shield", "ghost", "status_burn", "status_poison", "status_freeze", "status_stun"] + MonsterFx.AURAS.keys():
		MonsterFx.aura(fx, marked, looks[0], 16.0 * PX, 1.0)
	await get_tree().process_frame
	_warm_at(2, tr("Treasures"), (looks.size() + 1) / total)
	for k in Pickup.GLOW:
		holder.add_child(Pickup._build(k, 10))
	await get_tree().process_frame
	_warm_at(3, tr("Spells"), (looks.size() + 2) / total)
	for e in get_node("/root/Profile").base_spells if DisplayServer.get_name() != "headless" else []:  # flying, as the HUD's icons show them (SpellIcon.Stage, physics off); headless: nothing to compile
		var stage := SpellIcon.Stage.new()
		stage.spell = e.spell
		vp.add_child(stage)
	for el in ["fire", "ice", "lightning", "poison", "arcane"]:
		SpellVfx.burst(holder, Vector3.ZERO, Color.WHITE, el)
		SpellVfx.hit(holder, Vector2.ZERO, Vector2(-10.0, 0.0), Color.WHITE, el)  # + bone chips (lit, shadowed particles)
	SpellVfx.halo(holder, Vector2.ZERO, 60.0, 0.3)  # the level-up's ground shockwave (spell/ground.gdshader) and motes
	SpellVfx.blast(holder, Vector2.ZERO, 20.0, Color.WHITE)
	for kind in [Feel.HIT, Feel.CRIT, Feel.DOT, Feel.HURT]:
		Feel.number(SpellIcon.AT, 12.0, kind)
	Feel.banner(SpellIcon.AT, "1")
	View.flash(SpellIcon.AT, 60.0, 0.3)
	var bar: ProgressBar = load("res://ui/hud.gd")._bar(Color.RED)  # the HUD's 2D shaders: its liquid bars, its icons added
	bar.value = 50.0
	vp.add_child(bar)
	var icon := TextureRect.new()
	icon.texture = PlaceholderTexture2D.new()
	icon.material = CanvasItemMaterial.new()
	icon.material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	vp.add_child(icon)
	holder.add_child(Mage3D.new())
	for i in WARM_FRAMES:
		await get_tree().process_frame
	for l in vp.find_children("*", "Light3D", true, false):  # and out of any lamp's reach: other variants
		l.visible = false
	for i in 2:
		await get_tree().process_frame
	Quality.s = Quality.SETS[Quality.level]
	_kept = _materials(vp)  # a material freed frees its shader: compiled again at its next use
	vp.queue_free()
	_warmed_level = Quality.level
	_warm_at(WARM_STEPS.size(), "", 1.0)
	warmed.emit()


## A body of `look` standing still, drawn by its crowd (warm).
static func _stand(look: String) -> MonsterCrowd.Stand:
	var s := MonsterCrowd.Stand.new()
	s.look = look
	return s


## Every material drawn under `root` (overrides, meshes' surfaces, particles').
static func _materials(root: Node) -> Array:
	var out := []
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		out.append_array([n.material_override, n.material_overlay])
		var meshes := []
		if n is MeshInstance3D:
			meshes.append(n.mesh)
			for i in n.get_surface_override_material_count():
				out.append(n.get_surface_override_material(i))
		elif n is GPUParticles3D:
			out.append(n.process_material)
			for i in n.draw_passes:
				meshes.append(n.get_draw_pass_mesh(i))
		elif n is MultiMeshInstance3D and n.multimesh:
			meshes.append(n.multimesh.mesh)
		for m in meshes.filter(func(m): return m):
			for i in m.get_surface_count():
				out.append(m.surface_get_material(i))
	return out.filter(func(m): return m)


func _warm_at(at_step: int, what: String, done: float) -> void:
	step = at_step
	progress = _from + done * (1.0 - _from) if at_step >= 0 else done
	loading.emit(what)


static func _save(path: String, data: PackedByteArray) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return false
	f.store_buffer(data)
	f.close()
	return true


## The data pack's files are there (always, but on the web before fetch).
static func has_data() -> bool:
	return ResourceLoader.exists(DATA_PROBE) or not OS.has_feature("web")


## The data pack fetched and mounted (web), retried until it is; at once when
## its files are there (native, the editor, the tests).
func fetch() -> void:
	if has_data():
		return
	var url: String = JavaScriptBridge.eval("new URL('%s', location.href).href" % DATA_PACK)
	var path := "user://" + DATA_PACK
	while true:
		var req := HTTPRequest.new()  # its download_file is not written on the web: the body, then a file
		add_child(req)
		var done := []
		req.request_completed.connect(func(result: int, code: int, _h, body: PackedByteArray):
			done.append(result == HTTPRequest.RESULT_SUCCESS and code == 200 and _save(path, body)))
		req.request(url)
		while done.is_empty():
			var mb := req.get_downloaded_bytes() / 1e6
			var total := req.get_body_size() / 1e6
			_warm_at(-1, tr("Downloading the graveyard") + (" · %.0f / %.0f MB" % [mb, total] if total > 0.0 else " · %.0f MB" % mb),
				DATA_SHARE * clampf(mb / total, 0.0, 1.0) if total > 0.0 else 0.0)
			await get_tree().process_frame
		req.queue_free()
		if done[0] and ProjectSettings.load_resource_pack(path):
			_from = DATA_SHARE
			fetched.emit()
			return
		_warm_at(-1, tr("Download failed, trying again…"), 0.0)
		await get_tree().create_timer(3.0, true, false, true).timeout


## The ground point (world pixels) under a screen point, or under the mouse.
func ground(screen: Variant = null) -> Vector2:
	var sp: Vector2 = screen if screen is Vector2 else get_viewport().get_mouse_position()
	var from := camera.project_ray_origin(sp)
	var dir := camera.project_ray_normal(sp)
	if absf(dir.y) < 1e-4:
		return flat(focus)
	return flat(from + dir * (-from.y / dir.y))


## The world pixels a mage at `mage` has on screen, as a box: the ground
## under the screen's corners, for a viewport of `size` (its aspect, any size).
func seen(mage: Vector2, size: Vector2) -> Rect2:
	var back := Vector3(0.0, sin(deg_to_rad(PITCH)), cos(deg_to_rad(PITCH))) * DISTANCE
	var box := Rect2(mage, Vector2.ZERO)
	var aspect := size.x / size.y
	var half_v := tan(deg_to_rad(FOV) / 2.0)
	var basis := Basis.from_euler(Vector3(-deg_to_rad(PITCH), 0.0, 0.0))  # the run's camera, not the title's
	for k in 4:
		var sx := (1.0 if k & 1 else -1.0) * half_v * aspect
		var sy := (1.0 if k & 2 else -1.0) * half_v
		var d := basis * Vector3(sx, sy, -1.0)
		var o := at(mage) + back
		var t := -o.y / d.y if d.y < -1e-4 else 1e3
		box = box.expand(flat(o + d * t))
	return box


## The camera turns to world pixel `px` over `look` s, stays `hold` s, then
## back to its mage; in real time (the moment is often slowed, Staging.slow).
static func turn_to(px: Vector2, look: float, hold: float) -> void:
	if not world:
		return
	if world._stage:
		world._stage.kill()
	world.stage = px
	world._stage = world.create_tween().set_ignore_time_scale()
	world._stage.tween_property(world, "stage_w", 1.0, look).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	world._stage.tween_interval(hold)
	world._stage.tween_property(world, "stage_w", 0.0, look).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## The camera shakes: strength in meters (a boss's death, a big blast),
## times the player's setting (Settings.shake).
static func quake(strength: float) -> void:
	if world:
		world.shake = maxf(world.shake, strength * Settings.shake())


## A burst of light at a world pixel (an explosion, a level-up): grows to
## `radius` px, fades out over `time` s.
static func flash(at_px: Vector2, radius: float, time: float, color := Color(1.0, 0.7, 0.3)) -> void:
	if not world or world._flashes >= Quality.lights(FLASHES_MAX):
		return
	world._flashes += 1
	var l := OmniLight3D.new()
	l.tree_exited.connect(func(): if world: world._flashes -= 1)
	l.light_color = color
	l.omni_range = radius * PX * 0.4
	l.light_energy = 4.0
	l.position = at(at_px, 1.2)
	world.add_child(l)
	var tw := l.create_tween().set_parallel()
	tw.tween_property(l, "omni_range", radius * PX, time * 0.3)
	tw.tween_property(l, "light_energy", 0.0, time).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(l.queue_free)


## An unshaded, glowing material: color times energy (above 1 blooms).
static func glow(color: Color, energy := 2.0, alpha := 1.0, add := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color.r * energy, color.g * energy, color.b * energy, alpha * color.a)
	if add:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.disable_fog = true  # fog added over a quad lights its whole square
	if alpha < 1.0 or add:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	return m
