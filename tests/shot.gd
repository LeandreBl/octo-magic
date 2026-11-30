extends SceneTree
## Screenshots of a run: needs a display (not --headless); on a machine without
## one, `xvfb-shot` (a private virtual X display) in front.
##   godot --audio-driver Dummy --path . --script tests/shot.gd -- out.png [key=value...]
## spell=<game/spells.json id>  the primary spell (default: the profile's)
## spellfile=/tmp/s.json        the primary spell from a JSON file (a forged one)
## stats=explode:60,chain:3     the mage's stats set (sub-skills: embers, explode...)
## enemies=skeleton,zombie:3    kinds (Run.ENEMIES) around the mage, :n of them (or looks: fire_mage_shield)
## drops=gold,mana,scroll       pickups around the mage (they stay on the floor), far=60 px away
## status=burn,quad             statuses on the mage (Player.STATUS_FILTERS), shield=0.7 its shield's hp share (0: broken, coming back)
## meditate=1 eye=1             the Meditatio channel; the weird_eye arrows
## fov=12                       a closer camera (degrees, View.FOV by default)
## move=x,y                     the mage walks this way, px/s
## fire=1                       casts the primary spell all along, at aim
## aim=x,y                      where the mage aims, px from it (default 200,0)
## frames=90                    frames before the shot
## shots=1 every=10             several shots, out_1.png ... every n frames
## level=1 lead=20               a level-up halo `lead` frames before the shot
## kill=1                       the enemies die just before the shot
## at=x,y                      the mage stands there (world px; default the start)
## god=1                        the mage takes no damage (monsters attacking it)
## estatus=freeze               the enemies take that status (freeze, stun, burn, poison, slow)
## slow=0.25                    game time that much slower (the software renderer drops frames)
## staff=staff_ember            the staff in hand (Profile.ITEMS id)
## hat=c62828                   the mage's dye (look.hat): its skin's color
## numbers=1                  damage numbers (hit, crit, burn, hurt) and a level banner around the mage
## hurt=0.8                     the mage loses that share of its life just before the shot (red vignette)
## grimoire=hero|spell          a grimoire opens: the level-up cards
## stage=0.8                    the staged moment (a boss coming in) held that many s (real time) in


const RunState := preload("res://game/run.gd")


func _initialize() -> void:
	var o := {"frames": "90", "shots": "1", "every": "10", "aim": "200,0"}
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	for a in args.slice(1):
		o[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var main: Node = load("res://game/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	main.start_run()
	await process_frame
	var p: Node2D = main.local_player()
	if o.has("staff"):
		p.mage.set_staff(o.staff)
	if o.has("hat"):
		p.mage.set_dye(Color(o.hat))
	if o.has("at"):
		p.position = Vector2(float(o.at.get_slice(",", 0)), float(o.at.get_slice(",", 1)))
	if o.has("spell"):
		for b in root.get_node("Profile").base_spells:
			if b.id == o.spell:
				root.get_node("Run").spells.primary = b.spell
				main.send_loadout(true)
	if o.has("spellfile"):
		root.get_node("Run").spells.primary = Spell.sanitize(JSON.parse_string(FileAccess.get_file_as_string(o.spellfile)))
		main.send_loadout(true)
	var stats := {}
	for kv in (o.stats.split(",") if o.has("stats") else []):
		stats[kv.get_slice(":", 0)] = float(kv.get_slice(":", 1))
	main.to_spawn = []  # no wave: only what is asked
	for n in main.get_children():
		if n.is_in_group("enemies"):
			n.free()
	var aim := Vector2(float(o.aim.get_slice(",", 0)), float(o.aim.get_slice(",", 1)))
	var k := 0
	var asked := []  # the enemies asked for: the waves' are cleared every frame
	for spec in (o.enemies.split(",") if o.has("enemies") else []):
		for i in (int(spec.get_slice(":", 1)) if ":" in spec else 1):
			var at := p.position + aim.normalized().rotated(k * 0.5 - 0.6) * (140.0 + 30.0 * (k % 3))
			k += 1
			main.spawned += 1
			asked.append("E%d" % main.spawned)
			var look: String = spec.get_slice(":", 0)  # a kind, or a kind_variant look
			var kind: String = look
			while kind != "" and not RunState.ENEMIES.has(kind):
				kind = kind.substr(0, maxi(kind.rfind("_"), 0))
			var es: Dictionary = RunState.enemy_stats(kind, 1)
			es.look = look
			main.spawner.spawn({"kind": "enemy", "name": "E%d" % main.spawned, "type": kind, "stats": es, "pos": at})
	var d := 0
	for kind in (o.drops.split(",") if o.has("drops") else []):
		main.drop(kind, 5, p.position + Vector2.from_angle(d * 0.9) * float(o.get("far", "60")))
		d += 1
	for e in main.get_children():
		if e.is_in_group("enemies"):
			e.speed = 0.0  # hold still in shot
	Settings.pad = true  # aim stays where it is set, not at the mouse
	if o.get("fire") == "1":
		p.held = {"primary": true}
	Engine.time_scale = float(o.get("slow", "1"))
	if o.has("stage"):  # the staged moment's real-time tweens (Staging, View.turn_to) held at `stage` s (a frame here takes seconds)
		for t in get_processed_tweens():
			t.custom_step(float(o.stage))
			t.pause()
	if o.has("grimoire"):
		var run := root.get_node("Run")
		run.pending.append(o.grimoire)
		run._offer()
	var frames := int(o.frames)
	var shots := int(o.shots)
	for i in frames + (shots - 1) * int(o.every) + 1:
		p.aim = aim.normalized()
		p.mana = p.stats.mana
		if o.get("god") == "1":
			p.stats.armor = 1.0  # every hit absorbed
		if o.has("estatus"):
			for e in main.get_children():
				if e.is_in_group("enemies"):
					e.statuses[o.estatus] = [1.0, 1.0]
		for e in main.get_children():
			if e.is_in_group("enemies") and not str(e.name) in asked:
				e.free()
		if o.has("fov") and View.world:
			View.world.camera.fov = float(o.fov)
		if o.has("drops"):
			p.stats.pickup = 0.0  # the drops stay where they are shown
		for st in (o.status.split(",") if o.has("status") else []):
			p.statuses[st] = [1.0, 1.0]
		if o.has("shield"):
			if not "shield" in p.passives:
				p.passives.append("shield")
			p.shield = p.shield_max() * float(o.shield)
			if p.shield == 0.0 and p.shield_wait <= 0.0:
				p.shield_wait = p.shield_time() * 0.6
		if o.has("move"):
			p.position += Vector2(float(o.move.get_slice(",", 0)), float(o.move.get_slice(",", 1))) / 60.0
		p.stats.merge(stats, true)
		if i == frames - int(o.get("lead", "20")) and o.get("level") == "1":
			main._level_blast()
			p.mage.level_up()
		if o.get("meditate") == "1":
			p.stats.still_regen = 4.0
		if o.get("eye") == "1" and not "weird_eye" in p.passives:
			p.passives.append("weird_eye")
		if i == frames - 2 and o.get("numbers") == "1":
			Feel.number(p.position + Vector2(90, -20), 23, Feel.HIT)
			Feel.number(p.position + Vector2(140, 40), 184, Feel.CRIT)
			Feel.number(p.position + Vector2(-110, 10), 7, Feel.DOT)
			Feel.number(p.position, 12, Feel.HURT, 2.0)
			Feel.banner(p.position + Vector2(0, -60), "Level 5")
		if i == frames - 1 and o.has("hurt"):
			p.hurt(p.stats.hp * float(o.hurt) / (1.0 - p.stats.armor))
		if i == frames - 15 and o.get("kill") == "1":
			for e in main.get_children():
				if e.is_in_group("enemies"):
					e.take_damage(1e6)
		if i >= frames and (i - frames) % int(o.every) == 0:
			var n := (i - frames) / int(o.every)
			root.get_texture().get_image().save_png(out if shots == 1 else out.get_basename() + "_%d.png" % (n + 1))
		await process_frame
	quit()
