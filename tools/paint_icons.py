#!/usr/bin/env python3
"""Paints the UI icons (assets/icons/<id>.png, 256 px, transparent) with GPT image
generation, through the owner's logged-in Codex CLI (no API key).

    python3 tools/paint_icons.py [id ...]     (default: every icon of assets/icons/prompts.json)

Each icon is its subject in prompts.json "icons" + the shared "style" (one
coherent set: same framing, same light). The full-size painting is kept in
/tmp/icons_gen/<id>.png. The spell icons (spell/spell_icon.gd) and google.png
(the brand mark, as is) are not made here.
"""
import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = "/tmp/icons_gen"
SIZE = 256  # px written
AT_ONCE = 3  # paintings at once: the subscription's limits
CODEX = os.path.expanduser("~/.local/bin/codex")


def paint(d, i):
    big = os.path.join(WORK, i + ".png")
    prompt = f"Use your image generation tool to create {d['icons'][i]}. {d['style']} Save it as {big}"
    with open(os.path.join(WORK, i + ".log"), "w") as log:
        subprocess.run(["timeout", "400", CODEX, "exec", "--skip-git-repo-check", "-s", "workspace-write", prompt],
                       stdout=log, stderr=log, stdin=subprocess.DEVNULL, cwd=WORK)
    if not os.path.exists(big):
        print(i, "FAILED, see", os.path.join(WORK, i + ".log"), flush=True)
        return
    shrink(big, os.path.join(ROOT, "assets/icons", i + ".png"))
    print("ok", i, flush=True)


def shrink(src, dest):
    """The painting cropped to its subject (a small margin), square, SIZE px."""
    im = Image.open(src).convert("RGBA")
    box = im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox() or (0, 0, im.width, im.height)
    side = int(max(box[2] - box[0], box[3] - box[1]) * 1.06)
    cx, cy = (box[0] + box[2]) // 2, (box[1] + box[3]) // 2
    sq = Image.new("RGBA", (side, side))
    sq.paste(im.crop((cx - side // 2, cy - side // 2, cx - side // 2 + side, cy - side // 2 + side)))
    sq.resize((SIZE, SIZE), Image.LANCZOS).save(dest, optimize=True)


def main():
    d = json.load(open(os.path.join(ROOT, "assets/icons/prompts.json")))
    ids = sys.argv[1:] or list(d["icons"])
    os.makedirs(WORK, exist_ok=True)
    with ThreadPoolExecutor(AT_ONCE) as ex:
        list(ex.map(lambda i: paint(d, i), ids))


if __name__ == "__main__":
    main()
