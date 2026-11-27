"""Check .spell bundles against the convention (docs/spells.md, "Bundle format").

Usage: python3 server/check_bundle.py file.spell...   (exit 1 on violations)
"""

import io
import json
import sys
import zipfile

import forge


def check(data: bytes) -> list[str]:
    try:
        z = zipfile.ZipFile(io.BytesIO(data))
        spell = json.loads(z.read("manifest.json"))
    except (zipfile.BadZipFile, KeyError, json.JSONDecodeError) as e:
        return [f"no readable manifest.json: {e}"]
    errors = []
    if spell.get("format") != forge.BUNDLE_FORMAT:
        errors.append(f"format {spell.get('format')} != {forge.BUNDLE_FORMAT}")
    for d in [spell] + forge.bodies(spell.get("emit")):
        errors += [f"{key}: pixel art, no longer drawn" for key in forge.OLD_ART if key in d]
    errors += [f"{name}: unused file" for name in z.namelist() if name != "manifest.json"]
    return errors


if __name__ == "__main__":
    bad = False
    for path in sys.argv[1:]:
        errors = check(open(path, "rb").read())
        bad = bad or bool(errors)
        print(f"{path}: " + ("OK" if not errors else "\n  " + "\n  ".join(errors)))
    sys.exit(1 if bad else 0)
