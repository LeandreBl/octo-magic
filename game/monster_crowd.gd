class_name MonsterCrowd
extends MultiMeshInstance3D
## Every body of a look (Monster3D, but the bosses') drawn at once: one
## MultiMesh, a draw per surface, skinned on the GPU. The look's moves are
## baked once into a texture of bone matrices, a row per frame (GPU Gems 3
## ch. 2, "Animated Crowd Rendering"; game/crowd.gdshaderinc reads it). Its
## bodies move, play and flash on their own (Monster3D); once a frame, after
## them all, their instances take where they stand and what they play.

const FPS := 30.0  # baked frames per second of a move (the shader blends two)
## m around what the camera sees on the ground where bodies are still drawn
## (their height, their shadows). ponytail: a flat margin, not the light's
## own frustum: a long shadow from farther off is lost at the screen's edge.
const MARGIN := 4.0
## Bodies drawn (every crowd) above which none casts the moon's shadow: each
## shadow cascade skins every body once more (docs/perf.md: at 1000, 16 of the
## GPU's 27 ms). Back under SHADOWS_ON, they cast again (no flicker between).
const SHADOWS_OFF := 300
const SHADOWS_ON := 250
static var _all := {}  # look -> MonsterCrowd
static var _frame := -1
static var _drawn := 0  # bodies drawn this frame, every crowd
static var _shadows := true
static var _bakes := {}  # model and its moves -> [poses texture, clips]

var clips := {}  # animation -> [first row, frames, length s, loops]
var top := 1.0  # m: the mesh's height (rest), at scale 1
var members: Array[Monster3D] = []


## The crowd of `look`, built at its first body.
static func of(look: String) -> MonsterCrowd:
	if is_instance_valid(_all.get(look)):
		return _all[look]
	var c := MonsterCrowd.new()
	c._build(look)
	_all[look] = c
	var tree := Engine.get_main_loop() as SceneTree
	(View.world if View.world else tree.root).add_child.call_deferred(c)
	return c


## Every crowd forgotten (the world is gone: Monster3D.free_templates); its
## own go with it.
static func free_all() -> void:
	for c in _all.values():
		if is_instance_valid(c) and not c.get_parent() is View:
			c.queue_free()
	_all.clear()


func _ready() -> void:
	process_priority = 1000  # after the bodies moved
	top_level = true  # its instances are where the bodies are
	process_mode = Node.PROCESS_MODE_ALWAYS


func join(m: Monster3D) -> void:
	m._slot = members.size()
	members.append(m)
	if members.size() > multimesh.instance_count:
		multimesh.instance_count = members.size() * 2  # cleared: set again now, in case this frame's were
		_process(0.0)


## `m` gone: the last body takes its place.
func leave(m: Monster3D) -> void:
	var last: Monster3D = members.pop_back()
	if last != m:
		members[m._slot] = last
		last._slot = m._slot


## The bodies seen (and their margin) on the instances, packed from the first.
func _process(_delta: float) -> void:
	var f := Engine.get_process_frames()
	if f != _frame:  # the first crowd this frame: last frame's count decides
		_frame = f
		_shadows = _drawn < (SHADOWS_ON if not _shadows else SHADOWS_OFF + 1)
		_drawn = 0
	var vp := get_viewport()
	var seen := _seen(vp.get_camera_3d() if vp else null)
	var k := 0
	for m in members:
		var p := m.global_position
		if not m.is_visible_in_tree() or m.get_viewport() == vp and not seen.has_point(Vector2(p.x, p.z)):
			continue  # (another viewport's, View.warm's: drawn wherever)
		multimesh.set_instance_transform(k, m.global_transform * Transform3D(m._basis, Vector3.ZERO))
		multimesh.set_instance_color(k, m._tint)
		multimesh.set_instance_custom_data(k, m.pose())
		k += 1
	multimesh.visible_instance_count = k
	_drawn += k
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The ground (x, z) `cam` sees, MARGIN around; everything when it sees the horizon.
static func _seen(cam: Camera3D) -> Rect2:
	var all := Rect2(-1e9, -1e9, 2e9, 2e9)
	if not cam:
		return all
	var size := cam.get_viewport().get_visible_rect().size
	var box := Rect2()
	for k in 4:
		var px := Vector2(size.x if k & 1 else 0.0, size.y if k & 2 else 0.0)
		var o := cam.project_ray_origin(px)
		var d := cam.project_ray_normal(px)
		if d.y > -1e-3:
			return all
		var g := o - d * (o.y / d.y)
		box = Rect2(g.x, g.z, 0, 0) if k == 0 else box.expand(Vector2(g.x, g.z))
	return box.grow(MARGIN)


## Its MultiMesh: the look's template (Monster3D._template) mesh with its
## bones in CUSTOM0/1, its materials posed by the bake.
func _build(look: String) -> void:
	var t := Monster3D._template(look)
	var body: MeshInstance3D = t.find_child("Body", true, false)
	var skel := t.get_node_or_null("Rig/Skeleton3D") as Skeleton3D
	var lib: AnimationLibrary = t.get_node("AnimationPlayer").get_animation_library("")
	var s: Dictionary = Monster3D.LOOKS[look]
	var anims := []
	for m in Monster3D.MOVES[Monster3D.rig_of(s)]:
		var a := Monster3D.move_anim(look, m)
		if lib.has_animation(a) and not a in anims:
			anims.append(a)
	var key := "%s|%s" % [s.get("argile", s.get("model")), anims]
	if not _bakes.has(key):
		_bakes[key] = _bake(t, skel, body.skin, lib, anims)
	var tex: Texture2D = _bakes[key][0]
	clips = _bakes[key][1]
	var mesh := ArrayMesh.new()
	for i in body.mesh.get_surface_count():
		var a := body.mesh.surface_get_arrays(i)
		var n: int = a[Mesh.ARRAY_VERTEX].size()
		var bones := PackedFloat32Array()
		var weights := PackedFloat32Array()
		bones.resize(n * 4)
		weights.resize(n * 4)
		if a[Mesh.ARRAY_BONES]:
			for k in n * 4:
				bones[k] = a[Mesh.ARRAY_BONES][k]
				weights[k] = a[Mesh.ARRAY_WEIGHTS][k]
		else:  # unrigged: all on its one "bone", the body
			for k in n:
				weights[k * 4] = 1.0
		a[Mesh.ARRAY_BONES] = null
		a[Mesh.ARRAY_WEIGHTS] = null
		a[Mesh.ARRAY_CUSTOM0] = bones
		a[Mesh.ARRAY_CUSTOM1] = weights
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
			Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT | Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		var src := body.mesh.surface_get_material(i)
		var mat: ShaderMaterial
		if src is ShaderMaterial:
			mat = src.duplicate()
		else:  # the eyes (View.glow): a glow of their color
			mat = ShaderMaterial.new()
			mat.shader = Monster3D.SHADER
			mat.set_shader_parameter("eyes", (src as BaseMaterial3D).albedo_color)
		mat.set_shader_parameter("crowd", true)
		mat.set_shader_parameter("poses", tex)
		mesh.surface_set_material(i, mat)
	top = body.mesh.get_aabb().end.y
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.custom_aabb = AABB(Vector3(-1e4, -100.0, -1e4), Vector3(2e4, 200.0, 2e4))  # anywhere: never culled, never measured
	multimesh.instance_count = 16
	multimesh.visible_instance_count = 0


## The poses of `anims` a frame each (FPS), every bind's matrix (body space:
## the rig's, the bone's, its bind pose) on a row: [texture, clips]. Unrigged
## (no skeleton): one "bone", the Rig node its moves key (Monster3D._body_moves).
static func _bake(t: Node3D, skel: Skeleton3D, skin: Skin, lib: AnimationLibrary, anims: Array) -> Array:
	var binds := skin.get_bind_count() if skel else 1
	var bind_bone := []
	for b in binds if skel else 0:
		bind_bone.append(skin.get_bind_bone(b) if skin.get_bind_bone(b) >= 0 else skel.find_bone(skin.get_bind_name(b)))
	var order := []  # parents first
	if skel:
		var stack := Array(skel.get_parentless_bones())
		while stack:
			var b: int = stack.pop_back()
			order.append(b)
			stack.append_array(Array(skel.get_bone_children(b)))
	var wings := {}  # bone -> its flap axis (Monster3D._wings)
	for side in ["l", "r"]:
		var b := skel.find_bone("wing." + side) if skel else -1
		if b >= 0:
			wings[b] = (skel.get_bone_global_rest(b).basis.inverse() * Monster3D.WING_AXIS).normalized() * (1.0 if side == "l" else -1.0)
	var root_xf: Transform3D = t.get_node("Rig").transform * (skel.transform if skel else Transform3D())
	var rows := []  # of PackedFloat32Array
	var clips := {}
	for a_name in anims:
		var a: Animation = lib.get_animation(a_name)
		var n := maxi(1, roundi(a.length * FPS))
		clips[a_name] = [rows.size(), n, maxf(a.length, 0.01), a.loop_mode != Animation.LOOP_NONE]
		var tracks := []  # [track, type, bone or property]
		for k in a.get_track_count():
			var path := a.track_get_path(k)
			if skel:
				var b := skel.find_bone(path.get_concatenated_subnames())
				if b >= 0:
					tracks.append([k, a.track_get_type(k), b])
			else:
				tracks.append([k, a.track_get_type(k), path.get_concatenated_subnames()])
		var beat := maxf(1.0, roundf(a.length * Monster3D.WING_BEAT / TAU)) * TAU / a.length  # whole flaps a loop
		for f in n + 1:
			var time := a.length * f / n
			var row := PackedFloat32Array()
			if skel:
				var pos := []
				var rot := []
				var scl := []
				for b in skel.get_bone_count():
					var rest := skel.get_bone_rest(b)
					pos.append(rest.origin)
					rot.append(rest.basis.get_rotation_quaternion())
					scl.append(rest.basis.get_scale())
				for tr in tracks:
					match tr[1]:
						Animation.TYPE_POSITION_3D: pos[tr[2]] = a.position_track_interpolate(tr[0], time)
						Animation.TYPE_ROTATION_3D: rot[tr[2]] = a.rotation_track_interpolate(tr[0], time)
						Animation.TYPE_SCALE_3D: scl[tr[2]] = a.scale_track_interpolate(tr[0], time)
				for b in wings:
					rot[b] = rot[b] * Quaternion(wings[b], sin(time * beat) * Monster3D.WING_ARC)
				var glob := []
				glob.resize(skel.get_bone_count())
				for b in order:
					var local := Transform3D(Basis(rot[b]) * Basis.from_scale(scl[b]), pos[b])
					var p := skel.get_bone_parent(b)
					glob[b] = glob[p] * local if p >= 0 else local
				for b in binds:
					_put(row, root_xf * glob[bind_bone[b]] * skin.get_bind_pose(b))
			else:
				var v := {"position": Vector3.ZERO, "rotation": Vector3.ZERO, "scale": Vector3.ONE}
				for tr in tracks:
					v[tr[2]] = a.value_track_interpolate(tr[0], time)
				_put(row, Transform3D(Basis.from_euler(v.rotation) * Basis.from_scale(v.scale), v.position))
			rows.append(row)
	var data := PackedFloat32Array()
	for r in rows:
		data.append_array(r)
	assert(rows.size() <= 2048, "a crowd's rows: half floats on WebGL count them exactly up to 2048")
	return [ImageTexture.create_from_image(Image.create_from_data(binds * 3, rows.size(), false, Image.FORMAT_RGBAF, data.to_byte_array())), clips]


## A 3x4 matrix's rows, three texels.
static func _put(row: PackedFloat32Array, m: Transform3D) -> void:
	for i in 3:
		row.append(m.basis.x[i])
		row.append(m.basis.y[i])
		row.append(m.basis.z[i])
		row.append(m.origin[i])
