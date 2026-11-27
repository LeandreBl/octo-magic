shader_type spatial;
// A mana or life orb (game/pickup.gd): a glass ball of glowing liquid, swirling,
// its rim brighter (fresnel), each orb on its own phase.

uniform vec4 color : source_color = vec4(0.3, 0.6, 1.0, 1.0);

varying vec3 lp;  // model space: the swirl turns with the orb

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float t = TIME * 1.6 + NODE_POSITION_WORLD.x * 3.0 + NODE_POSITION_WORLD.z * 2.0;
	float swirl = 0.5 + 0.5 * sin(lp.y * 22.0 + sin(lp.x * 16.0 + t) * 2.5 + t * 2.0);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = color.rgb * 0.15;
	ROUGHNESS = 0.05;
	SPECULAR = 1.0;
	EMISSION = color.rgb * (0.45 + 1.1 * swirl * (1.0 - fres)) + mix(color.rgb, vec3(1.0), 0.4) * fres * 1.4;
}
