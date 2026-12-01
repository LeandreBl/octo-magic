shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never;
// A wraith (game/monster3d.gd): the model as a see-through glowing ghost,
// brighter at its rim, fading out toward its tattered bottom, rippling. A
// crowd's (crowd) is posed from its texture (crowd.gdshaderinc).
#include "res://game/crowd.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec3 color : source_color = vec3(0.55, 0.75, 1.0);
instance uniform vec4 flash : source_color = vec4(0.0);
instance uniform float dissolve = 0.0;

varying float y;
varying vec4 tint_v;
varying float dissolve_v;

void vertex() {
	y = VERTEX.y;
	VERTEX.x += sin(VERTEX.y * 9.0 + TIME * 4.0) * 0.03 * (1.0 - clamp(VERTEX.y, 0.0, 1.0));
	tint_v = flash;
	dissolve_v = dissolve;
	if (crowd) {
		crowd_skin(VERTEX, NORMAL, INSTANCE_CUSTOM, CUSTOM0, CUSTOM1);
		tint_v = COLOR;
		dissolve_v = max(-INSTANCE_CUSTOM.w, 0.0);
	}
}

void fragment() {
	float l = dot(texture(tex, UV).rgb, vec3(0.3, 0.5, 0.2));
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float fade = smoothstep(0.1, 0.7, y) * (1.0 - dissolve_v);
	vec3 c = mix(color, tint_v.rgb, tint_v.a);
	ALBEDO = c * (0.08 + l * 0.35 + rim * 1.1) * fade * (0.8 + 0.2 * sin(TIME * 7.0 + y * 12.0));
}
