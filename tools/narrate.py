"""Voices the intro's lines (assets/intro/lines.json) with ElevenLabs:
assets/intro/<lang>/<id>.mp3. Key file: ELEVENLABS_KEY_FILE, or the env
ELEVENLABS_API_KEY.
    python3 tools/narrate.py [id ...]   # only these lines (default: all)
"""
import json
import os
import sys
import urllib.request

DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "intro")
VOICES = {"fr": "UBXZKOKbt62aLQHhc1Jm", "en": "JBFqnCBsd6RMkjVDRZzb"}  # François Louis (deep, poised), George (storyteller)
MODEL = "eleven_multilingual_v2"
SETTINGS = {"stability": 0.55, "similarity_boost": 0.8, "style": 0.35}


def key():
    path = os.environ.get("ELEVENLABS_KEY_FILE")
    return open(path).read().strip() if path else os.environ["ELEVENLABS_API_KEY"]


def say(k, voice, lang, text, out):
    req = urllib.request.Request(
        f"https://api.elevenlabs.io/v1/text-to-speech/{voice}?output_format=mp3_44100_128",
        data=json.dumps({"text": text, "model_id": MODEL, "language_code": lang, "voice_settings": SETTINGS}).encode(),
        headers={"xi-api-key": k, "Content-Type": "application/json"})
    with urllib.request.urlopen(req) as r, open(out, "wb") as f:
        f.write(r.read())


def main():
    k = key()
    lines = json.load(open(os.path.join(DIR, "lines.json"), encoding="utf-8"))
    for line in lines:
        if sys.argv[1:] and line["id"] not in sys.argv[1:]:
            continue
        for lang, voice in VOICES.items():
            os.makedirs(os.path.join(DIR, lang), exist_ok=True)
            out = os.path.join(DIR, lang, line["id"] + ".mp3")
            say(k, voice, lang, line[lang], out)
            print(out, line[lang])


if __name__ == "__main__":
    main()
