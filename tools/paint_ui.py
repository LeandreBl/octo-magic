#!/usr/bin/env python3
"""Paints the UI frames (assets/ui/<id>.png) with GPT image generation, through
the owner's logged-in Codex CLI (like tools/paint_icons.py), then scales each down
for ui/theme.gd's StyleBoxTextures.

    python3 tools/paint_ui.py [id ...]       paint (default: every piece of assets/ui/prompts.json), then cut
    python3 tools/paint_ui.py --cut [id ...] only cut again the paintings kept in /tmp/ui_gen

Each painting is cropped to the piece and scaled down to WIDTH[id] px: ui/theme.gd
9-slices it, its corners CORNER (20 %) of its width, the rest stretched (the
prompts keep the sides plain).
"""
import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = "/tmp/ui_gen"
AT_ONCE = 3
CODEX = os.path.expanduser("~/.local/bin/codex")
WIDTH = {"panel": 160, "button": 110, "primary": 110, "card": 130, "slot": 96, "well": 96, "divider": 420,
         "title_bg": 1600}


def paint(d, i):
    big = os.path.join(WORK, i + ".png")
    prompt = f"Use your image generation tool to create {d['pieces'][i]}. {d['style']} Save it as {big}"
    with open(os.path.join(WORK, i + ".log"), "w") as log:
        subprocess.run(["timeout", "500", CODEX, "exec", "--skip-git-repo-check", "-s", "workspace-write", prompt],
                       stdout=log, stderr=log, stdin=subprocess.DEVNULL, cwd=WORK)
    if not os.path.exists(big):
        print(i, "FAILED, see", os.path.join(WORK, i + ".log"), flush=True)
        return
    cut(i)
    print("ok", i, flush=True)


def cut(i):
    im = Image.open(os.path.join(WORK, i + ".png")).convert("RGBA")
    width = WIDTH[i]
    if i != "title_bg":
        box = im.getchannel("A").point(lambda a: 255 if a > 24 else 0).getbbox()
        im = im.crop(box) if box else im
    im = im.resize((width, round(im.height * width / im.width)), Image.LANCZOS)
    if i == "title_bg":  # opaque, large: a JPEG
        im.convert("RGB").save(os.path.join(ROOT, "assets/ui", i + ".jpg"), quality=88)
    else:
        im.save(os.path.join(ROOT, "assets/ui", i + ".png"), optimize=True)


def main():
    args = sys.argv[1:]
    only_cut = "--cut" in args
    args = [a for a in args if a != "--cut"]
    d = json.load(open(os.path.join(ROOT, "assets/ui/prompts.json")))
    ids = args or list(d["pieces"])
    os.makedirs(WORK, exist_ok=True)
    if only_cut:
        for i in ids:
            cut(i)
        return
    with ThreadPoolExecutor(AT_ONCE) as ex:
        list(ex.map(lambda i: paint(d, i), ids))


if __name__ == "__main__":
    main()
