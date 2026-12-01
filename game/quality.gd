class_name Quality
extends Node
## Graphics quality (Options > Display): "low", "medium",
## "high", or "auto" (the default): auto starts from the device (a phone or a
## tablet: medium, else high) and goes a level down whenever a run plays under
## FLOOR frames per second for SAMPLE seconds; that guess is kept for the next
## time (Settings "display/auto_level").
## `s` holds the level's settings; what is built reads it (particles, lights,
## grass, the HUD's icons), the rest follows `changed` (the viewport, the
## moon's shadows, the glow, the grass). Static, as scripts compiled before
## the autoloads use it; the node (autoload QualityAuto) is auto's watch.

## Emits changed, a level set.
class Hub:
	signal changed

const LEVELS := ["low", "medium", "high"]
const FLOOR := 45.0  # fps: under it for SAMPLE s of a run, auto goes a level down
const SAMPLE := 6.0  # s
const GRACE := 4.0  # s after a run starts (its warm-up, the loading screen) not judged
## shadows: 0 none, 1 one map (orthogonal), 2 two cascades; grass, particles,
## lights: shares of the tufts, of each emitter's particles, of each pool's
## lights; bursts: the one-shot bursts alive at once (SpellVfx's impacts and
## hits, MonsterFx's of the dying: each emitter is a pass and a draw); scale: of the 3D resolution; ratio: the most screen pixels per
## CSS pixel on the web (a phone's 2.6 costs 7 times the pixels of 1);
## icons: the HUD's spell icons play live; crowd: the skinned bodies (the
## bosses', living and falling; the others are MonsterCrowd's, posed on the GPU)
## from which they animate every other frame (every third from twice as many:
## Monster3D.advance).
const SETS := {
	"low": {"shadows": 0, "grass": 0.0, "particles": 0.35, "lights": 0.4, "scale": 0.7, "ratio": 1.0, "msaa": false,
		"glow": false, "icons": false, "crowd": 16, "bursts": 8},
	"medium": {"shadows": 1, "grass": 0.5, "particles": 0.6, "lights": 0.7, "scale": 0.85, "ratio": 1.5, "msaa": false,
		"glow": true, "icons": true, "crowd": 32, "bursts": 16},
	"high": {"shadows": 2, "grass": 1.0, "particles": 1.0, "lights": 1.0, "scale": 1.0, "ratio": 2.0, "msaa": true,
		"glow": true, "icons": true, "crowd": 80, "bursts": 48},
}

static var hub := Hub.new()
static var level := "high"  # the one in effect
static var s: Dictionary = SETS.high
var _judged := 0.0  # s of the run sampled
var _frames := 0
var _since := 0.0  # s since the run started
var _last := 0  # usec at the last frame


## The player's choice: "auto" or one of LEVELS.
static func choice() -> String:
	return Settings.get_value("display", "quality", "auto")


## The level auto starts from on this device.
static func guess() -> String:
	var phone := OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	return "medium" if phone else "high"


## Settings changed (Settings.apply): the level they ask for.
static func refresh() -> void:
	var c := choice()
	set_level(Settings.get_value("display", "auto_level", guess()) if c == "auto" else c)


static func set_level(l: String) -> void:
	if not SETS.has(l):
		l = "high"
	level = l
	s = SETS[l]
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		tree.root.scaling_3d_scale = s.scale
		tree.root.msaa_3d = Viewport.MSAA_4X if s.msaa else Viewport.MSAA_DISABLED
	if OS.has_feature("web"):  # web/godot-shell.html caps devicePixelRatio with it
		JavaScriptBridge.eval("window.octoPixelRatio = %f" % s.ratio)
	hub.changed.emit()


## n particles (an emitter's amount) at this level, at least one.
static func amount(n: int) -> int:
	return maxi(1, roundi(n * s.particles))


## A pool of max lights at this level, at least one.
static func lights(n: int) -> int:
	return maxi(1, roundi(n * s.lights))


## Auto: a run played too slowly for SAMPLE s, a level down (kept). In real
## time: a level-up's slow motion scales the frame's delta.
func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var delta := minf((now - _last) / 1e6, 0.25)  # a hitch (a load) is not the frame rate
	_last = now
	if not get_node("/root/Run").active or get_tree().paused or choice() != "auto" or level == "low":
		_since = 0.0
		_judged = 0.0
		_frames = 0
		return
	_since += delta
	if _since < GRACE:
		return
	_judged += delta
	_frames += 1
	if _judged < SAMPLE:
		return
	if _frames / _judged < FLOOR:
		var down: String = LEVELS[LEVELS.find(level) - 1]
		Settings.set_value("display", "auto_level", down)
		Settings.save()
	_judged = 0.0
	_frames = 0
