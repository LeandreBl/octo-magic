shader_type spatial;
// A spell's mark on the ground (SpellVfx): a glowing disc of swirling noise
// with a bright rim, optional rune ticks (arcane), or only a thin ring at
// `progress` of its radius (shockwaves: a blast, the level-up halo).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 2.0;
uniform float swirl = 1.0; // how fast the noise turns and flows
uniform float grain = 3.0; // noise scale: fire is coarse, ice fine
uniform float runes = 0.0; // 1: a turning ring of rune ticks
uniform float ring_only = 0.0; // 1: a shockwave ring at `progress`
uniform float progress = 1.0;
uniform float fade = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.1 + 3.7) * 0.3 + noise(p * 4.3 + 9.1) * 0.15;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float a = atan(p.y, p.x);
	float t = TIME * swirl;
	float glow;
	if (ring_only > 0.5) {
		float d = abs(r - progress);
		glow = exp(-d * d * 900.0) * 1.4 + exp(-d * d * 60.0) * 0.35 * step(r, progress);
		glow *= 0.6 + 0.4 * fbm(vec2(a * 4.0, r * 6.0 - TIME * 3.0));
	} else {
		float rim = smoothstep(0.78, 0.96, r) * (1.0 - smoothstep(0.96, 1.0, r));
		vec2 q = vec2(cos(a + t * 0.6 + r * 2.0), sin(a + t * 0.6 + r * 2.0)) * r;
		float n = fbm(q * grain + vec2(t * 0.4, -t * 0.3));
		float fill = smoothstep(0.35, 0.95, n) * (1.0 - r * r * 0.6) * 0.75;
		float tick = runes * step(0.62, r) * step(r, 0.74) * step(0.55, fract(a * 3.8197 + TIME * 0.25));
		glow = rim * (0.8 + 0.4 * n) + fill + tick * 0.45;
	}
	ALBEDO = tint.rgb * energy;
	ALPHA = clamp(glow * fade, 0.0, 1.0);
}
