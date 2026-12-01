// A crowd's skinning (game/monster_crowd.gd): every monster of a look is an
// instance of one MultiMesh, skinned here from a texture of bone matrices,
// a row per baked frame, three texels (a 3x4 matrix's rows) per bone (GPU Gems 3
// ch. 2, "Animated Crowd Rendering"). The mesh carries its bones in CUSTOM0,
// their weights in CUSTOM1; an instance's INSTANCE_CUSTOM: x its move's first
// row, y the frame in it (the nearest row: 30 a second, smoother than the
// skinned bodies' third of the frames, and half the fetches of blending two),
// z the row it blends from, w that blend (1 .. 0), or minus its dissolve; its
// COLOR: the flash.

uniform bool crowd = false;  // a crowd's mesh (else a skinned or unrigged one, flash and dissolve per instance)
uniform sampler2D poses : filter_nearest;

void _crowd_bone(inout vec4 r0, inout vec4 r1, inout vec4 r2, float bone, float w, int a, int from, float blend) {
	if (w <= 0.0) {
		return;
	}
	int x = int(bone) * 3;
	vec4 m0 = texelFetch(poses, ivec2(x, a), 0);
	vec4 m1 = texelFetch(poses, ivec2(x + 1, a), 0);
	vec4 m2 = texelFetch(poses, ivec2(x + 2, a), 0);
	if (blend > 0.0) {
		m0 = mix(m0, texelFetch(poses, ivec2(x, from), 0), blend);
		m1 = mix(m1, texelFetch(poses, ivec2(x + 1, from), 0), blend);
		m2 = mix(m2, texelFetch(poses, ivec2(x + 2, from), 0), blend);
	}
	r0 += m0 * w;
	r1 += m1 * w;
	r2 += m2 * w;
}

// Skins `v` and `n` (the rest pose) as instance data `c` poses them.
void crowd_skin(inout vec3 v, inout vec3 n, vec4 c, vec4 bones, vec4 weights) {
	int a = int(c.x + floor(c.y + 0.5));
	int from = int(c.z);
	float blend = max(c.w, 0.0);
	vec4 r0 = vec4(0.0);
	vec4 r1 = vec4(0.0);
	vec4 r2 = vec4(0.0);
	_crowd_bone(r0, r1, r2, bones.x, weights.x, a, from, blend);
	_crowd_bone(r0, r1, r2, bones.y, weights.y, a, from, blend);
	_crowd_bone(r0, r1, r2, bones.z, weights.z, a, from, blend);
	_crowd_bone(r0, r1, r2, bones.w, weights.w, a, from, blend);
	vec4 p = vec4(v, 1.0);
	v = vec3(dot(r0, p), dot(r1, p), dot(r2, p));
	n = normalize(vec3(dot(r0.xyz, n), dot(r1.xyz, n), dot(r2.xyz, n)));
}
