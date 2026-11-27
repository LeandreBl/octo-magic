shader_type spatial;
// An octopus eye (game/mage3d.gd): a glossy amber ball looking down its -z, a
// slit pupil across and a catchlight: cute, readable from above.

varying vec3 n;  // the model-space normal: where on the ball

void vertex() {
	n = NORMAL;
}

void fragment() {
	vec3 d = normalize(n);
	float f = -d.z;  // 1 straight ahead
	float iris = smoothstep(-0.2, 0.0, f);  // all amber in front: it reads from any side
	float pupil = smoothstep(0.75, 0.8, f) * smoothstep(0.22, 0.16, abs(d.y));  // an octopus's slit, across
	float glint = smoothstep(0.93, 0.97, dot(d, normalize(vec3(-0.35, 0.45, -0.82))));
	vec3 c = mix(vec3(0.5, 0.3, 0.12), vec3(1.0, 0.62, 0.12), iris);
	c = mix(c, vec3(0.03, 0.02, 0.05), pupil);
	c = mix(c, vec3(1.0), glint);
	ALBEDO = c;
	ROUGHNESS = 0.1;
	SPECULAR = 0.8;
	EMISSION = vec3(1.0, 0.55, 0.08) * iris * (1.0 - pupil) * 0.9 + vec3(1.0) * glint * 0.8;  // they glow: seen from above at night
}
