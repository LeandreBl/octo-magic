"""Rigs a monster the forge made (assets/models/argile/monsters) on the KayKit
medium skeleton, so the KayKit animation library (anims_medium.res) moves it:
the skeleton's joints are moved onto the model's (read off its front view,
see "joints" in assets/models/argile/monsters/prompts.json), each bone turned
by the smallest swing (the animations' rotations stay right), then the mesh is
skinned with Blender's automatic weights. The forge's own rig task is the
other way, when it works.

    blender -b --python tools/rig_monster.py -- model.glb assets/models/kaykit/Skeleton_Minion.glb joints.json out.glb
    python3 tools/glb_shrink.py out.glb assets/models/argile/monsters/<name>.glb

joints.json: {name: [x, z]} in the model's front view (Blender: x right of the
viewer = the monster's left, z up), for pelvis, spine, chest, neck, head_top
and the left limb's shoulder, elbow, wrist, hand, hip, knee, ankle (the right
one mirrored, or given as <name>_r); "extra": bones added for parts the
KayKit skeleton lacks (wings, tails: [name, parent, head, tail, probe], the
left one, mirrored; probe: where its depth is read), no animation moves them:
they hold their part rigid on their parent.
"""
import json
import sys

import bpy
import mathutils
from mathutils.bvhtree import BVHTree

V = mathutils.Vector
KK_HEIGHT = 1.5  # m: the KayKit medium character the feet sizes come from
FOOT, TOES = 0.115, 0.166  # m forward of the ankle at KK_HEIGHT


def nearest_weights(body, arm, power=4.0):
    """Each vertex on its 4 nearest bones (segments), weighted by 1/distance^power."""
    segs = [(b.name, arm.matrix_world @ b.head_local, arm.matrix_world @ b.tail_local)
            for b in arm.data.bones if b.use_deform and not b.name.startswith(("root", "handslot"))]
    groups = {n: body.vertex_groups.get(n) or body.vertex_groups.new(name=n) for n, _, _ in segs}
    for v in body.data.vertices:
        p = body.matrix_world @ v.co
        ds = []
        for n, h, t in segs:
            q, f = mathutils.geometry.intersect_point_line(p, h, t)
            q = h if f < 0 else t if f > 1 else q
            ds.append(((p - q).length + 1e-4, n))
        ds.sort()
        ws = [(n, d ** -power) for d, n in ds[:4]]
        tot = sum(w for _, w in ws)
        for n, w in ws:
            groups[n].add([v.index], w / tot, "REPLACE")


def main():
    model, rig, joints, out = sys.argv[sys.argv.index("--") + 1:]
    j = json.load(open(joints))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=rig)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    for o in [o for o in bpy.data.objects if o.type == "MESH"]:
        bpy.data.objects.remove(o)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=model)
    parts = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    body.parent = None
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in [o for o in bpy.data.objects if o not in before and o != body and o.type != "MESH"]:
        bpy.data.objects.remove(o)
    # the mesh welded (the forge's seams split it: heat weights need it whole)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0005)
    bpy.ops.object.mode_set(mode="OBJECT")
    lift = -min(v.co.z for v in body.data.vertices)  # the forge centers the model: its feet to the ground
    body.location.z = lift
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
    ground = 0.0
    k = max(v.co.z for v in body.data.vertices) / KK_HEIGHT
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())

    def at(name, side=1, probe=None):
        """A joint in 3D: its front-view x, z; its depth halfway through the body
        there (or at `probe`)."""
        key = name + "_r" if side < 0 and isinstance(name, str) and name + "_r" in j else name
        x, z = j[key] if isinstance(key, str) else key
        z += lift
        if side < 0 and key == name:
            x = -x
        if probe:
            return V((x, at(probe, side).y, z))
        hits = []
        for start, d in ((V((x, -10, z)), V((0, 1, 0))), (V((x, 10, z)), V((0, -1, 0)))):
            loc = bvh.ray_cast(start, d)[0]
            if loc:
                hits.append(loc.y)
        return V((x, sum(hits) / len(hits) if hits else 0.0, z))

    pelvis, spine, chest, neck, head = (at(n) for n in ("pelvis", "spine", "chest", "neck", "head_top"))
    bones = {"root": (V((pelvis.x, pelvis.y, ground)), pelvis), "hips": (pelvis, spine),
             "spine": (spine, chest), "chest": (chest, neck), "head": (neck, head)}
    for s, side in (("l", 1), ("r", -1)):
        sh, el, wr, ha = (at(n, side) for n in ("shoulder", "elbow", "wrist", "hand"))
        hp, kn, an = (at(n, side) for n in ("hip", "knee", "ankle"))
        mid = wr.lerp(ha, 0.4)
        ball = V((an.x, an.y - FOOT * k, ground + 0.02 * k))
        bones.update({
            "upperarm." + s: (sh, el), "lowerarm." + s: (el, wr), "wrist." + s: (wr, mid), "hand." + s: (mid, ha),
            "handslot." + s: (ha, ha + V((0, -0.1 * k, 0))),
            "upperleg." + s: (hp, kn), "lowerleg." + s: (kn, an), "foot." + s: (an, ball),
            "toes." + s: (ball, V((an.x, an.y - TOES * k * 2, ground + 0.02 * k))),
        })
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones
    for name, parent, h, t, probe in j.get("extra", []):
        for s, side in (("l", 1), ("r", -1)):
            b = eb.new(name + "." + s)
            b.head, b.tail = V((0, 0, 0)), V((0, 0, 1))
            b.parent = eb[parent]
            bones[b.name] = (at(h, side, probe), at(t, side, probe))
    for b in eb:
        b.use_connect = False
    inv = arm.matrix_world.inverted()  # the joints are in the world, bones in the armature's space
    print("RIG armature at", arm.matrix_world.to_translation(), arm.matrix_world.to_scale())
    for name, (h, t) in bones.items():
        h, t = inv @ h, inv @ t
        b = eb[name]
        rot = b.matrix.to_3x3()
        swing = (b.tail - b.head).normalized().rotation_difference((t - h).normalized()).to_matrix()
        b.matrix = mathutils.Matrix.Translation(h) @ (swing @ rot).to_4x4()
        b.length = max((t - h).length, 0.01)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    for o in (arm, body):
        o.scale = (10, 10, 10)  # heat weighting fails on small models
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    for o in (arm, body):
        o.scale = (1, 1, 1)
    body.matrix_parent_inverse.identity()
    used = {x.group for v in body.data.vertices for x in v.groups}
    if not used:  # heat weighting found no solution (meshes crossing themselves): by distance to the bones
        print("RIG heat weighting failed: weights by distance")
        nearest_weights(body, arm)
        used = {x.group for v in body.data.vertices for x in v.groups}
    print("RIG empty groups:", [g.name for g in body.vertex_groups if g.index not in used])
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animations=False, export_skins=True,
                              export_yup=True, use_selection=False)


main()
