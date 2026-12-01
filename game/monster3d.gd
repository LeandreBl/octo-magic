class_name Monster3D
extends Node3D
## A monster's 3D body: a KayKit model (assets/models/kaykit, CC0), rigged and
## animated, with its weapons, colors and effects by look (Run.ENEMIES "look":
## its kind, or kind_variant). Each look is built once (template): its parts
## and weapons merged into one skinned mesh, its materials shared. A boss's
## body (the Horde's, BossDeath's) duplicates it: its AnimationPlayer is
## advanced by hand, only while on screen. The others are instances of their
## look's MonsterCrowd (one MultiMesh, skinned on the GPU), posed by the Horde
## (or a Corpse) with the statics here: their moves, lean, tint and effects.

const RunState := preload("res://game/run.gd")
const SHADER := preload("res://game/monster.gdshader")
const DIR := "res://assets/models/kaykit/"
const ARGILE := "res://assets/models/argile/monsters/"  # the owner's Argile Forge: rigged and animated GLBs
const KK_HIPS := Vector3(0, 0.405663, 0)  # the KayKit medium skeleton's hips above its root (rest)
const POP_SAT := 1.35  # saturation of the Argile models' paint (they read dull from above at night)
const BLEND := 0.15  # s of blending between two moves
const RISE := 0.5  # s: a new monster climbs out of the ground
const FLASH := 0.12  # s of white when hit
const RECOIL := 0.28  # m a hit throws the body back (look only: Horde.knock moves it)
const LEAN := 1.1  # rad it leans back, per m of recoil
const SQUASH := 0.2  # of its size a hit squashes it (wider, lower)
const HEAD := 0.75  # the KayKit skeletons' heads (and helmets, hoods), x their own size
## Meters of footprint radius of each model at scale 1: a monster is scaled so
## that its body covers its hit circle (radius, in px).
const FOOT := {"Skeleton_Minion": 0.5, "Skeleton_Warrior": 0.55, "Skeleton_Rogue": 0.5, "Skeleton_Mage": 0.6,
	"imp": 0.26, "zombie": 0.21, "rotting_zombie": 0.23, "wraith": 0.22, "grave_maw": 0.3, "archfiend": 0.28,
	"bone_herald": 0.3, "pyre_lord": 0.3, "lich": 0.3}
## The moves of each rig: walk, run (fast ones), idle, attack (touch), shoot
## (its bolts), cast (rings, puddles, bursts, lasers), summon, death.
const MOVES := {
	"medium": {"walk": "Walking_A", "run": "Running_A", "idle": "Idle_A", "attack": "Melee_1H_Attack_Chop",
		"shoot": "Ranged_1H_Shoot", "cast": "Ranged_Magic_Shoot", "summon": "Ranged_Magic_Summon",
		"death": "Death_A", "hit": "Hit_A"},
	"none": {"walk": "walk", "idle": "idle", "attack": "attack", "shoot": "attack", "cast": "cast", "summon": "cast",
		"death": "death", "hit": "hit"},  # an unrigged Argile body (_body_moves)
}
const BONES := {"walk": "Skeletons_Walking", "idle": "Skeletons_Idle", "death": "Skeletons_Death"}  # the skeletons' own
const WING_BEAT := 5.0  # rad/s of a wing flap
const WING_ARC := 0.45  # rad a wing swings
const WING_AXIS := Vector3(0, 0, 1)  # the model's forward: the wings swing up and down about it
const RUN_FROM := 125.0  # px/s: faster ones run
const STRIDE := 2.4  # m/s a walk cycle covers at scale 1 (calibration knob: feet not sliding)
const STRIDE_RUN := 4.5
const PURPLE := Color(0, 0, 0, 0)
const EMBER := Color(1.0, 0.38, 0.14)  # the burning skeletons' bones: glowing coals
const EMBER_GLOW := Color(0.5, 0.1, 0.0)  # their emission: they burn in the dark
const FIRE_LIGHT := Color(1.0, 0.45, 0.12)  # the light they cast around them, like a lamp
const STATUS_FX := ["freeze", "stun", "burn", "poison"]  # statuses shown by an effect (MonsterFx.aura)
const BURN := 1  # status bits (Horde.STATUSES)
const POISON := 2
const SLOW := 4
const FREEZE := 8
const STUN := 16
## look -> how it looks:
##   model (assets/models/kaykit/<model>.glb), or argile (ARGILE<argile>.glb,
##   on the KayKit medium skeleton, or rig "none": unrigged), hide (its parts left out),
##   right/left (weapons, assets/models/kaykit/weapons/Skeleton_<w>.gltf),
##   tex (another atlas), tint (its bones or skin), robe (its purple cloth
##   recolored), eyes (their glow), glow (emission), size (x its footprint),
##   fx (MonsterFx effects on it), light (a light it casts, MonsterFx.torch), bones (the skeletons' own moves), moves (its
##   own move names), float (m above the ground), sway (an unrigged body's
##   undulation, monster.gdshader).
const LOOKS := {
	"skeleton": {"model": "Skeleton_Minion", "right": "Blade", "bones": true},
	"imp": {"argile": "imp", "rig": "medium", "eyes": Color(1.0, 0.8, 0.1)},
	"hell_imp": {"argile": "imp", "rig": "medium", "tint": Color(1.2, 0.75, 0.45), "glow": Color(0.3, 0.07, 0.0), "fx": ["fire"]},
	"archer": {"model": "Skeleton_Rogue", "right": "Crossbow"},
	"marksman": {"model": "Skeleton_Rogue", "right": "Crossbow", "left": "Quiver", "tex": "skeleton_texture_B.png"},
	"zombie": {"argile": "zombie", "rig": "medium", "tint": Color(1.45, 1.75, 1.3), "moves": {"walk": "Walking_C", "death": "Skeletons_Death"}},
	"rotting_zombie": {"argile": "rotting_zombie", "rig": "medium", "tint": Color(1.5, 1.6, 1.1), "fx": ["drip"], "moves": {"walk": "Walking_C", "death": "Skeletons_Death"}},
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
	"burning_skeleton": {"model": "Skeleton_Minion", "right": "Blade", "tint": EMBER, "eyes": Color(1.0, 0.75, 0.2), "glow": EMBER_GLOW, "fx": ["blaze"], "light": FIRE_LIGHT, "bones": true},
	"burning_archer": {"model": "Skeleton_Rogue", "right": "Crossbow", "tint": EMBER, "robe": Color(0.85, 0.2, 0.02), "eyes": Color(1.0, 0.75, 0.2), "glow": EMBER_GLOW, "fx": ["blaze"], "light": FIRE_LIGHT},
	# bosses
	"boss": {"argile": "lich", "rig": "medium", "tint": Color(1.35, 1.25, 1.6), "glow": Color(0.06, 0.02, 0.1), "fx": ["lich_aura"]},
	"bone_herald": {"argile": "bone_herald", "rig": "medium", "tint": Color(1.15, 1.1, 1.0), "fx": ["bone_aura"]},
	"pyre_lord": {"argile": "pyre_lord", "rig": "medium", "tint": Color(1.4, 1.1, 0.95), "glow": Color(0.35, 0.09, 0.0), "fx": ["fire", "fire_aura"]},
	"blight_eye": {"eye": true, "fx": ["poison_aura"]},
	"grave_maw": {"argile": "grave_maw", "rig": "none", "tint": Color(0.85, 0.82, 0.8), "fx": ["shadow_aura"], "sway": 0.12, "size": 0.8},
	"archfiend": {"argile": "archfiend", "rig": "medium", "tint": Color(0.9, 0.7, 0.7), "glow": Color(0.12, 0.02, 0.0), "fx": ["fire", "fire_aura"]},
}

static var _templates := {}  # look -> Node3D, built once (freed with the world: View)
static var alive := 0  # bodies in the tree
static var _libs := {}  # rig -> AnimationLibrary

var look := "skeleton"
var spec := {}
var radius := 12.0
var rise := RISE  # s it takes to climb out of the ground (a boss: Staging.RISE)
var body: Node3D  # the duplicated template: Rig/Skeleton3D, the mesh, AnimationPlayer
var anim: AnimationPlayer
var mesh: MeshInstance3D
var move := ""  # the move playing (a MOVES key)
var age := 0.0
var hit := 0.0  # s of hit flash left
var _kick := Vector3.ZERO  # m the body is thrown back by its last hit, easing back (recoil)
var _squash := 0.0  # how hard its last hit squashes it, 0 .. 1
var effects := {}  # status or fx name -> its node
var _pending := 0.0  # s of animation not advanced yet (off screen)
var _last_hp := -1.0  # at the last frame: a drop flashes it
var _scale := 1.0  # scale_for its look and radius
var _tint := Color(0, 0, 0, 0)  # the flash shader parameter set
var _worn := 0  # the statuses its effects show (bits)
var _wings := []  # [bone, its rest rotation, its flap axis] of its wings (tools/rig_monster.py extra bones): they flap


## A body for `look`, sized to hit radius `r` (px).
static func make(look_name: String, r: float) -> Monster3D:
	var m := Monster3D.new()
	m.look = look_name if LOOKS.has(look_name) else "skeleton"
	m.radius = r
	return m


func _ready() -> void:
	spec = LOOKS[look]
	_scale = scale_for(look, radius)
	body = _template(look).duplicate()
	add_child(body)
	anim = body.get_node_or_null("AnimationPlayer")
	mesh = body.find_child("Body", true, false)  # its skinned mesh, or the Blight Eye's ball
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
	dress(effects, self, look, radius * View.PX, height())


func _exit_tree() -> void:
	if body:
		alive -= 1


## Whether a look's bodies are its MonsterCrowd's instances (all but the
## bosses' and the Blight Eye's: a skeleton each, a node).
static func crowded(look_name: String) -> bool:
	return LOOKS.has(look_name) and not LOOKS[look_name].get("eye", false) and not RunState.is_boss(look_name)


## Whether a look wears effects of its own (auras, flames, a light).
static func dressed(look_name: String) -> bool:
	var s: Dictionary = LOOKS.get(look_name, {})
	return not s.get("fx", []).is_empty() or s.has("light")


## A look's own effects (auras, flames, its light) on `holder`, into
## `effects` (fx name -> node); `w` its footprint radius, `h` its height (m).
static func dress(effects: Dictionary, holder: Node3D, look_name: String, w: float, h: float) -> void:
	var s: Dictionary = LOOKS.get(look_name, {})
	for fx in s.get("fx", []):
		effects[fx] = MonsterFx.aura(fx, holder, look_name, w, h)
	if s.has("light") or "fire" in s.get("fx", []):  # whatever burns lights around it
		MonsterFx.torch(holder, s.get("light", FIRE_LIGHT), h)


## Its status effects (an ice shell, stars, flames, poison bubbles) on
## `holder` for statuses `st` (bits), into `effects`.
static func wear(effects: Dictionary, holder: Node3D, look_name: String, w: float, h: float, st: int) -> void:
	for s in STATUS_FX:
		var on := st & (1 << Horde.STATUSES.find(s)) != 0
		var key: String = "status_" + s
		if on and not effects.has(key):
			effects[key] = MonsterFx.aura(key, holder, look_name, w, h)
		elif not on and effects.has(key):
			MonsterFx.stop(effects[key])
			effects.erase(key)


## Its tint for statuses `st` (bits): ice, a daze, flames, poison, frost; white when `hit`.
static func tint(st: int, hit: bool) -> Color:
	if hit:
		return Color(1, 1, 1, 0.85)
	if st & FREEZE: return Color(0.55, 0.85, 1.0, 0.55)
	if st & STUN: return Color(1.0, 0.95, 0.5, 0.25)
	if st & BURN: return Color(1.0, 0.45, 0.1, 0.35)
	if st & POISON: return Color(0.45, 1.0, 0.2, 0.4)
	if st & SLOW: return Color(0.6, 0.85, 1.0, 0.3)
	return Color(0, 0, 0, 0)


## Its animation's rate for statuses `st`: frozen and stunned ones stop, slowed ones drag.
static func rate(st: int) -> float:
	return 0.0 if st & (FREEZE | STUN) else 0.5 if st & SLOW else 1.0


## The move (MOVES) a body of `look` plays: its act (Horde SPELL_ANIM, ""
## when none), else walking (running: `runs`) or idle.
static func want(look_name: String, act: String, moving: bool, runs: bool) -> String:
	if act != "":
		return act_move(look_name, act)
	if moving:
		return "run" if runs else "walk"
	return "idle"


## Whether a body of `look` walking at `speed` px/s runs.
static func runs(look_name: String, speed: float) -> bool:
	return speed >= RUN_FROM and move_anim(look_name, "run") != ""


## A walk's (a run's) pace at `speed` px/s for a body of scale `s`: its feet do not slide.
static func pace(speed: float, run: bool, s: float) -> float:
	return speed * View.PX / ((STRIDE_RUN if run else STRIDE) * s)


## Its basis (scale `s`) leaning away from its hit's throw `kick` (m) and
## squashed by `q` (0 .. 1), turned `yaw`.
static func lean(kick: Vector3, yaw: float, q: float, s: float) -> Basis:
	var local := kick.rotated(Vector3.UP, -yaw)  # the throw, in its turn
	var axis := Vector3.UP.cross(local)
	var tilt := Basis(axis.normalized(), local.length() * LEAN) if axis.length_squared() > 1e-8 else Basis()
	return tilt * Basis.from_scale(Vector3(1.0 + q * SQUASH, 1.0 - q * SQUASH, 1.0 + q * SQUASH) * s)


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
	return s.get("rig", "medium")


## Its height in m once scaled (for effects over its head).
func height() -> float:
	if not body:
		return 1.0
	return (1.0 if spec.get("eye", false) or not mesh else mesh.get_aabb().end.y) * _scale


## Plays move `m` (MOVES); `time`: s it lasts (sped up to fit), 0: its own pace.
func play(m: String, time := 0.0, speed := 1.0) -> void:
	var a := move_anim(look, m)
	if not anim or a == "" or not anim.has_animation(a):
		return
	move = m
	var len := anim.get_animation(a).length
	anim.play(a, BLEND, clampf(len / time, 0.6, 3.0) if time > 0.0 else speed)


## Follows enemy `f` (Horde.Foe) on the 2D plane: where it is, its heading,
## its moves and statuses.
func follow(f: Object, delta: float) -> void:
	age += delta
	var lift: float = spec.get("float", 0.0)
	position = View.at(f.position, lift + (sin(age * 3.0) * 0.1 if lift > 0.0 else 0.0))
	rotation.y = View.yaw(f.angle) + PI  # the models face +z
	if age < rise:  # climbs out of the ground
		position.y -= (1.0 - ease(age / rise, 0.4)) * height()
	var st: int = f.bits()
	var acting: bool = f.act_time > 0.0 and f.act != ""
	var run := runs(look, f.speed)
	var m := want(look, f.act if acting else "", f.moving, run)
	if m != move or m == "idle" and _ended():
		play(m, f.act_len if acting else 0.0)
	if move in ["idle", "walk", "run"] and anim:
		anim.speed_scale = clampf(1.0 if acting or not f.moving else pace(f.speed, run, _scale), 0.5, 2.5)
	hurt_flash(f.hp, delta)
	_kick *= exp(-10.0 * delta)
	position += _kick
	statuses(st)
	advance(delta * rate(st))


## The move (MOVES) of `look` for an enemy act (Horde SPELL_ANIM, _play).
static func act_move(look_name: String, act: String) -> String:
	match act:
		"attack":
			return "shoot" if LOOKS.get(look_name, {}).get("right", "") in ["Crossbow", "Staff"] else "attack"
		"summon":
			return "summon"
		"vanish":
			return "cast"
	return "attack"


## Struck from direction `dir` (2D, toward where it is thrown), `k` 0 .. 1
## how hard: thrown back, leaning away, squashed, flashing.
func recoil(dir: Vector2, k: float) -> void:
	_kick = View.at(dir).normalized() * RECOIL * k
	_squash = k
	hit = FLASH


## White flash and a jolt when its hp drops; the lean and squash of a recoil.
func hurt_flash(hp: float, delta: float) -> void:
	if _last_hp >= 0.0 and hp < _last_hp - 0.5:
		hit = FLASH
		_squash = maxf(_squash, 0.3)
	_last_hp = hp
	if hit > -delta or _kick.length_squared() > 1e-6:  # until it settles back
		hit -= delta
		if body:
			body.basis = lean(_kick, rotation.y, _squash * maxf(hit, 0.0) / FLASH, _scale)


## Its status looks (bits `st`): an ice shell, stars, flames, poison bubbles, a tint.
func statuses(st: int) -> void:
	var t := tint(st, hit > 0.0)
	if t != _tint:
		if mesh:
			mesh.set_instance_shader_parameter("flash", t)
		_tint = t
	if st != _worn:
		wear(effects, self, look, radius * View.PX, height(), st)
		_worn = st


## Advances its animation by `dt` (scaled by its pace), on screen only: off it,
## the time waits (a little of it) for when it shows up again.
func advance(dt: float) -> void:
	if not anim:
		return
	_pending = minf(_pending + dt, 0.25)
	if (Engine.get_process_frames() + get_instance_id()) % mini(1 + alive / Quality.s.crowd, 3):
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


## A move played to its end (not a loop).
func _ended() -> bool:
	return anim and not anim.is_playing()


# --- templates ----------------------------------------------------------------

## The body of `look`, built once: the model's parts (but its hidden ones) and
## weapons merged into one skinned mesh ("Rig/Skeleton3D/Body"), an
## AnimationPlayer with its rig's moves.
## The built looks freed (the world is gone; a new one builds them again).
static func free_templates() -> void:
	for t in _templates.values():
		t.free()
	_templates.clear()
	MonsterCrowd.free_all()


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
	var head := skel.find_bone("head")  # its rest scale: the moves (and MonsterCrowd's bake) keep it
	skel.set_bone_rest(head, skel.get_bone_rest(head).scaled_local(Vector3.ONE * HEAD))
	skel.set_bone_pose_scale(head, Vector3.ONE * HEAD)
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
## "Rig/Skeleton3D/Body" when skinned), its moves in an AnimationPlayer: the
## KayKit library refitted to its skeleton (_refit), or for an unrigged one
## (rig "none") moves of its whole body.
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
	if skel:  # rigged on a KayKit skeleton (tools/rig_monster.py): its library, refitted
		lib = _refit(rig_of(s), skel)
		skel.owner = null
		skel.get_parent().remove_child(skel)
		skel.name = "Skeleton3D"
		rig.add_child(skel)
		for n in skel.get_children():
			skel.remove_child(n)
			n.free()
		holder = skel
	else:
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
	if s.has("argile"):  # painted, darker than the KayKit atlas: livelier (no glow: lit by the scene only)
		mat.set_shader_parameter("sat", POP_SAT)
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
