shader_type spatial;
// The Blight Eye's ball (game/monster_fx.gd): a sickly yellowed white veined
// red toward the back, a glowing green iris with a black slit pupil looking
// ahead (+z), a wet shine.

instance uniform vec4 flash : source_color = vec4(0.0);
instance uniform float dissolve = 0.0;

varying vec3 n;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	n = normalize(VERTEX);
}

void fragment() {
	float d = dot(n, vec3(0.0, 0.0, 1.0));
	vec2 q = n.xy;  // across the iris
	float r = length(q) * step(0.0, d);
	float a = atan(n.y, n.x);
	vec3 white = mix(vec3(0.85, 0.82, 0.6), vec3(0.4, 0.42, 0.15), smoothstep(0.2, -0.9, d));
	float vein = smoothstep(0.82, 1.0, sin(a * 17.0 + sin(n.z * 11.0 + a * 3.0) * 1.5)) * smoothstep(0.75, 0.0, d);
	vec3 c = mix(white, vec3(0.55, 0.04, 0.04), vein * 0.9);
	float iris = step(0.0, d) * (1.0 - smoothstep(0.5, 0.53, r));
	vec3 green = mix(vec3(0.75, 1.0, 0.2), vec3(0.15, 0.55, 0.0), smoothstep(0.1, 0.5, r));
	green *= 0.75 + 0.25 * sin(a * 24.0 + r * 30.0);
	float pupil = iris * (1.0 - smoothstep(0.07, 0.1, abs(q.x) / max(0.05, 1.0 - q.y * q.y * 6.0))) * step(abs(q.y), 0.4);
	float limbal = iris * smoothstep(0.42, 0.52, r);
	c = mix(c, green, iris);
	c = mix(c, vec3(0.05, 0.15, 0.0), limbal);
	c = mix(c, vec3(0.0), pupil);
	c = mix(c, flash.rgb, flash.a);
	ALBEDO = c;
	ROUGHNESS = 0.12;
	SPECULAR = 1.0;
	EMISSION = green * iris * (1.0 - pupil) * (1.0 - limbal) * 2.2 + flash.rgb * flash.a * 0.5;
	if (dissolve > 0.0 && hash(floor(UV * 40.0)) < dissolve) {
		discard;
	}
}
