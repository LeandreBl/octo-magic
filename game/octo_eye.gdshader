shader_type spatial;
// An octopus eye (game/mage3d.gd): a glossy white ball looking down its -z, an
// amber iris ring, a big round pupil and a catchlight: cute, readable from above.

varying vec3 n;  // the model-space normal: where on the ball

void vertex() {
	n = NORMAL;
}

void fragment() {
	vec3 d = normalize(n);
	float f = -d.z;  // 1 straight ahead
	float iris = smoothstep(0.32, 0.38, f);
	float pupil = smoothstep(0.8, 0.84, f);
	float glint = smoothstep(0.93, 0.97, dot(d, normalize(vec3(-0.35, 0.45, -0.82))));
	vec3 c = mix(vec3(0.95, 0.94, 0.9), vec3(0.95, 0.6, 0.12), iris);
	c = mix(c, vec3(0.03, 0.02, 0.05), pupil);
	c = mix(c, vec3(1.0), glint);
	ALBEDO = c;
	ROUGHNESS = 0.1;
	SPECULAR = 0.8;
	EMISSION = vec3(1.0, 0.6, 0.1) * iris * (1.0 - pupil) * 0.3 + vec3(1.0) * glint * 0.8;
}
