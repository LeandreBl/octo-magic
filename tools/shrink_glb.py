#!/usr/bin/env python3
"""Shrinks the textures inside a GLB (the Argile Forge returns 2048 px PNGs, ~6 MB a model).

    python3 tools/shrink_glb.py in.glb out.glb [--size 512]

Every embedded image is resized to at most --size px (the metal/roughness map
to half of it) and stored as JPEG, or PNG when it has transparency. The
geometry is copied as is.
"""
import argparse
import io
import json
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
    for v, bv in enumerate(doc["bufferViews"]):
        chunk = bin_[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]]
        if v in images:
            i, img = images[v]
            im = Image.open(io.BytesIO(chunk))
            size = a.size // 2 if i in small else a.size
            if max(im.size) > size:
                im = im.resize((size, size * im.height // im.width), Image.LANCZOS)
            buf = io.BytesIO()
            if im.mode in ("RGBA", "LA") and im.getextrema()[-1][0] < 255:
                im.save(buf, "PNG", optimize=True)
                img["mimeType"] = "image/png"
            else:
                im.convert("RGB").save(buf, "JPEG", quality=88)
                img["mimeType"] = "image/jpeg"
            chunk = buf.getvalue()
        while len(out) % 4:
            out.append(0)
        bv["byteOffset"] = len(out)
        bv["byteLength"] = len(chunk)
        out += chunk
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
