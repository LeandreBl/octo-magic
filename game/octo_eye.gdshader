shader_type spatial;
// An octopus eye (game/mage3d.gd): a glossy ball looking down its -z, a golden
// iris and the horizontal bar of a pupil, glinting a little at night.

varying vec3 n;  // the model-space normal: where on the ball

void vertex() {
	n = NORMAL;
}

void fragment() {
	float f = -normalize(n).z;  // 1 straight ahead
	float iris = smoothstep(0.55, 0.6, f);
	float pupil = smoothstep(0.62, 0.66, f) * smoothstep(0.2, 0.12, abs(normalize(n).y));
	vec3 c = mix(vec3(0.92, 0.9, 0.85), vec3(1.0, 0.7, 0.15), iris);
	c = mix(c, vec3(0.02), pupil);
	ALBEDO = c;
	ROUGHNESS = 0.08;
	SPECULAR = 0.9;
	EMISSION = vec3(1.0, 0.6, 0.1) * iris * (1.0 - pupil) * 0.35;
}
