class_name Monster3D
extends Node3D
## A monster's 3D body: a KayKit model (assets/models/kaykit, CC0), rigged and
## animated, with its weapons, colors and effects by look (Run.ENEMIES "look":
## its kind, or kind_variant). Shown by enemy.gd (follows it), its Corpse and
## BossDeath. Each look is built once (template): its parts and weapons merged
## into one skinned mesh, its materials shared; a monster duplicates it.
## Its AnimationPlayer is advanced by hand, only while on screen (220 of them).

const SHADER := preload("res://game/monster.gdshader")
const DIR := "res://assets/models/kaykit/"
const ARGILE := "res://assets/models/argile/monsters/"  # the owner's Argile Forge: rigged and animated GLBs
const KK_HIPS := Vector3(0, 0.405663, 0)  # the KayKit medium skeleton's hips above its root (rest)
const POP_SAT := 1.35  # saturation of the Argile models' paint (they read dull from above at night)
const POP_EDGE := Color(0.3, 0.36, 0.5)  # their moonlit edge (emission, fresnel)
const BLEND := 0.15  # s of blending between two moves
const RISE := 0.5  # s: a new monster climbs out of the ground
const FLASH := 0.12  # s of white when hit
## Meters of footprint radius of each model at scale 1: a monster is scaled so
## that its body covers its hit circle (radius, in px).
const FOOT := {"Skeleton_Minion": 0.5, "Skeleton_Warrior": 0.55, "Skeleton_Rogue": 0.5, "Skeleton_Mage": 0.6,
	"Necromancer": 0.5, "Skeleton_Golem": 0.95,
	"imp": 0.17, "zombie": 0.21, "rotting_zombie": 0.23, "wraith": 0.22, "grave_maw": 0.3, "archfiend": 0.28}
const LARGE := ["Skeleton_Golem"]  # on the large rig (anims_large.res)
## The moves of each rig: walk, run (fast ones), idle, attack (touch), shoot
## (its bolts), cast (rings, puddles, bursts, lasers), summon, death.
const MOVES := {
	"medium": {"walk": "Walking_A", "run": "Running_A", "idle": "Idle_A", "attack": "Melee_1H_Attack_Chop",
		"shoot": "Ranged_1H_Shoot", "cast": "Ranged_Magic_Shoot", "summon": "Ranged_Magic_Summon",
		"death": "Death_A", "hit": "Hit_A"},
	"large": {"walk": "Walking_A", "run": "Running_A", "idle": "Idle_A", "attack": "Melee_2H_Attack",
		"shoot": "Melee_Unarmed_Punch", "cast": "Melee_2H_Slam", "summon": "Melee_2H_Slam",
		"death": "Death_A", "hit": "Hit_A"},
	# Argile's rigs, their clips baked in each GLB (tools/argile.py animate)
	"humanoid": {"walk": "kk_walk_b", "run": "kk_run_a", "idle": "cls_claws_idle", "attack": "cls_claws_combo1",
		"shoot": "cls_spell_cast", "cast": "cls_spell_slam", "summon": "kk_spell_raise",
		"death": "kk_death_a", "hit": "cls_hit_light"},
	"snake": {"walk": "snake_slither", "run": "snake_run", "idle": "snake_idle", "attack": "snake_attack",
		"shoot": "snake_cast", "cast": "snake_cast", "summon": "snake_alert", "death": "snake_death", "hit": "snake_hit"},
	"none": {"walk": "walk", "idle": "idle", "attack": "attack", "shoot": "attack", "cast": "cast", "summon": "cast",
		"death": "death", "hit": "hit"},  # an unrigged body (_body_moves)
	"floater": {"walk": "floater_float", "run": "floater_run", "idle": "floater_idle", "attack": "floater_attack",
		"shoot": "floater_cast", "cast": "floater_cast", "summon": "floater_cast", "death": "floater_death", "hit": "floater_hit"},
}
const BONES := {"walk": "Skeletons_Walking", "idle": "Skeletons_Idle", "death": "Skeletons_Death"}  # the skeletons' own
const WING_BEAT := 5.0  # rad/s of a wing flap
const WING_ARC := 0.45  # rad a wing swings
const WING_AXIS := Vector3(0, 0, 1)  # the model's forward: the wings swing up and down about it
const RUN_FROM := 125.0  # px/s: faster ones run
const STRIDE := 2.4  # m/s a walk cycle covers at scale 1 (calibration knob: feet not sliding)
const STRIDE_RUN := 4.5
const PURPLE := Color(0, 0, 0, 0)
const CROWD := 80  # bodies from which they animate every other frame (every third from twice as many)
const STATUS_FX := ["freeze", "stun", "burn", "poison"]  # statuses shown by an effect (MonsterFx.aura)
## look -> how it looks:
##   model (assets/models/kaykit/<model>.glb), or argile (ARGILE<argile>.glb,
##   rigged as its rig: a MOVES key, with its own clips), hide (its parts left out),
##   right/left (weapons, assets/models/kaykit/weapons/Skeleton_<w>.gltf),
##   tex (another atlas), tint (its bones or skin), robe (its purple cloth
##   recolored), eyes (their glow), glow (emission), size (x its footprint),
##   fx (MonsterFx effects on it), bones (the skeletons' own moves), moves (its
##   own move names), float (m above the ground), sway (an unrigged body's
##   undulation, monster.gdshader).
const LOOKS := {
	"skeleton": {"model": "Skeleton_Minion", "right": "Blade", "bones": true},
	"imp": {"argile": "imp", "rig": "medium", "eyes": Color(1.0, 0.8, 0.1)},
	"hell_imp": {"argile": "imp", "rig": "medium", "tint": Color(1.2, 0.75, 0.45), "glow": Color(0.3, 0.07, 0.0), "fx": ["fire"]},
	"archer": {"model": "Skeleton_Rogue", "right": "Crossbow"},
	"marksman": {"model": "Skeleton_Rogue", "right": "Crossbow", "left": "Quiver", "tex": "skeleton_texture_B.png"},
	"zombie": {"argile": "zombie", "rig": "medium", "tint": Color(1.45, 1.75, 1.3), "moves": {"walk": "Walking_C"}},
	"rotting_zombie": {"argile": "rotting_zombie", "rig": "medium", "tint": Color(1.5, 1.6, 1.1), "fx": ["drip"], "moves": {"walk": "Walking_C"}},
	"skeletal_warrior": {"model": "Skeleton_Warrior", "hide": ["Helmet"], "right": "Axe", "bones": true},
	"skeletal_warrior_helmet": {"model": "Skeleton_Warrior", "right": "Axe", "bones": true},
	"skeletal_knight": {"model": "Skeleton_Warrior", "right": "Blade", "left": "Shield_Large_A", "tex": "skeleton_texture_B.png", "tint": Color(0.8, 0.88, 1.0)},
	"skeletal_knight_gauntlets": {"model": "Skeleton_Warrior", "right": "Mace_Large", "left": "Shield_Large_A", "tex": "skeleton_texture_B.png", "tint": Color(0.8, 0.88, 1.0), "eyes": Color(1.0, 0.3, 0.2)},
	"wraith": {"argile": "wraith", "rig": "none", "fx": ["ghost"], "float": 0.35, "sway": 0.06},
	"poison_mage": {"model": "Skeleton_Mage", "right": "Staff", "robe": Color(0.3, 0.75, 0.15), "eyes": Color(0.5, 1.0, 0.2), "fx": ["poison_aura"]},
	"poison_mage_shield": {"model": "Skeleton_Mage", "right": "Staff", "robe": Color(0.3, 0.75, 0.15), "eyes": Color(0.5, 1.0, 0.2), "fx": ["poison_aura", "shield"]},
	"frost_mage": {"model": "Skeleton_Mage", "right": "Staff", "robe": Color(0.35, 0.7, 1.0), "eyes": Color(0.5, 0.9, 1.0), "fx": ["frost_aura"]},
	"frost_mage_shield": {"model": "Skeleton_Mage", "right": "Staff", "robe": Color(0.35, 0.7, 1.0), "eyes": Color(0.5, 0.9, 1.0), "fx": ["frost_aura", "shield"]},
	"fire_mage": {"model": "Skeleton_Mage", "right": "Staff", "robe": Color(0.9, 0.25, 0.08), "eyes": Color(1.0, 0.55, 0.1), "fx": ["fire_aura"]},
	"fire_mage_shield": {"model": "Skeleton_Mage", "right": "Staff", "robe": Color(0.9, 0.25, 0.08), "eyes": Color(1.0, 0.55, 0.1), "fx": ["fire_aura", "shield"]},
	"lightning_mage": {"model": "Skeleton_Mage", "right": "Staff", "robe": Color(0.95, 0.85, 0.3), "eyes": Color(0.8, 0.9, 1.0), "fx": ["spark_aura"]},
	"lightning_mage_shield": {"model": "Skeleton_Mage", "right": "Staff", "robe": Color(0.95, 0.85, 0.3), "eyes": Color(0.8, 0.9, 1.0), "fx": ["spark_aura", "shield"]},
	"putrid_archer": {"model": "Skeleton_Rogue", "right": "Crossbow", "tint": Color(0.7, 0.95, 0.5), "robe": Color(0.35, 0.5, 0.1), "eyes": Color(0.5, 1.0, 0.2), "fx": ["drip"]},
	"burning_skeleton": {"model": "Skeleton_Minion", "right": "Blade", "tint": Color(0.55, 0.42, 0.36), "eyes": Color(1.0, 0.5, 0.1), "glow": Color(0.25, 0.06, 0.0), "fx": ["fire"], "bones": true},
	"burning_archer": {"model": "Skeleton_Rogue", "right": "Crossbow", "tint": Color(0.55, 0.42, 0.36), "robe": Color(0.5, 0.15, 0.05), "eyes": Color(1.0, 0.5, 0.1), "glow": Color(0.25, 0.06, 0.0), "fx": ["fire"]},
	# bosses
	"boss": {"model": "Necromancer", "right": "Staff", "robe": Color(0.45, 0.2, 0.75), "eyes": Color(0.7, 0.4, 1.0), "fx": ["lich_aura"], "size": 0.6},
	"bone_herald": {"model": "Skeleton_Golem", "right": "Golem_Axe_Large", "tint": Color(1.1, 1.05, 0.95), "eyes": Color(0.4, 1.0, 0.3), "fx": ["bone_aura"], "size": 0.75},
	"pyre_lord": {"model": "Skeleton_Golem", "right": "Mace_Large", "tint": Color(0.5, 0.38, 0.32), "eyes": Color(1.0, 0.5, 0.1), "glow": Color(0.3, 0.07, 0.0), "fx": ["fire", "fire_aura"], "size": 0.75},
	"blight_eye": {"eye": true, "fx": ["poison_aura"]},
	"grave_maw": {"argile": "grave_maw", "rig": "none", "tint": Color(0.85, 0.82, 0.8), "fx": ["shadow_aura"], "sway": 0.12, "size": 0.8},
	"archfiend": {"argile": "archfiend", "rig": "medium", "tint": Color(0.9, 0.7, 0.7), "glow": Color(0.12, 0.02, 0.0), "fx": ["fire", "fire_aura"]},
}

static var _templates := {}  # look -> Node3D, built once
static var alive := 0  # bodies in the tree
static var _libs := {}  # rig -> AnimationLibrary

var look := "skeleton"
var spec := {}
var radius := 12.0
var body: Node3D  # the duplicated template: Rig/Skeleton3D, the mesh, AnimationPlayer
var anim: AnimationPlayer
var mesh: MeshInstance3D
var move := ""  # the move playing (a MOVES key)
var age := 0.0
var hit := 0.0  # s of hit flash left
var effects := {}  # status or fx name -> its node
var _pending := 0.0  # s of animation not advanced yet (off screen)
var _last_hp := -1.0  # at the last frame: a drop flashes it
var _scale := 1.0  # scale_for its look and radius
var _tint := Color(0, 0, 0, 0)  # the flash shader parameter set
var _statused := false  # had statuses last frame
var _wings := []  # [bone, its rest rotation, its flap axis] of its wings (tools/rig_monster.py extra bones): they flap


## A body for `look`, sized to hit radius `r` (px).
static func make(look_name: String, r: float) -> Monster3D:
	var m := Monster3D.new()
	m.look = look_name if LOOKS.has(look_name) else "skeleton"
	m.radius = r
	return m


func _ready() -> void:
	spec = LOOKS[look]
	body = _template(look).duplicate()
	add_child(body)
	anim = body.get_node_or_null("AnimationPlayer")
	mesh = body.find_child("Body", true, false)  # its skinned mesh, or the Blight Eye's ball
	_scale = scale_for(look, radius)
	body.scale = Vector3.ONE * _scale
	alive += 1
	var skel := body.get_node_or_null("Rig/Skeleton3D") as Skeleton3D
	for side in ["l", "r"]:
		var b := skel.find_bone("wing." + side) if skel else -1
		if b >= 0:
			var axis := skel.get_bone_global_rest(b).basis.inverse() * WING_AXIS  # in the bone's frame
			_wings.append([b, skel.get_bone_rest(b).basis.get_rotation_quaternion(), axis.normalized() * (1.0 if side == "l" else -1.0)])
	if anim:
		anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		play("idle")
	for fx in spec.get("fx", []):
		effects[fx] = MonsterFx.aura(fx, self)


func _exit_tree() -> void:
	alive -= 1


## Model scale for `look` covering a hit circle of `r` px.
static func scale_for(look_name: String, r: float) -> float:
	var s: Dictionary = LOOKS.get(look_name, {})
	if s.get("eye", false):
		return r * View.PX
	return r * View.PX / FOOT.get(s.get("argile", s.get("model", "")), 0.42) * s.get("size", 1.0)


## The animation a move plays for `look` ("" when it has none).
static func move_anim(look_name: String, m: String) -> String:
	var s: Dictionary = LOOKS.get(look_name, {})
	if s.get("eye", false):
		return ""
	if s.get("moves", {}).has(m):
		return s.moves[m]
	if s.get("bones", false) and BONES.has(m):
		return BONES[m]
	return MOVES[rig_of(s)].get(m, "")


## The MOVES key of a look's rig.
static func rig_of(s: Dictionary) -> String:
	if s.has("argile"):
		return s.get("rig", "humanoid")
	return "large" if s.model in LARGE else "medium"


## Its height in m once scaled (for effects over its head).
func height() -> float:
	if not body:
		return 1.0
	return (1.0 if spec.get("eye", false) or not mesh else mesh.get_aabb().end.y) * body.scale.y


## Plays move `m` (MOVES); `time`: s it lasts (sped up to fit), 0: its own pace.
func play(m: String, time := 0.0, speed := 1.0) -> void:
	var a := move_anim(look, m)
	if not anim or a == "" or not anim.has_animation(a):
		return
	move = m
	var len := anim.get_animation(a).length
	anim.play(a, BLEND, clampf(len / time, 0.6, 3.0) if time > 0.0 else speed)


## Follows enemy `e` (enemy.gd) on the 2D plane: where it is, its heading,
## its moves and statuses.
func follow(e: Node2D, delta: float) -> void:
	age += delta
	var lift: float = spec.get("float", 0.0)
	position = View.at(e.position, lift + (sin(age * 3.0) * 0.1 if lift > 0.0 else 0.0))
	rotation.y = View.yaw(e._angle) + PI  # the models face +z
	if age < RISE:  # climbs out of the ground
		position.y -= (1.0 - ease(age / RISE, 0.4)) * height()
	var rate := 1.0  # of its animation: frozen and stunned ones stop, slowed ones drag
	if e.statuses.has("freeze") or e.statuses.has("stun"):
		rate = 0.0
	elif e.statuses.has("slow"):
		rate = 0.5
	var pace := 1.0
	if e._act_time > 0.0 and e._act != "":
		var m := act_move(look, e._act)
		if move != m:
			play(m, e._act_len)
	elif e._moving:
		var run: bool = e.speed >= RUN_FROM and move_anim(look, "run") != ""
		pace = e.speed * View.PX / ((STRIDE_RUN if run else STRIDE) * body.scale.x)
		if move != ("run" if run else "walk"):
			play("run" if run else "walk")
	elif move != "idle" or (anim and not anim.is_playing()):
		play("idle")
	if anim and move in ["idle", "walk", "run"]:
		anim.speed_scale = clampf(pace, 0.5, 2.5)
	hurt_flash(e.hp, delta)
	statuses(e.statuses)
	advance(delta * rate)


## The move (MOVES) of `look` for an enemy act (enemy.gd SPELL_ANIM, _play).
static func act_move(look_name: String, act: String) -> String:
	match act:
		"attack":
			return "shoot" if LOOKS.get(look_name, {}).get("right", "") in ["Crossbow", "Staff"] else "attack"
		"summon":
			return "summon"
		"vanish":
			return "cast"
	return "attack"


## White flash and a jolt when its hp drops.
func hurt_flash(hp: float, delta: float) -> void:
	if _last_hp >= 0.0 and hp < _last_hp - 0.5:
		hit = FLASH
	_last_hp = hp
	if hit > -delta and body:  # until it settles back
		hit -= delta
		body.scale = Vector3.ONE * _scale * (1.0 + 0.12 * maxf(hit, 0.0) / FLASH)


## Its status looks: an ice shell, stars, flames, poison bubbles, a tint.
func statuses(st: Dictionary) -> void:
	var tint := Color(0, 0, 0, 0)
	if st.has("freeze"): tint = Color(0.55, 0.85, 1.0, 0.55)
	elif st.has("stun"): tint = Color(1.0, 0.95, 0.5, 0.25)
	elif st.has("burn"): tint = Color(1.0, 0.45, 0.1, 0.35)
	elif st.has("poison"): tint = Color(0.45, 1.0, 0.2, 0.4)
	elif st.has("slow"): tint = Color(0.6, 0.85, 1.0, 0.3)
	if hit > 0.0:
		tint = Color(1, 1, 1, 0.85)
	if mesh and tint != _tint:
		mesh.set_instance_shader_parameter("flash", tint)
		_tint = tint
	if st.is_empty() and not _statused:
		return
	_statused = not st.is_empty()
	for s in STATUS_FX:
		var on := st.has(s)
		var key: String = "status_" + s
		if on and not effects.has(key):
			effects[key] = MonsterFx.aura(key, self)
		elif not on and effects.has(key):
			MonsterFx.stop(effects[key])
			effects.erase(key)


## Advances its animation by `dt` (scaled by its pace), on screen only: off it,
## the time waits (a little of it) for when it shows up again.
func advance(dt: float) -> void:
	if not anim:
		return
	_pending = minf(_pending + dt, 0.25)
	if (Engine.get_process_frames() + get_instance_id()) % mini(1 + alive / CROWD, 3):
		return  # a crowd moves at half, a third of the frame rate
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam and not cam.is_position_in_frustum(global_position):
		return
	anim.advance(_pending)
	_pending = 0.0
	if _wings:
		var skel: Skeleton3D = body.get_node("Rig/Skeleton3D")
		var a := sin(age * WING_BEAT) * WING_ARC
		for w in _wings:
			skel.set_bone_pose_rotation(w[0], w[1] * Quaternion(w[2], a))


## Burned away from the feet up (0..1), for its death.
func set_dissolve(k: float) -> void:
	if mesh:
		mesh.set_instance_shader_parameter("dissolve", k)


# --- templates ----------------------------------------------------------------

## The body of `look`, built once: the model's parts (but its hidden ones) and
## weapons merged into one skinned mesh ("Rig/Skeleton3D/Body"), an
## AnimationPlayer with its rig's moves.
static func _template(look_name: String) -> Node3D:
	if _templates.has(look_name):
		return _templates[look_name]
	var s: Dictionary = LOOKS[look_name]
	var root := Node3D.new()
	if s.get("eye", false):
		root.add_child(MonsterFx.eye())
		_templates[look_name] = root
		return root
	if s.has("argile"):
		return _argile_template(look_name, s, root)
	var scene: Node3D = load(DIR + s.model + ".glb").instantiate()
	var skel: Skeleton3D = scene.find_children("*", "Skeleton3D", true, false)[0]
	var rig := Node3D.new()
	rig.name = "Rig"
	root.add_child(rig)
	skel.owner = null
	skel.get_parent().remove_child(skel)
	rig.add_child(skel)
	var skin: Skin
	var rigid := {}  # bone-attached meshes (hats, hoods, capes): bone -> [MeshInstance3D]
	var parts := []  # [mesh, transform in its bone's space, bone] (-1: skinned)
	for n in skel.get_children():
		if n is BoneAttachment3D:
			rigid[n.bone_name] = n.get_children()
		elif n is MeshInstance3D:
			skin = n.skin
			parts.append([n.mesh, Transform3D.IDENTITY, -1, n.name])
	for bone in rigid:
		for mi in rigid[bone]:
			parts.append([mi.mesh, mi.transform, bone, mi.name])
	for side in ["right", "left"]:
		if s.has(side):
			var w: Node = load(DIR + "weapons/Skeleton_%s.gltf" % s[side]).instantiate()
			for wm in w.find_children("*", "MeshInstance3D", true, false):
				parts.append([wm.mesh, wm.transform, "handslot." + side.left(1), wm.name])
			w.free()
	parts = parts.filter(func(p): return not s.get("hide", []).any(func(h): return String(p[3]).ends_with("_" + h)))
	var m := MeshInstance3D.new()
	m.name = "Body"
	m.mesh = _merge(parts, skel, skin, s, load(DIR + s.get("tex", "weapons/skeleton_texture_A.png")))
	m.skin = skin
	m.skeleton = NodePath("..")
	for n in skel.get_children():
		skel.remove_child(n)
		n.free()
	skel.add_child(m)
	scene.free()
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	var rig_name := rig_of(s)
	if not _libs.has(rig_name):
		_libs[rig_name] = load(DIR + "anims_%s.res" % rig_name)
	player.add_animation_library("", _libs[rig_name])
	root.add_child(player)
	for n in root.find_children("*", "", true, false):
		n.owner = root  # duplicate() copies owned nodes
	_templates[look_name] = root
	return root


## The body of an Argile look: its GLB's meshes merged into one ("Rig/Body",
## "Rig/Skeleton3D/Body" when skinned), its moves in an AnimationPlayer: its
## own clips, their tracks renamed to "Rig/Skeleton3D:<bone>" (as the KayKit
## libraries), or for an unrigged one (rig "none") moves of its whole body.
static func _argile_template(look_name: String, s: Dictionary, root: Node3D) -> Node3D:
	var scene: Node3D = load(ARGILE + s.argile + ".glb").instantiate()
	var skels := scene.find_children("*", "Skeleton3D", true, false)
	var skel: Skeleton3D = skels[0] if skels else null
	var parts := []
	var skin: Skin
	var tex: Texture2D
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		skin = mi.skin
		var xf := Transform3D.IDENTITY
		if not skel:  # the forge centers a model on the origin: on its feet, centered
			var box: AABB = mi.transform * mi.mesh.get_aabb()
			xf = Transform3D(Basis(), -Vector3(box.get_center().x, box.position.y, box.get_center().z)) * mi.transform
		parts.append([mi.mesh, xf, -1 if skel else -2, mi.name])
		var mat := mi.get_active_material(0) as BaseMaterial3D
		if mat and mat.albedo_texture:
			tex = mat.albedo_texture
	var rig := Node3D.new()
	rig.name = "Rig"
	root.add_child(rig)
	var lib: AnimationLibrary
	var holder: Node3D = rig
	var players := scene.find_children("*", "AnimationPlayer", true, false)
	if skel and not players:  # rigged on a KayKit skeleton (tools/rig_monster.py): its library, refitted
		lib = _refit(rig_of(s), skel)
	if skel:
		skel.owner = null
		skel.get_parent().remove_child(skel)
		skel.name = "Skeleton3D"
		rig.add_child(skel)
		for n in skel.get_children():
			skel.remove_child(n)
			n.free()
		holder = skel
	if skel and players:
		lib = AnimationLibrary.new()
		var player: AnimationPlayer = players[0]
		var loops := ["walk", "run", "idle"].map(func(k): return MOVES[rig_of(s)][k])
		for a_name in player.get_animation_list():
			var a: Animation = player.get_animation(a_name).duplicate(true)
			for t in range(a.get_track_count() - 1, -1, -1):
				var path := String(a.track_get_path(t))
				if not ":" in path:
					a.remove_track(t)
					continue
				a.track_set_path(t, NodePath("Rig/Skeleton3D:" + path.get_slice(":", 1)))
			a.loop_mode = Animation.LOOP_LINEAR if a_name in loops else Animation.LOOP_NONE
			lib.add_animation(a_name, a)
	elif not skel:
		if not _libs.has("none"):
			_libs["none"] = _body_moves()
		lib = _libs["none"]
	var m := MeshInstance3D.new()
	m.name = "Body"
	m.mesh = _merge(parts, skel, skin, s, tex)
	if skel:
		m.skin = skin
		m.skeleton = NodePath("..")
	holder.add_child(m)
	scene.free()
	var p := AnimationPlayer.new()
	p.name = "AnimationPlayer"
	p.add_animation_library("", lib)
	root.add_child(p)
	for n in root.find_children("*", "", true, false):
		n.owner = root
	_templates[look_name] = root
	return root


## The KayKit library of `rig_name` for a skeleton refitted to another body
## (tools/rig_monster.py): only rotations drive it, but the hips' height (its
## bob scaled to its size); the other bones keep their own lengths.
static func _refit(rig_name: String, skel: Skeleton3D) -> AnimationLibrary:
	if not _libs.has(rig_name):
		_libs[rig_name] = load(DIR + "anims_%s.res" % rig_name)
	var hips := skel.get_bone_rest(skel.find_bone("hips")).origin
	var k := hips.length() / KK_HIPS.length()
	var lib := AnimationLibrary.new()
	for a_name in _libs[rig_name].get_animation_list():
		var a: Animation = _libs[rig_name].get_animation(a_name).duplicate(true)
		for t in range(a.get_track_count() - 1, -1, -1):
			var type := a.track_get_type(t)
			if type == Animation.TYPE_SCALE_3D or type == Animation.TYPE_POSITION_3D and not String(a.track_get_path(t)).ends_with(":hips"):
				a.remove_track(t)
			elif type == Animation.TYPE_POSITION_3D:
				for i in a.track_get_key_count(t):
					a.track_set_key_value(t, i, hips + (a.track_get_key_value(t, i) - KK_HIPS) * k)
		lib.add_animation(a_name, a)
	return lib


## Moves of an unrigged body (MOVES "none"), keyed on its "Rig" node: it
## sways, lunges, rears up, recoils, sinks into the ground. The mesh's own
## undulation is the shader's (sway).
static func _body_moves() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	# name: [length, loops, {property: [[time, value]...]}]
	var moves := {
		"idle": [2.4, true, {"rotation": [[0.0, Vector3.ZERO], [1.2, Vector3(0.04, 0, 0.05)], [2.4, Vector3.ZERO]],
			"scale": [[0.0, Vector3.ONE], [1.2, Vector3(0.97, 1.05, 0.97)], [2.4, Vector3.ONE]]}],
		"walk": [1.2, true, {"rotation": [[0.0, Vector3(0.12, 0, -0.08)], [0.6, Vector3(0.12, 0, 0.08)], [1.2, Vector3(0.12, 0, -0.08)]],
			"position": [[0.0, Vector3.ZERO], [0.3, Vector3(0, 0.06, 0)], [0.6, Vector3.ZERO], [0.9, Vector3(0, 0.06, 0)], [1.2, Vector3.ZERO]]}],
		"attack": [0.8, false, {"rotation": [[0.0, Vector3.ZERO], [0.3, Vector3(-0.25, 0, 0)], [0.45, Vector3(0.7, 0, 0)], [0.8, Vector3.ZERO]],
			"scale": [[0.0, Vector3.ONE], [0.3, Vector3(0.9, 1.15, 0.9)], [0.45, Vector3(1.15, 0.95, 1.15)], [0.8, Vector3.ONE]]}],
		"cast": [1.2, false, {"rotation": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.3, 0, 0)], [0.8, Vector3(-0.3, 0, 0)], [1.2, Vector3.ZERO]],
			"scale": [[0.0, Vector3.ONE], [0.4, Vector3(0.85, 1.3, 0.85)], [0.6, Vector3(1.0, 1.2, 1.0)], [0.8, Vector3(0.85, 1.3, 0.85)], [1.2, Vector3.ONE]]}],
		"hit": [0.4, false, {"rotation": [[0.0, Vector3.ZERO], [0.1, Vector3(-0.25, 0, 0)], [0.4, Vector3.ZERO]],
			"scale": [[0.0, Vector3.ONE], [0.1, Vector3(1.1, 0.9, 1.1)], [0.4, Vector3.ONE]]}],
		"death": [1.6, false, {"rotation": [[0.0, Vector3.ZERO], [0.3, Vector3(-0.3, 0, 0.2)], [1.6, Vector3(0.6, 0, 0.4)]],
			"position": [[0.0, Vector3.ZERO], [0.3, Vector3(0, 0.1, 0)], [1.6, Vector3(0, -0.9, 0)]]}],
	}
	for name in moves:
		var a := Animation.new()
		a.length = moves[name][0]
		a.loop_mode = Animation.LOOP_LINEAR if moves[name][1] else Animation.LOOP_NONE
		for prop in moves[name][2]:
			var t := a.add_track(Animation.TYPE_VALUE)
			a.track_set_path(t, NodePath("Rig:" + prop))
			a.track_set_interpolation_type(t, Animation.INTERPOLATION_CUBIC)
			for key in moves[name][2][prop]:
				a.track_insert_key(t, key[0], key[1])
		lib.add_animation(name, a)
	return lib


## One mesh of the model's `parts` ([mesh, transform, bone name or -1 when
## skinned]: bone-attached ones bound wholly to their bone), on two surfaces:
## the atlas (monster.gdshader), the glowing eyes.
static func _merge(parts: Array, skel: Skeleton3D, skin: Skin, s: Dictionary, tex: Texture2D) -> ArrayMesh:
	var body := _Arrays.new()
	var eyes := _Arrays.new()
	for p in parts:
		var mesh: Mesh = p[0]
		var bind: int = -1 if p[2] is String else p[2]  # -1 skinned, -2 unrigged
		var xf: Transform3D = p[1]
		if p[2] is String:
			for b in skin.get_bind_count():
				if skin.get_bind_name(b) == p[2] or skin.get_bind_bone(b) == skel.find_bone(p[2]):
					bind = b
			xf = skin.get_bind_pose(bind).affine_inverse() * xf  # the bone's rest, in the mesh's space
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i)
			var glow := mat != null and mat.resource_name == "Glow"
			(eyes if glow else body).add(mesh.surface_get_arrays(i), xf, bind)
	var out := ArrayMesh.new()
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("tex", tex)
	mat.set_shader_parameter("tint", s.get("tint", Color.WHITE))
	mat.set_shader_parameter("robe", s.robe if s.has("robe") else PURPLE)
	mat.set_shader_parameter("glow", s.get("glow", Color.BLACK))
	mat.set_shader_parameter("sway", s.get("sway", 0.0))
	if s.has("argile"):  # painted, darker than the KayKit atlas: livelier, a moonlit edge
		mat.set_shader_parameter("sat", POP_SAT)
		mat.set_shader_parameter("edge_glow", POP_EDGE)
	if "ghost" in s.get("fx", []):
		mat = MonsterFx.ghost_material(tex)
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, body.arrays())
	mat.set_shader_parameter("top", out.get_aabb().end.y)  # the dissolve sweeps its height
	out.surface_set_material(0, mat)
	if eyes.verts.size() > 0:
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, eyes.arrays())
		out.surface_set_material(1, View.glow(s.get("eyes", Color(0.35, 0.95, 1.0)), 3.0, 1.0, false))
	return out


## Mesh arrays being merged: positions, normals, UVs, 4 bones and weights a
## vertex, indices.
class _Arrays:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var index := PackedInt32Array()

	## Appends surface arrays `a` moved by `xf`; `bone` >= 0: all of it on that
	## bone (a weapon), else its own skinning.
	func add(a: Array, xf: Transform3D, bone: int) -> void:
		var off := verts.size()
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		for i in v.size():
			verts.append(xf * v[i])
			normals.append((xf.basis * n[i]).normalized())
		uvs.append_array(a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] else PackedVector2Array(range(v.size()).map(func(_i): return Vector2.ZERO)))
		if bone == -2:
			pass  # unrigged
		elif bone >= 0:
			for i in v.size():
				bones.append_array([bone, 0, 0, 0])
				weights.append_array([1.0, 0.0, 0.0, 0.0])
		else:
			var b = a[Mesh.ARRAY_BONES]
			var w = a[Mesh.ARRAY_WEIGHTS]
			var per: int = b.size() / v.size()
			for i in v.size():
				for k in 4:
					bones.append(b[i * per + k])
					weights.append(w[i * per + k])
		var idx = a[Mesh.ARRAY_INDEX]
		if idx:
			for i in idx:
				index.append(off + i)
		else:
			for i in v.size():
				index.append(off + i)

	func arrays() -> Array:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_TEX_UV] = uvs
		if bones.size() > 0:
			a[Mesh.ARRAY_BONES] = bones
			a[Mesh.ARRAY_WEIGHTS] = weights
		a[Mesh.ARRAY_INDEX] = index
		return a
