shader_type spatial;
// A monster's body (game/monster3d.gd): the KayKit atlas texture, its cloth
// recolored, its bones tinted; flashes white when hit, takes a status's tint,
// burns away from the feet up when it dies (dissolve). A crowd's (crowd) is
// skinned from its texture (crowd.gdshaderinc), its flash and dissolve per instance.
#include "res://game/crowd.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(1.0);  // multiplies everything but the cloth
uniform vec4 robe : source_color = vec4(0.0);  // the purple cloth turns this color, by a
uniform vec3 glow : source_color = vec3(0.0);  // emission over the body (burning, cursed)
uniform vec3 edge : source_color = vec3(1.0, 0.5, 0.15);  // the dissolve's burning rim
uniform float top = 2.0;  // m: the model's height, for the dissolve sweep
uniform float sat = 1.0;  // saturation of its paint
uniform vec3 edge_glow : source_color = vec3(0.0);  // a glowing edge (fresnel): pops off the dark ground
uniform float sway = 0.0;  // an unrigged body (a worm) undulates: m of bend at its top
uniform vec3 eyes : source_color = vec3(0.0);  // a crowd's eyes: only this glow (a skinned one's: View.glow)
instance uniform vec4 flash : source_color = vec4(0.0);  // hit flash or status tint, a: strength
instance uniform float dissolve = 0.0;  // 0..1: burned away from the feet up

varying vec3 local;
varying vec4 tint_v;  // flash, per instance
varying float dissolve_v;

vec3 hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	local = VERTEX;
	if (sway > 0.0) {
		float k = VERTEX.y / top;
		VERTEX.xz += vec2(sin(TIME * 2.3 + k * 4.0), cos(TIME * 1.7 + k * 3.0)) * sway * k * k;
	}
	tint_v = flash;
	dissolve_v = dissolve;
	if (crowd) {
		crowd_skin(VERTEX, NORMAL, INSTANCE_CUSTOM, CUSTOM0, CUSTOM1);
		local = VERTEX;  // posed, as a skinned mesh's VERTEX is: a fallen body burns away at once
		tint_v = COLOR;
		dissolve_v = max(-INSTANCE_CUSTOM.w, 0.0);
	}
}

void fragment() {
	vec3 c = texture(tex, UV).rgb;
	c = mix(vec3(dot(c, vec3(0.299, 0.587, 0.114))), c, sat);
	vec3 h = hsv(c);
	float cloth = robe.a * step(0.6, h.x) * step(h.x, 0.86) * smoothstep(0.28, 0.34, h.y);
	vec3 r = robe.rgb * (0.15 + h.z * 1.3);
	vec3 col = mix(c * tint, r, cloth);
	col = mix(col, tint_v.rgb, tint_v.a);
	ALBEDO = col;
	ROUGHNESS = 0.85;
	RIM = 0.6;  // reads against the dark ground
	RIM_TINT = 0.4;
	EMISSION = glow + tint_v.rgb * tint_v.a * 0.6 + edge_glow * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	if (dissolve_v > 0.0) {
		float n = noise(local * 9.0) * 0.35 + local.y / top;
		float cut = dissolve_v * 1.4 - 0.05;
		if (n < cut) {
			discard;
		}
		EMISSION += edge * 6.0 * (1.0 - smoothstep(0.0, 0.08, n - cut));
	}
	if (eyes != vec3(0.0)) {
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		RIM = 0.0;
		EMISSION = eyes;
	}
}
