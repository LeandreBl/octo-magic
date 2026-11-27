#!/usr/bin/env python3
"""Shrinks a GLB for the game: its base color textures resized to --size px
(JPEG), its other maps (normal, metal/roughness...) dropped to 4 px stubs (the
game's shaders only sample the color). The forge's GLBs are ~6 MB with 2048 px
maps; the web build downloads every model.

    python3 tools/glb_shrink.py in.glb out.glb [--size 512]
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
    jlen, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20 + jlen])
    blen, = struct.unpack_from("<I", data, 20 + jlen)
    bin_ = data[28 + jlen:28 + jlen + blen]
    color = set()  # images used as a base color
    for m in doc.get("materials", []):
        t = m.get("pbrMetallicRoughness", {}).get("baseColorTexture")
        if t:
            color.add(doc["textures"][t["index"]]["source"])
    images = {im["bufferView"]: (k, im) for k, im in enumerate(doc.get("images", [])) if "bufferView" in im}
    out = bytearray()
    for v, view in enumerate(doc["bufferViews"]):
        chunk = bin_[view.get("byteOffset", 0):view.get("byteOffset", 0) + view["byteLength"]]
        if v in images:
            k, im = images[v]
            img = Image.open(io.BytesIO(chunk)).convert("RGB")
            img = img.resize((a.size, a.size) if k in color else (4, 4), Image.LANCZOS)
            buf = io.BytesIO()
            img.save(buf, "JPEG", quality=88)
            chunk = buf.getvalue()
            im["mimeType"] = "image/jpeg"
        out += b"\0" * (-len(out) % 4)
        view["byteOffset"] = len(out)
        view["byteLength"] = len(chunk)
        out += chunk
    out += b"\0" * (-len(out) % 4)
    doc["buffers"] = [{"byteLength": len(out)}]
    j = json.dumps(doc, separators=(",", ":")).encode()
    j += b" " * (-len(j) % 4)
    with open(a.out, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(j) + 8 + len(out)))
        f.write(struct.pack("<II", len(j), 0x4E4F534A) + j)
        f.write(struct.pack("<II", len(out), 0x004E4942) + bytes(out))


if __name__ == "__main__":
    main()
