shader_type spatial;
render_mode world_vertex_coords, cull_back;
// The octopus mage's skin (game/mage3d.gd): the body and, with `arm` on, a
// tentacle: a tube laid along its Verlet chain (`pts`, world meters, base to
// tip) here, so the script sends 6 points a frame instead of a mesh.
// The skin takes the player's dye (look.hat), lifted so a dark dye still reads
// at night; a warm rim stands in for subsurface light (no SSS in Compatibility).

uniform vec4 dye : source_color = vec4(0.23, 0.16, 0.6, 1.0);
uniform vec4 status = vec4(0.0);  // a status tint (Player.STATUS_FILTERS): rgb its color, a its strength
uniform float hurt = 0.0;  // 1: the flash of a hit, fading
uniform float frost = 0.0;  // 1: frozen, icy and glossy
uniform float quad = 0.0;  // 1: Quad Damage, a purple glow on the rim
uniform float dead = 0.0;  // 1: down, dark and dull
uniform bool arm = false;
uniform vec3 pts[6];
uniform float r0 = 0.14;  // m: the tube's radius at the base
uniform float r1 = 0.012;  // m: at the tip

varying float under;  // 1 on a tentacle's underside: lighter, with suckers
varying float along;  // 0 at a tentacle's base, 1 at its tip
varying vec3 wpos;

vec3 cat(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
	return 0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t);
}

vec3 cat_d(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
	return 0.5 * ((c - a) + 2.0 * (2.0 * a - 5.0 * b + 4.0 * c - d) * t + 3.0 * (3.0 * b - a - 3.0 * c + d) * t * t);
}

void vertex() {
	under = 0.0;
	along = 0.0;
	if (arm) {
		float u = UV.y;
		float f = u * 5.0;
		int i = min(int(f), 4);
		float t = f - float(i);
		vec3 a = pts[max(i - 1, 0)];
		vec3 b = pts[i];
		vec3 c = pts[i + 1];
		vec3 d = pts[min(i + 2, 5)];
		vec3 p = cat(a, b, c, d, t);
		vec3 tan = cat_d(a, b, c, d, t);
		tan = length(tan) > 1e-4 ? normalize(tan) : vec3(1.0, 0.0, 0.0);
		vec3 side = cross(tan, vec3(0.0, 1.0, 0.0));
		side = length(side) > 1e-4 ? normalize(side) : vec3(1.0, 0.0, 0.0);
		vec3 up = cross(side, tan);
		float ang = UV.x * TAU;
		float r = mix(r0, r1, pow(u, 0.75)) * (1.0 + 0.25 * exp(-u * 12.0));  // flared where it leaves the body
		VERTEX = p + side * cos(ang) * r + up * sin(ang) * r * 0.8;  // a bit flat, as it lies
		NORMAL = normalize(side * cos(ang) + up * sin(ang));
		under = smoothstep(0.1, -0.6, sin(ang));
		along = u;
	}
	wpos = VERTEX;
}

void fragment() {
	vec3 c = dye.rgb;
	float v = max(max(c.r, c.g), c.b);
	c = v > 0.001 ? c / v * max(v, 0.6) : vec3(0.6);  // the dye's hue, never darker than 0.6
	float mottle = sin(wpos.x * 31.0 + sin(wpos.z * 17.0)) * sin(wpos.z * 27.0 + wpos.y * 23.0);
	c *= 0.88 + 0.12 * mottle;  // a skin, not plastic
	if (arm) {
		vec3 belly = mix(c, vec3(1.0, 0.82, 0.85), 0.55);
		float row = fract(along * 16.0);
		float cup = smoothstep(0.35, 0.2, length(vec2(row - 0.5, (under - 0.85) * 2.0)));
		c = mix(c, belly * (1.0 - 0.35 * cup), under);  // pale underside, suckers in a row
	}
	c = mix(c, status.rgb * (0.35 + 0.9 * v), status.a);
	vec3 ice = vec3(0.75, 0.9, 1.0);
	c = mix(c, ice, frost * 0.6);
	c *= 1.0 - 0.65 * dead;
	ALBEDO = c;
	ROUGHNESS = mix(0.32, 0.12, frost);  // wet skin, glossier frozen
	SPECULAR = 0.65;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 rim = mix(c, vec3(1.0, 0.55, 0.7), 0.45) * 0.55 * (1.0 - dead);  // light through the skin's edge
	EMISSION = rim * fres + ice * frost * fres * 1.5 + vec3(0.75, 0.3, 1.0) * quad * fres * 2.5
		+ vec3(1.0, 0.25, 0.2) * hurt * (0.6 + fres);
}
