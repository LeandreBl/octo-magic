shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
// The Blight Eye's laser (game/enemy.gd Beam) on a cylinder along it: energy
// rippling along, brighter at its middle line, flickering.

uniform vec3 color : source_color = vec3(0.45, 1.0, 0.05);
uniform float energy = 2.5;
instance uniform float power = 1.0;  // 0..1: grows in, fades out

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 x) {
	vec2 i = floor(x);
	vec2 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float facing = abs(dot(NORMAL, VIEW));
	float n = noise(vec2(UV.x * 6.0, UV.y * 40.0 - TIME * 30.0));
	float core = pow(facing, 3.0);
	float flicker = 0.85 + 0.15 * sin(TIME * 60.0);
	ALBEDO = color * energy * (core * 1.5 + n * 0.6 * facing) * flicker * power;
}
