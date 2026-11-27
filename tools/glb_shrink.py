#!/usr/bin/env python3
"""Shrinks a GLB of Argile Forge for the game: its base color texture down to
--size px as a JPEG, the other textures (metal/roughness) dropped, the
material matte. A 6-9 MB forge model becomes ~100-300 KB.

    python3 -I tools/glb_shrink.py in.glb out.glb [--size 512] [--quality 85]
"""
import argparse
import io
import json
import struct

from PIL import Image


def shrink(src, dest, size=512, quality=85):
    data = open(src, "rb").read()
    n = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20:20 + n])
    binary = data[20 + n + 8:]
    views = doc["bufferViews"]

    def view(i):
        v = views[i]
        return binary[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]]

    keep = {}  # old image index -> its new bytes
    for m in doc.get("materials", []):
        pbr = m.setdefault("pbrMetallicRoughness", {})
        pbr.pop("metallicRoughnessTexture", None)
        pbr["metallicFactor"] = 0.0
        pbr["roughnessFactor"] = 0.9
        for k in ("normalTexture", "occlusionTexture", "emissiveTexture"):
            m.pop(k, None)
        if "baseColorTexture" in pbr:
            img = doc["textures"][pbr["baseColorTexture"]["index"]]["source"]
            if img not in keep:
                im = Image.open(io.BytesIO(view(doc["images"][img]["bufferView"]))).convert("RGB")
                im.thumbnail((size, size), Image.LANCZOS)
                out = io.BytesIO()
                im.save(out, "JPEG", quality=quality, optimize=True)
                keep[img] = out.getvalue()
    # rebuild: images kept in order, textures pointing at them, buffer views repacked
    new_img = {old: i for i, old in enumerate(sorted(keep))}
    new_tex = {}
    textures = []
    for i, t in enumerate(doc.get("textures", [])):
        if t["source"] in new_img:
            new_tex[i] = len(textures)
            textures.append({**t, "source": new_img[t["source"]]})
    for m in doc.get("materials", []):
        ref = m["pbrMetallicRoughness"].get("baseColorTexture")
        if ref:
            ref["index"] = new_tex[ref["index"]]
    image_views = {doc["images"][i]["bufferView"] for i in range(len(doc.get("images", [])))}
    blobs, remap = [], {}
    for i in range(len(views)):
        if i not in image_views:
            remap[i] = len(blobs)
            blobs.append((views[i], view(i)))
    images = []
    for old in sorted(keep):
        images.append({"bufferView": len(blobs), "mimeType": "image/jpeg"})
        blobs.append(({}, keep[old]))
    for a in doc.get("accessors", []):
        if "bufferView" in a:
            a["bufferView"] = remap[a["bufferView"]]
    out_views, body = [], bytearray()
    for v, b in blobs:
        body += b"\0" * (-len(body) % 4)
        nv = {k: v[k] for k in ("byteStride", "target") if k in v}
        out_views.append({"buffer": 0, "byteOffset": len(body), "byteLength": len(b), **nv})
        body += b
    body += b"\0" * (-len(body) % 4)
    doc.update(bufferViews=out_views, images=images, textures=textures, buffers=[{"byteLength": len(body)}])
    if not images:
        for k in ("images", "textures"):
            doc.pop(k)
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    total = 12 + 8 + len(js) + 8 + len(body)
    with open(dest, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(body), 0x004E4942) + body)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("src")
    p.add_argument("dest")
    p.add_argument("--size", type=int, default=512)
    p.add_argument("--quality", type=int, default=85)
    a = p.parse_args()
    shrink(a.src, a.dest, a.size, a.quality)
