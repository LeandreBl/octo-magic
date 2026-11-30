shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled;
// The mage's shield (Player "shield" passive): a bubble, bright at its rim
// (fresnel), crossed by slow bands, rippling out from where it was hit.

uniform vec4 color : source_color = vec4(0.45, 0.8, 1.0, 1.0);
uniform float strength = 1.0;  // the shield's hp left, 0 to 1: its intensity
uniform float hit = 0.0;  // 1 at a hit, fading: the ripple runs out meanwhile
uniform vec3 hit_dir = vec3(1.0, 0.0, 0.0);  // model space: where the hit landed

varying vec3 n;

void vertex() {
	n = NORMAL;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	float bands = 0.5 + 0.5 * sin(n.y * 28.0 - TIME * 3.0 + sin(n.x * 9.0 + TIME) * 2.0);
	float d = acos(clamp(dot(normalize(n), normalize(hit_dir)), -1.0, 1.0));  // rad from the hit
	float ring = exp(-pow((d - (1.0 - hit) * 2.6) * 5.0, 2.0)) * hit;
	// Its hp shows as its intensity: as it is at full hp, very faint at 10 %.
	float a = (fres * (0.6 + 0.4 * bands) + 0.04) * strength;
	ALBEDO = color.rgb * (a * 1.6 + ring * 2.5 + hit * fres * 2.0);
}
