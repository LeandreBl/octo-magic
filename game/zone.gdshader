shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled;
// A ground zone of a monster's attack (game/enemy.gd Zone), on a flat quad:
// mode 0 the warning (a pulsing ring, filled as it comes), 1 a bubbling
// poison pool, 2 a pit of fire, 3 the cracks of a summoning.
// The poison pool gives no light of its own but is lit by the scene; the
// others glow (emission only).

uniform vec4 color : source_color = vec4(1.0, 0.2, 0.1, 1.0);
uniform int mode = 0;
instance uniform float progress = 0.0;  // the warning's fill, 0..1
instance uniform float fade = 1.0;  // fades the whole zone out
instance uniform float seed = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 x) {
	vec2 i = floor(x);
	vec2 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 x) {
	return noise(x) * 0.5 + noise(x * 2.1 + 3.7) * 0.3 + noise(x * 4.3 + 7.1) * 0.2;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	vec3 c = color.rgb;
	float a = 0.0;
	if (mode == 0) {
		float pulse = 0.7 + 0.3 * sin(TIME * 12.0);
		float ring = smoothstep(0.86, 0.93, r) * (1.0 - smoothstep(0.96, 1.0, r));
		float fill = (1.0 - smoothstep(progress - 0.02, progress, r)) * 0.28;
		float front = smoothstep(progress - 0.08, progress, r) * (1.0 - smoothstep(progress, progress + 0.015, r));
		a = ring * pulse + fill + front * 0.9;
		c = color.rgb * (1.6 + ring * 1.4);
	} else if (mode == 1) {
		vec2 q = p * 3.0 + seed;
		float n = fbm(q + vec2(TIME * 0.15, -TIME * 0.1));
		// a round pool, its rim wobbling a little (slow lobes around it, fine ripples)
		vec2 dir = p / max(r, 1e-4);
		float lobes = fbm(dir * 1.3 + seed) - 0.5;
		float body = 1.0 - smoothstep(0.72, 0.9, r + lobes * 0.22 + (n - 0.5) * 0.08);
		vec2 cell = floor(q * 1.6 + vec2(0.0, TIME * 0.0));
		float t = fract(TIME * 0.6 + hash(cell) * 7.0);
		vec2 center = cell + 0.5 + (vec2(hash(cell + 1.3), hash(cell + 2.1)) - 0.5) * 0.4;
		float b = length(q * 1.6 - center);
		float bubble = smoothstep(0.08, 0.0, abs(b - t * 0.35)) * (1.0 - t) * step(0.4, hash(cell + 5.0));
		c = mix(vec3(0.06, 0.2, 0.02), vec3(0.45, 1.0, 0.15), clamp(n * n + bubble, 0.0, 1.0));
		a = body * (0.8 + bubble * 0.2);
	} else if (mode == 2) {
		vec2 q = p * 3.0 + seed;
		float n = fbm(q + vec2(0.0, TIME * 0.5));
		float vein = 1.0 - smoothstep(0.0, 0.12, abs(n - 0.5));
		float body = 1.0 - smoothstep(0.65, 1.0, r + (fbm(q * 0.7) - 0.5) * 0.4);
		float heat = 0.6 + 0.4 * sin(TIME * 5.0 + n * 9.0);
		c = mix(vec3(0.12, 0.03, 0.01), vec3(1.0, 0.45, 0.08) * 3.0, max(vein, smoothstep(0.55, 0.0, r) * 0.5) * heat);
		a = body * 0.95;
	} else {
		float ang = atan(p.y, p.x);
		float cracks = 1.0 - smoothstep(0.0, 0.05, abs(sin(ang * 7.0 + fbm(p * 5.0 + seed) * 4.0)) * (0.3 + r));
		float body = 1.0 - smoothstep(0.5, 1.0, r);
		c = color.rgb * 3.0;
		a = (cracks * body + smoothstep(0.6, 0.0, r) * 0.35);
	}
	if (r > 1.0) {
		a = 0.0;
	}
	if (mode == 1) {
		ALBEDO = c;
		ROUGHNESS = 0.35;  // a wet sheen
	} else {
		ALBEDO = vec3(0.0);
		EMISSION = c;
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
	}
	ALPHA = clamp(a, 0.0, 1.0) * fade * color.a;
}
