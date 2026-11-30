class_name SpellSound
## Spell sounds, synthesized from the spell data: no files, no API, so every
## spell (forged or hand made) gets its own sounds. Same data ->
## same sound (the noise is seeded by the data). A continuous body with a `sound`
## (an Ogg of the spell's bundle, assets/spells/SOUNDS.md) loops that recording instead.
## - a one-shot sound when an emit is cast (sub-casts too: higher, quieter);
## - a looping sound on continuous bodies (zones, orbits, ticking bodies,
##   beams and cones: one sound while channeled, not a one-shot per tick),
##   instead of the one-shot, for as long as the body lives. One loop per
##   sound: overlapping bodies with the same loop (two burning zones) play it
##   once, a surviving body takes it over when the playing one dies.

const RATE := 22050
const CAST_DB := -8.0
const LOOP_DB := -14.0

# ponytail: unbounded cache keyed by spell data, fine for the few spells of a
# run; make it an LRU if forged spells pile up in one session.
static var _cache := {}
static var _loops := {}  # loop stream -> live bodies wanting it, the first one plays it


static func is_continuous(body: Dictionary) -> bool:
	return body.shape in ["zone", "beam", "cone"] or not body.on_tick.is_empty() \
		or body.motion.any(func(m): return m.type == "orbit")


## Plays the sound of one emitted body: a loop on the body if it is
## continuous, else a one-shot left in the world where it was cast.
## A spell cast short of mana (Spell.weakened) sounds as weak as it hits.
static func play(spell: Dictionary, body: Dictionary, depth: int, node: Node2D, world: Node) -> void:
	var db := linear_to_db(spell.get("weak", 1.0))
	if is_continuous(body):
		var s := _recorded(spell, body) if depth == 0 else null
		if not s:
			s = loop_stream(spell.element, body, depth)
		var bodies: Array = _loops.get_or_add(s, [])
		while not bodies.is_empty() and not is_instance_valid(bodies[0]):
			bodies.pop_front()  # freed outside the tree, no tree_exiting (tests)
		if node in bodies:
			return  # a channel tick on a body already looping
		bodies.append(node)
		node.tree_exiting.connect(_release.bind(s, node, depth, db))
		if bodies.size() == 1:
			_attach_loop(s, node, depth, db)
			# A recording's attack (lightning_start.ogg next to lightning.ogg), once as the channel opens.
			var start := s.resource_path.replace(".ogg", "_start.ogg")
			if s.resource_path.ends_with(".ogg") and ResourceLoader.exists(start):
				_one_shot(load(start), CAST_DB + db, node, world)
	else:
		_one_shot(cast_stream(spell.element, body, depth), CAST_DB - 4.0 * depth + db, node, world)


static func _one_shot(s: AudioStream, db: float, node: Node2D, world: Node) -> void:
	var p := Sfx.world_player(s, db)
	p.autoplay = true  # also when the world enters the tree later
	p.position = View.at(node.position, Sfx.HEIGHT)
	p.finished.connect(p.queue_free)
	world.add_child(p)


static func _attach_loop(s: AudioStream, node: Node2D, depth: int, db: float) -> void:
	var p := Sfx.world_player(s, LOOP_DB - 3.0 * depth + db)
	p.autoplay = true
	p.add_to_group("sfx_follow")  # moves with its body
	p.position = View.at(node.position, Sfx.HEIGHT)
	node.add_child(p)


## The playing body leaves: the next live one (if any) plays the loop.
static func _release(s: AudioStream, node: Node2D, depth: int, db: float) -> void:
	var bodies: Array = _loops.get(s, [])
	var was_playing: bool = not bodies.is_empty() and bodies[0] == node
	bodies.erase(node)
	while not bodies.is_empty() and not (is_instance_valid(bodies[0]) and not bodies[0].is_queued_for_deletion()):
		bodies.pop_front()  # gone or dying
	if was_playing and not bodies.is_empty():
		_attach_loop(s, bodies[0], depth, db)


## A continuous body's recorded sound, looped; null if none (or missing: coop
## peers lack a forged bundle).
## A forged spell (bundle in user://, no `sound`) takes the recording of the
## base spell with its element and shape: a forged Fulmen still crackles.
static func _recorded(spell: Dictionary, body: Dictionary) -> AudioStream:
	var key: String = spell.get("bundle", "") + "/" + body.get("sound", "")
	if body.get("sound", "").is_empty() or not key.begins_with("res://") or not ResourceLoader.exists(key):
		key = _base_recordings().get(spell.element + "/" + body.shape, "")
	if key.is_empty() or not ResourceLoader.exists(key):
		return null
	if not _cache.has(key):
		var s: AudioStreamOggVorbis = load(key)
		s.loop = true
		_cache[key] = s
	return _cache[key]


static var _base := {}  # "element/shape" -> res:// Ogg of a base spell (game/spells.json)


static func _base_recordings() -> Dictionary:
	if _base.is_empty():
		_base[""] = ""  # read once, even with no recording
		for d in JSON.parse_string(FileAccess.get_file_as_string("res://game/spells.json")):
			var b: Dictionary = d.get("emit", {}).get("body", {})
			if b.get("sound") is String and d.get("bundle") is String:
				_base[str(d.get("element")) + "/" + str(b.get("shape"))] = d.bundle + "/" + b.sound
	return _base


static func _pitch(body: Dictionary, depth: int) -> float:
	return clampf(pow(6.0 / body.size, 0.25), 0.5, 1.6) * (1.0 + 0.2 * depth)


static func cast_stream(element: String, body: Dictionary, depth: int) -> AudioStreamWAV:
	var key := ["cast", element, body.hash(), depth]
	if not _cache.has(key):
		var length: float = 0.45 if body.shape == "zone" else 0.3 - body.speed / 1400.0 * 0.12
		_cache[key] = _wav(_cast(element, _pitch(body, depth), length, hash(key)), false)
	return _cache[key]


static func loop_stream(element: String, body: Dictionary, depth: int) -> AudioStreamWAV:
	var key := ["loop", element, body.hash(), depth]
	if not _cache.has(key):
		var pitch := _pitch(body, depth)
		_cache[key] = _wav(_breath(element, pitch, hash(key)) if body.shape == "cone" else _loop(element, pitch, hash(key)), true)
	return _cache[key]


## A short decaying sound, its texture set by the element.
static func _cast(element: String, pitch: float, length: float, seed_: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var n := int(RATE * length)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := t / length
		var noise := rng.randf_range(-1.0, 1.0)
		var f := 0.0
		var s := 0.0
		match element:
			"fire":  # filtered roar + crackles
				lp += (noise - lp) * 0.2
				s = lp * 2.5 + (rng.randf_range(-1.0, 1.0) if rng.randf() < 0.02 else 0.0)
			"ice":  # rising glassy chime
				f = 1200.0 * pitch * (1.0 + 0.3 * k)
				s = sin(phase) * 0.6 + sin(phase * 2.76) * 0.3 + noise * 0.1 * (1.0 - k)
			"lightning":  # falling square zap + static
				f = 900.0 * pitch * (1.0 - 0.8 * k)
				s = signf(sin(phase)) * 0.4 + noise * 0.4 * (1.0 - k)
			"poison":  # wobbly low blob
				f = 220.0 * pitch * (1.0 + 0.3 * sin(t * 40.0))
				s = sin(phase) * 0.7 + sin(phase * 2.0) * 0.3
			"arcane":  # rising detuned sweep
				f = 440.0 * pitch * (1.0 + k) + 20.0 * sin(t * 30.0)
				s = sin(phase) * 0.5 + sin(phase * 1.01 + 1.0) * 0.4
			_:  # physical: falling thump + whoosh
				lp += (noise - lp) * 0.1
				f = 160.0 * pitch * (1.0 - 0.6 * k)
				s = sin(phase) * 0.8 + lp * (1.0 - k)
		phase += TAU * f / RATE
		out[i] = s * minf(1.0, t / 0.01) * pow(1.0 - k, 2.0)
	return out


## One second that loops seamlessly: whole Hz frequencies, periodic modulations.
static func _loop(element: String, pitch: float, seed_: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var out := PackedFloat32Array()
	out.resize(RATE)
	var lp := 0.0
	var hz := func(f: float) -> float: return roundf(f * pitch)
	for i in RATE:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		var s := 0.0
		match element:
			"fire":  # crackling fire
				lp += (noise - lp) * 0.15
				s = lp * 1.5 * (0.7 + 0.3 * sin(TAU * 3.0 * t)) \
					+ (rng.randf_range(-0.6, 0.6) if rng.randf() < 0.01 else 0.0)
			"ice":  # shimmer
				s = sin(TAU * hz.call(1320.0) * t) * 0.25 * (0.5 + 0.5 * sin(TAU * 3.0 * t)) \
					+ sin(TAU * hz.call(1760.0) * t) * 0.2 * (0.5 + 0.5 * sin(TAU * 5.0 * t + 1.0))
			"lightning":  # electric buzz
				s = signf(sin(TAU * hz.call(110.0) * t)) * 0.2 + noise * 0.15 * (0.5 + 0.5 * sin(TAU * 7.0 * t))
			"poison":  # bubbles, 6 per second
				var tb := fmod(t * 6.0, 1.0) / 6.0
				s = sin(TAU * (300.0 * pitch + 2000.0 * tb) * tb) * exp(-tb * 40.0) * 0.6
			"arcane":  # beating hum
				s = sin(TAU * hz.call(220.0) * t) * 0.35 + sin(TAU * (hz.call(220.0) + 1.0) * t) * 0.35 \
					+ sin(TAU * hz.call(330.0) * t) * 0.15
			_:  # physical: whirling wind
				lp += (noise - lp) * 0.08
				s = lp * 2.0 * (0.6 + 0.4 * sin(TAU * 4.0 * t))
		out[i] = s
	return out


## A cone's breath: band-passed noise swelling softly, brighter for ice (a
## frosty hiss), lower for the rest; one second, its tail crossfaded into its
## head so the loop never clicks.
static func _breath(element: String, pitch: float, seed_: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var fade := RATE / 5
	var lo := 0.0
	var hi := 0.0
	var cut := (0.25 if element == "ice" else 0.1) * clampf(pitch, 0.7, 1.4)
	var raw := PackedFloat32Array()
	raw.resize(RATE + fade)
	for i in raw.size():
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		hi += (noise - hi) * cut
		lo += (hi - lo) * cut * 0.15
		raw[i] = (hi - lo) * 1.6 * (0.75 + 0.25 * sin(TAU * 2.0 * t))
	var out := raw.slice(0, RATE)
	for i in fade:
		var k := float(i) / fade
		out[i] = raw[i] * k + raw[RATE + i] * (1.0 - k)
	return out


static func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = samples.size()
	return w
