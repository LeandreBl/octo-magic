class_name BossDeath
extends Node2D
## A boss's death, played on every peer where it fell (main.gd _killed): its
## body staggers through its death, flickering white hot, while blasts pop
## over it and the camera trembles; then it blows up: a huge explosion over a
## shockwave, a ring of blasts, its body burnt away, a white flash and a hard
## shake (View.quake).

const RunState := preload("res://game/run.gd")
const AGONY := 1.4  # s of staggering before the big blast
const BLASTS := 10  # popping over its body during the agony
const RING := 8  # blasts thrown around it by the big one
const FLASH := 0.4  # s of the white screen fading out
const BOOM := 1.2  # s the big blast lasts (shockwave, smoke)
const SHAKE := 0.6  # m of camera shake at the big blast (calibration knob)

var look := "boss"
var radius := 58.0
var angle := PI / 2.0  # its heading, as the Horde turns it
var age := 0.0
var body: Monster3D
var _blasts := []  # [time s, offset px, size px]
var _flash := ColorRect.new()
var _wave: MeshInstance3D


func _ready() -> void:
	for i in BLASTS:  # faster and faster toward the end
		var t := AGONY * sqrt(float(i) / BLASTS)
		_blasts.append([t, Vector2.from_angle(randf() * TAU) * randf() * radius, radius * randf_range(0.9, 1.6)])
	for i in RING:
		var a := TAU * i / RING + randf() * 0.4
		_blasts.append([AGONY + randf_range(0.05, 0.3), Vector2.from_angle(a) * radius * randf_range(1.6, 2.4), radius * randf_range(1.2, 1.8)])
	var layer := CanvasLayer.new()
	layer.layer = 9  # over the HUD, under the menus (ui.gd, 10)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	layer.add_child(_flash)
	add_child(layer)
	body = Monster3D.make(look, radius)
	add_child(body)
	body.age = Monster3D.RISE
	body.position = View.at(position, body.spec.get("float", 0.0))
	body.rotation.y = View.yaw(angle) + PI
	body.play("death", AGONY * 1.2)
	Staging.fall(RunState.ENEMIES.get(look, {}).get("name", ""), position, get_parent(), AGONY)


func _process(delta: float) -> void:
	var was := age
	age += delta
	for b in _blasts:
		if was < b[0] and age >= b[0]:
			Sfx.play("blast", global_position)
			var at: Vector2 = position + b[1]
			MonsterFx.explosion(get_parent(), View.at(at, randf_range(0.3, 1.5) * radius * View.PX), b[2] * View.PX * 0.5)
	var boom := age - AGONY
	if was < AGONY and age >= AGONY:
		Arena.flash(position, radius * 9.0, 1.6, Color(0.85, 0.65, 0.45))
		Sfx.play("boom")
		Sfx.play("boss_die")
		View.quake(SHAKE)
		Staging.slow(0.2, 0.5, 1.2)  # the blast hangs in the air
		var r := radius * View.PX
		MonsterFx.explosion(get_parent(), View.at(position, r), r * 2.0)
		MonsterFx.burst(get_parent(), View.at(position, r * 0.5), 30, 1.2, r * 0.6, r * 5.0,
			[Color(0.95, 0.9, 0.8, 1.0), Color(0.6, 0.55, 0.5, 0.0)], r * 0.25, 9.0, 70.0)  # bones flying
		_shockwave()
	if body:
		body.advance(delta)
		var hot := clampf(age / AGONY, 0.0, 1.0)
		var flick := 0.5 + 0.5 * sin(age * (20.0 + 30.0 * hot))
		if body.mesh:
			body.mesh.set_instance_shader_parameter("flash", Color(1.0, 0.85, 0.6, hot * 0.7 * flick))
		body.position = View.at(position, body.spec.get("float", 0.0)) + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * hot * 0.08
		body.set_dissolve(clampf(boom / 0.35, 0.0, 1.0))
		if age < AGONY:
			View.quake(0.12 * hot)
	if _wave:
		var k := clampf(boom / BOOM, 0.0, 1.0)
		_wave.scale = Vector3.ONE * radius * View.PX * (1.0 + 9.0 * ease(k, 0.4))
		_wave.set_instance_shader_parameter("fade", 1.0 - k)
	_flash.color.a = clampf(1.0 - boom / FLASH, 0.0, 1.0) * 0.85 if boom >= 0.0 else 0.0
	if boom > maxf(BOOM, FLASH) + 0.4:
		queue_free()


## A ring of light racing out over the ground.
func _shockwave() -> void:
	_wave = MonsterFx.zone_plane(1.0, Color(1.0, 0.75, 0.4), 0)
	_wave.set_instance_shader_parameter("progress", 0.0)
	_wave.position = View.at(position, 0.06)
	add_child(_wave)
