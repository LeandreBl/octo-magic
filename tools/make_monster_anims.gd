extends SceneTree
## Builds the monsters' animation libraries (game/monster3d.gd) from the
## KayKit Character Animations 1.1 packs (CC0): only the moves they play, their
## tracks renamed to "Rig/Skeleton3D:<bone>" so one library drives every model
## of a rig. Writes assets/models/kaykit/anims_<rig>.res.
## Run: godot --headless --script tools/make_monster_anims.gd -- <dir with Rig_Medium_*.glb and Rig_Large_*.glb>

## rig -> {file suffix: [animation names kept]}
const KEEP := {
	"medium": {
		"General": ["Death_A", "Hit_A", "Idle_A", "Spawn_Ground"],
		"MovementBasic": ["Walking_A", "Walking_C", "Running_A"],
		"CombatMelee": ["Melee_1H_Attack_Chop", "Melee_2H_Attack_Chop", "Melee_Unarmed_Attack_Punch_A"],
		"CombatRanged": ["Ranged_1H_Shoot", "Ranged_Magic_Shoot", "Ranged_Magic_Summon", "Ranged_Magic_Raise"],
		"Special": ["Skeletons_Walking", "Skeletons_Idle", "Skeletons_Death", "Skeletons_Spawn_Ground", "Skeletons_Taunt"],
	},
	"large": {
		"General": ["Death_A", "Hit_A", "Idle_A"],
		"MovementBasic": ["Walking_A", "Running_A"],
		"CombatMelee": ["Melee_2H_Attack", "Melee_2H_Slam", "Melee_Unarmed_Punch"],
	},
}
const LOOPS := ["Walking_A", "Walking_C", "Running_A", "Idle_A", "Skeletons_Walking", "Skeletons_Idle"]


func _initialize() -> void:
	var src: String = OS.get_cmdline_user_args()[0]
	for rig in KEEP:
		var lib := AnimationLibrary.new()
		for pack in KEEP[rig]:
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			var path := "%s/Rig_%s_%s.glb" % [src, rig.capitalize(), pack]
			if doc.append_from_file(path, state) != OK:
				push_error("missing " + path)
				continue
			var scene := doc.generate_scene(state)
			var player: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
			for name in KEEP[rig][pack]:
				var a: Animation = player.get_animation(name).duplicate(true)
				for t in a.get_track_count():
					var p := String(a.track_get_path(t))
					a.track_set_path(t, NodePath("Rig/" + p.get_slice("/", 1)))  # Rig_<rig>/Skeleton3D:<bone>
				a.loop_mode = Animation.LOOP_LINEAR if name in LOOPS else Animation.LOOP_NONE
				lib.add_animation(name, a)
			scene.free()
		var out := "res://assets/models/kaykit/anims_%s.res" % rig
		print(out, ": ", lib.get_animation_list(), " -> ", ResourceSaver.save(lib, out, ResourceSaver.FLAG_COMPRESS))
	quit()
