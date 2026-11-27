#!/usr/bin/env python3
"""Shrinks the textures inside a GLB (the Argile Forge returns 2048 px PNGs, ~6 MB a model).

    python3 tools/shrink_glb.py in.glb out.glb [--size 512]

Every embedded image is resized to at most --size px (the metal/roughness map
to half of it) and written beside out.glb as out_<n>.jpg (the forge's
materials are opaque), the GLB pointing to it: Godot would extract embedded images
anyway, a second copy. The geometry is copied as is.
"""
import argparse
import io
import json
import os
import struct

from PIL import Image


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("src")
    p.add_argument("out")
    p.add_argument("--size", type=int, default=512)
    a = p.parse_args()
    data = open(a.src, "rb").read()
    n = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20:20 + n])
    bin_ = data[20 + n + 8:]
    small = set()  # textures only read as metal/roughness/occlusion: half the size
    for m in doc.get("materials", []):
        pbr = m.get("pbrMetallicRoughness", {})
        for t in [pbr.get("metallicRoughnessTexture"), m.get("occlusionTexture")]:
            if t:
                small.add(doc["textures"][t["index"]]["source"])
    images = {img["bufferView"]: (i, img) for i, img in enumerate(doc.get("images", []))}
    out = bytearray()
    views = []  # the views kept (geometry), renumbered
    renum = {}
    stem = os.path.splitext(a.out)[0]
    for v, bv in enumerate(doc["bufferViews"]):
        chunk = bin_[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]]
        if v in images:
            i, img = images[v]
            im = Image.open(io.BytesIO(chunk))
            size = a.size // 2 if i in small else a.size
            if max(im.size) > size:
                im = im.resize((size, size * im.height // im.width), Image.LANCZOS)
            name = f"{stem}_{i}.jpg"
            im.convert("RGB").save(name, "JPEG", quality=88)
            del img["bufferView"]
            img["uri"] = os.path.basename(name)
            img["mimeType"] = "image/jpeg"
            continue
        while len(out) % 4:
            out.append(0)
        bv["byteOffset"] = len(out)
        out += chunk
        renum[v] = len(views)
        views.append(bv)
    doc["bufferViews"] = views
    for acc in doc.get("accessors", []):
        if "bufferView" in acc:
            acc["bufferView"] = renum[acc["bufferView"]]
    while len(out) % 4:
        out.append(0)
    doc["buffers"] = [{"byteLength": len(out)}]
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    with open(a.out, "wb") as f:
        f.write(b"glTF" + struct.pack("<II", 2, 12 + 8 + len(js) + 8 + len(out)))
        f.write(struct.pack("<I", len(js)) + b"JSON" + js)
        f.write(struct.pack("<I", len(out)) + b"BIN\x00" + bytes(out))


if __name__ == "__main__":
    main()
