shader_type spatial;
render_mode world_vertex_coords, cull_back;
// The octopus mage's skin (game/mage3d.gd): the painted body (its Argile
// model's texture, `tex`) and, with `arm` on, a tentacle: a tube laid along
// its Verlet chain (`pts`, world meters, base to tip) here, so the script sends
// 6 points a frame instead of a mesh; the tube is painted to match the body
// (its skin color, lighter spots, pale suckers underneath).
// The player's dye (look.hat) turns the violet of the skin's paint to its hue
// (the body's vertex color says where the skin is: red 1); the hat and the
// robe take `cloth` the same way, whatever the dye; the gold, the amber eyes
// and the cyan gem keep theirs.

uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec4 dye : source_color = vec4(0.23, 0.16, 0.6, 1.0);
uniform vec4 cloth : source_color = vec4(0.23, 0.16, 0.6, 1.0);  // the hat's and the robe's
uniform float base_hue = 0.72;  // the paint's violet: turned to the dye's hue
uniform vec3 skin_paint : source_color = vec3(0.3, 0.25, 0.7);  // the body's skin as painted, for the arms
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
varying float skin;  // 1 the octopus's skin (dyed), 0 its clothes

vec3 cat(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
	return 0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t);
}

vec3 cat_d(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
	return 0.5 * ((c - a) + 2.0 * (2.0 * a - 5.0 * b + 4.0 * c - d) * t + 3.0 * (3.0 * b - a - 3.0 * c + d) * t * t);
}

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

// The paint's violets and blues in the dye: hue turned, saturation and value
// following the dye's (a grey or white dye greys it), never too dark to read.
vec3 dyed(vec3 c, vec3 to) {
	vec3 h = rgb2hsv(c);
	vec3 d = rgb2hsv(to);
	float off = fract(h.x - base_hue + 0.5) - 0.5;  // how far from the violet, signed
	float m = smoothstep(0.16, 0.1, abs(off)) * smoothstep(0.08, 0.2, h.y);
	vec3 o = vec3(fract(d.x + off * 0.3),  // skin and robe kept apart, a little
		 h.y * clamp(d.y / 0.7, 0.0, 1.15) * 0.78, h.z * 1.12 * clamp(mix(1.0, d.z / 0.6, 0.5), 0.75, 1.35));  // softer than the raw paint under the blue moonlight
	return mix(c, hsv2rgb(o), m);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	under = 0.0;
	along = 0.0;
	skin = arm ? 1.0 : COLOR.r;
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
	vec3 c;
	if (arm) {
		// Painted like the body: its skin, darker along the top, lighter
		// spots scattered down the arm, a pale belly with a row of suckers.
		c = skin_paint;
		vec2 cell = vec2(along * 14.0, UV.x * 4.0);
		vec2 id = floor(cell);
		vec2 q = fract(cell) - 0.5 + (vec2(hash(id), hash(id + 7.3)) - 0.5) * 0.5;
		float spot = smoothstep(0.24, 0.16, length(q * vec2(1.0, 1.6))) * step(0.45, hash(id + 3.1)) * (1.0 - under);
		c = mix(c, c * vec3(1.15, 1.35, 1.6) + 0.06, spot * 0.8);
		c *= mix(0.8, 1.05, smoothstep(0.0, 0.7, under + 0.35));
		vec3 belly = mix(c, vec3(0.95, 0.78, 0.82), 0.5);
		float row = fract(along * 16.0);
		float rim_cup = smoothstep(0.38, 0.3, length(vec2(row - 0.5, (under - 0.85) * 2.0)));
		float cup = smoothstep(0.26, 0.16, length(vec2(row - 0.5, (under - 0.85) * 2.0)));
		belly = mix(belly, vec3(1.0, 0.88, 0.9), rim_cup * 0.6);
		c = mix(c, belly * (1.0 - 0.45 * cup), under);
		c *= 1.0 - 0.25 * smoothstep(0.6, 1.0, along);  // the tip darker, as painted ends
		c = dyed(c, dye.rgb);
	} else {
		c = texture(tex, UV).rgb;
		c = mix(dyed(c, cloth.rgb), dyed(c, dye.rgb), skin);
	}
	float v = max(max(c.r, c.g), c.b);
	c = mix(c, status.rgb * (0.35 + 0.9 * v), status.a);
	vec3 ice = vec3(0.75, 0.9, 1.0);
	c = mix(c, ice, frost * 0.6);
	c *= 1.0 - 0.65 * dead;
	ALBEDO = c;
	ROUGHNESS = mix(arm ? 0.45 : 0.7, 0.12, frost);  // painted, a little wet on the arms; glossy frozen
	SPECULAR = arm ? 0.55 : 0.4;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 rim = mix(c, vec3(1.0, 0.6, 0.75), 0.4) * 0.5 * (1.0 - dead);  // light through the skin's edge
	vec3 moon = vec3(0.45, 0.55, 0.9) * (1.0 - dead);  // a moonlit edge (as monster.gdshader's edge_glow): pops off the dark ground
	EMISSION = rim * fres + moon * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0) * 0.6 + c * 0.25 * (1.0 - dead) + ice * frost * fres * 1.5 + vec3(0.75, 0.3, 1.0) * quad * fres * 2.5
		+ vec3(1.0, 0.25, 0.2) * hurt * (0.6 + fres);
}
