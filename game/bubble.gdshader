shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never;
// A shielded mage's magic bubble (game/monster_fx.gd): a bright rim, a faint
// hexagonal shimmer sweeping over it.

uniform vec3 color : source_color = vec3(0.45, 0.75, 1.0);

varying vec3 p;

void vertex() {
	p = VERTEX;
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec2 h = vec2(atan(p.z, p.x) * 3.0, p.y * 8.0);
	float hex = smoothstep(0.85, 1.0, abs(sin(h.x * 2.0 + TIME)) * abs(sin(h.y + TIME * 0.7)));
	float pulse = 0.8 + 0.2 * sin(TIME * 3.0);
	ALBEDO = color * (rim * 1.8 + hex * 0.25 + 0.04) * pulse;
}
