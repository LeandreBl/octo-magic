#!/usr/bin/env python3
"""The 3D ground's data texture: ground.png's colors sorted into what the
ground shader paints (game/map3d.gd). R = cobbled path or stone floor,
G = bare dirt, B = flowers; half ground.png's size, smoothed so the edges
blend. Run again whenever ground.png changes:
    python3 tools/ground_mask.py
"""
from pathlib import Path

import json

from PIL import Image, ImageDraw, ImageFilter

MAP = Path(__file__).resolve().parent.parent / "assets/maps/graveyard"
MIN_PATH = 1500  # half-res px: a smaller blue patch is a tomb, a wall or mist, not a path
MIN_DIRT = 60
LAMP_GLOW = 26  # half-res px: a lamp's painted glow is not dirt nor flowers


def classify(rgb):
    r, g, b = rgb
    lum = (r + g + b) / 3
    path = (b > max(r, g) + 22 and lum > 50) or (r > 110 and g > 75 and b > 40 and lum > 85)  # blue-grey cobbles, or lit by a lamp
    flower = r > 70 and r > 1.6 * g and r > 1.4 * b
    dirt = not flower and not path and r > g + 6 and r >= b - 4 and 30 < lum < 100
    return path, dirt, flower


def big_only(band, least):
    """band with its white blobs smaller than least px dropped."""
    w, h = band.size
    px = bytearray(band.tobytes())
    seen = bytearray(w * h)
    for start in range(w * h):
        if px[start] < 128 or seen[start]:
            continue
        blob, todo = [], [start]
        seen[start] = 1
        while todo:
            i = todo.pop()
            blob.append(i)
            x, y = i % w, i // w
            for n in (i - 1 if x else -1, i + 1 if x < w - 1 else -1, i - w if y else -1, i + w if y < h - 1 else -1):
                if n >= 0 and not seen[n] and px[n] >= 128:
                    seen[n] = 1
                    todo.append(n)
        if len(blob) < least:
            for i in blob:
                px[i] = 0
    return Image.frombytes("L", band.size, bytes(px))


def main():
    src = Image.open(MAP / "ground.png").convert("RGB")
    small = src.resize((src.width // 2, src.height // 2), Image.BOX)
    bands = [Image.new("L", small.size) for _ in range(3)]
    for k, band in enumerate(bands):
        band.putdata([255 if c[k] else 0 for c in map(classify, small.get_flattened_data())])
    path, dirt, flower = bands
    path = path.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.MinFilter(5))  # fills the cobbles' dark joints
    path = big_only(path.filter(ImageFilter.MinFilter(7)).filter(ImageFilter.MaxFilter(7)), MIN_PATH)
    dirt = big_only(dirt.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.MinFilter(3)), MIN_DIRT)
    flower = flower.filter(ImageFilter.GaussianBlur(3)).point(lambda v: 255 if v > 25 else 0)
    data = json.loads((MAP / "map.json").read_text())
    ImageDraw.Draw(path).polygon([(x / 2, y / 2) for x, y in max(data["polygons"], key=len)], fill=0)  # out of bounds: the 3D walls and woods stand there
    for x, y in data["lamps"]:
        for band in (dirt, flower):
            ImageDraw.Draw(band).ellipse([x / 2 - LAMP_GLOW, y / 2 - LAMP_GLOW, x / 2 + LAMP_GLOW, y / 2 + LAMP_GLOW], fill=0)
    Image.merge("RGB", [b.filter(ImageFilter.GaussianBlur(3)) for b in (path, dirt, flower)]).save(MAP / "ground_mask.png", optimize=True)


if __name__ == "__main__":
    main()
