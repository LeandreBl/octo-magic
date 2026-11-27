#!/usr/bin/env python3
"""Argile Forge (https://argile-forge.fr) client: images and 3D models for the game.

The forge runs tasks (text-to-image, image-to-3d, text-to-3d, rig, animate...)
on its remote workers; this logs in with its access code, starts a task,
waits for it and downloads what it made.

    ARGILE_PASSWORD_FILE=path python3 tools/argile.py image "a wizard staff" out_dir [--count 4]
    ARGILE_PASSWORD_FILE=path python3 tools/argile.py model image.png out.glb [--kind prop] [--faces 8000]
    ARGILE_PASSWORD_FILE=path python3 tools/argile.py text3d "a wizard staff" out.glb [--kind prop]
    ARGILE_PASSWORD_FILE=path python3 tools/argile.py forge "a wizard staff" out.glb  (image, then model)
    ARGILE_PASSWORD_FILE=path python3 tools/argile.py get <task id> out.glb  (waits for a started task, downloads its model)
    ARGILE_PASSWORD_FILE=path python3 tools/argile.py animate <model task id> out.glb --rig snake --clips snake_idle,snake_slither
      (rigs a model the forge made, then bakes clips of its library on it: GET /api/v1/animations lists them)

The access code is read from ARGILE_PASSWORD_FILE (never passed on the command line).
"""
import argparse
import http.cookiejar
import json
import mimetypes
import os
import sys
import time
import urllib.error
import urllib.request
import uuid

SITE = "https://argile-forge.fr"
API = SITE + "/api/v1"
POLL = 5.0  # s between two looks at a running task
TIMEOUT = 7200.0  # s: a task still queued or running after that is given up (the queue is shared)


class Forge:
    def __init__(self):
        self.op = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
        with open(os.environ["ARGILE_PASSWORD_FILE"]) as f:
            self.call("POST", "/auth/login", {"password": f.read().strip(), "remember": True})

    def _open(self, req, timeout=60):
        req.add_header("User-Agent", "octo-magic-tools")
        try:
            with self.op.open(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            sys.exit(f"argile: {req.get_method()} {req.full_url}: {e.code} {e.read().decode()[:300]}")

    def call(self, method, path, body=None, headers=None):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(API + path, data=data, method=method,
                                     headers={"Content-Type": "application/json", **(headers or {})})
        out = self._open(req)
        return json.loads(out) if out else None

    def upload(self, path):
        """A local file to the forge: its upload record (url...)."""
        boundary = uuid.uuid4().hex
        name = os.path.basename(path)
        with open(path, "rb") as f:
            payload = f.read()
        body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"{name}\"\r\n"
                f"Content-Type: {mimetypes.guess_type(name)[0] or 'application/octet-stream'}\r\n\r\n").encode()
        body += payload + f"\r\n--{boundary}--\r\n".encode()
        req = urllib.request.Request(API + "/uploads", data=body, method="POST",
                                     headers={"Content-Type": f"multipart/form-data; boundary={boundary}"})
        return json.loads(self._open(req, 300))

    def start(self, task):
        return self.call("POST", "/tasks", task, {"Idempotency-Key": uuid.uuid4().hex})

    def run(self, task):
        """Starts a task, waits for it: its outputs."""
        return self.wait(self.start(task))

    def wait(self, t):
        """Waits for a started task: its outputs."""
        start = time.time()
        while t["status"] not in ("SUCCEEDED", "FAILED", "CANCELED"):
            if time.time() - start > TIMEOUT:
                sys.exit(f"argile: task {t['id']} still {t['status']} after {TIMEOUT:.0f} s")
            time.sleep(POLL)
            t = self.call("GET", "/tasks/" + t["id"])
            print(f"  {t['id']} {t['status']} {t.get('progress', 0)}% {t.get('stage') or ''}", file=sys.stderr)
        if t["status"] != "SUCCEEDED":
            sys.exit(f"argile: task {t['id']} {t['status']}: {t.get('error')}")
        print(f"argile: task {t['id']} done", file=sys.stderr)
        return t["outputs"]

    def download(self, url, dest):
        os.makedirs(os.path.dirname(os.path.abspath(dest)), exist_ok=True)
        with open(dest, "wb") as f:
            f.write(self._open(urllib.request.Request(SITE + url), 300))
        return dest


MESH = {"quality": "standard", "should_texture": True, "texture_size": 2048, "topology": "triangle",
        "remove_background": "auto", "pose_mode": "", "enhance": False, "complete_views": False,
        "batch": None, "advanced": None, "compute_provider": "modal"}


def mesh_params(a):
    """Game-ready: a low face count when asked (the web build draws hundreds of them)."""
    return {**MESH, "seed": a.seed, "asset_kind": a.kind, "target_polycount": a.faces,
            "low_poly": a.faces <= 20000, "low_poly_faces": a.faces, "low_poly_flat": False}


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    i = sub.add_parser("image", help="text to images (PNG files in out_dir)")
    i.add_argument("prompt")
    i.add_argument("out_dir")
    i.add_argument("--count", type=int, default=4)
    i.add_argument("--aspect", default="1:1")
    i.add_argument("--for-3d", action="store_true", help="isolated object on white, ready for image-to-3d")
    i.add_argument("--pose", default="", help="a-pose or t-pose (characters to rig)")
    g = sub.add_parser("get", help="wait for a task started earlier, download its model")
    g.add_argument("source", help="the task id")
    g.add_argument("out")
    an = sub.add_parser("animate", help="rig a model task, then animate it: a GLB with its clips")
    an.add_argument("source", help="the id of the forge task that made the model")
    an.add_argument("out")
    an.add_argument("--rig", default="humanoid", help="humanoid, quadruped, bird, snake, spider, floater, slime...")
    an.add_argument("--height", type=float, default=0.0, help="m (0: the forge's default for the rig)")
    an.add_argument("--clips", required=True, help="comma-separated clip ids")
    for name, help_ in (("model", "image to a GLB"), ("text3d", "text to a GLB"),
                        ("forge", "text to an image, then that image to a GLB (the best shapes)")):
        m = sub.add_parser(name, help=help_)
        m.add_argument("source", help="the image file" if name == "model" else "the prompt")
        m.add_argument("out")
        m.add_argument("--kind", default="prop", help="prop, creature, character...")
        m.add_argument("--faces", type=int, default=8000)
        m.add_argument("--pose", default="", help="a-pose or t-pose (characters to rig)")
    for s in sub.choices.values():
        s.add_argument("--seed", type=int, default=int(time.time()) % 2**31)
    a = p.parse_args()
    forge = Forge()
    if a.cmd == "image":
        out = forge.run({"type": "text-to-image", "name": a.prompt[:60], "params": {
            "prompt": a.prompt, "count": a.count, "aspect_ratio": a.aspect, "seed": a.seed, "style": "none",
            "pose_mode": a.pose, "for_3d": a.for_3d, "asset_kind": "auto", "compute_provider": "modal"}, "inputs": {}})
        for k, url in enumerate(out["image_urls"]):
            print(forge.download(url, os.path.join(a.out_dir, f"{k}.png")))
        return
    if a.cmd == "get":
        out = forge.wait(forge.call("GET", "/tasks/" + a.source))
        print(forge.download(out["model_urls"]["glb"], a.out))
        return
    if a.cmd == "animate":
        rig = {"height_meters": a.height or 1.7, "fingers": False} if a.rig == "humanoid" else \
            {"rig_type": a.rig, **({"height_meters": a.height} if a.height else {})}
        rig["compute_provider"] = "modal"  # the default (runpod) may be off
        t = forge.start({"type": "rig", "name": os.path.basename(a.out) + " (rig)", "inputs": {"model": {"task_id": a.source}},
                         "params": rig, "parent_id": a.source})
        forge.wait(t)
        out = forge.run({"type": "animate", "name": os.path.basename(a.out), "inputs": {"model": {"task_id": t["id"]}},
                         "params": {"action_ids": a.clips.split(","), "fps": 30, "in_place": True, "formats": ["glb"],
                                    "armature_only": False, "compute_provider": "modal"}, "parent_id": t["id"]})
        print(forge.download(out["model_urls"]["glb"], a.out))
        return
    if a.cmd == "model":
        up = forge.upload(a.source)
        task = {"type": "image-to-3d", "inputs": {"image": up.get("ref") or {"url": up["url"]}}}
    elif a.cmd == "forge":  # the image first (kept beside the model), then the model from it
        t = forge.start({"type": "text-to-image", "name": a.source[:60], "params": {
            "prompt": a.source, "count": 1, "aspect_ratio": "1:1", "seed": a.seed, "style": "none",
            "pose_mode": a.pose, "for_3d": True, "asset_kind": a.kind, "compute_provider": "modal"}, "inputs": {}})
        forge.download(forge.wait(t)["image_urls"][0], os.path.splitext(a.out)[0] + ".png")
        task = {"type": "image-to-3d", "inputs": {"image": {"task_id": t["id"], "image_index": 0}}}
    else:
        task = {"type": "text-to-3d", "inputs": {}}
    task["name"] = os.path.basename(a.out)
    task["params"] = mesh_params(a) | ({"prompt": a.source} if a.cmd == "text3d" else {})
    out = forge.run(task)
    print(forge.download(out["model_urls"]["glb"], a.out))


if __name__ == "__main__":
    main()
