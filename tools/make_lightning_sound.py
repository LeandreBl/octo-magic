"""Synthesizes Fulmen's sounds (assets/spells/lightning.ogg, its loop, and
lightning_start.ogg, the crack as the channel opens): an electric arc in the
open air, dry - no room, no tail longer than a few ms - unlike recordings.
The arc: noise gated by a 100 Hz high-voltage hum (an arc fires on each
half-cycle of the mains), its strength wandering, over dense sharp snaps.
Needs numpy and ffmpeg. Usage: python3 tools/make_lightning_sound.py
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

RATE = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "spells")
rng = np.random.default_rng(560)


def onepole(x, a):
    """Low-pass, a in (0, 1]: the higher, the brighter."""
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc += (v - acc) * a
        y[i] = acc
    return y


def smooth_random(n, per_s, lo, hi):
    """A slowly wandering value in [lo, hi], per_s new targets a second."""
    k = max(2, int(n / RATE * per_s) + 2)
    pts = rng.uniform(lo, hi, k)
    return np.interp(np.arange(n), np.linspace(0, n, k), pts)


def snaps(n, per_s, scale):
    """Sharp dry clicks: a few ms of bright noise, heavy-tailed loudness."""
    out = np.zeros(n)
    for _ in range(rng.poisson(n / RATE * per_s)):
        at = rng.integers(0, n)
        length = int(RATE * rng.uniform(0.002, 0.008))
        env = np.exp(-np.arange(length) / (length / 5))
        burst = rng.uniform(-1, 1, length) * env * min(1.0, rng.pareto(2.5) * 0.4 + 0.1) * scale
        end = min(n, at + length)
        out[at:end] += burst[: end - at]
    return out


def arc(seconds):
    n = int(RATE * seconds)
    t = np.arange(n) / RATE
    noise = rng.uniform(-1, 1, n)
    bright = noise - onepole(noise, 0.08)  # high-passed hiss
    # Arc firing each half-cycle of 50 Hz: sharp pulses, their phase jittering.
    phase = 2 * np.pi * 100 * t + np.cumsum(rng.normal(0, 0.02, n))
    gate = np.maximum(0.0, np.cos(phase)) ** 6
    hum = np.tanh(3 * np.sin(phase / 2) + 1.5 * np.sin(phase)) * 0.3  # buzzy, odd and even harmonics
    strength = smooth_random(n, 12, 0.35, 1.0)  # the arc flickers
    s = (bright * (0.05 + gate) * 0.9 + hum) * strength
    s += snaps(n, 70, 0.8) + snaps(n, 6, 1.6)
    return s


def looped(s, fade):
    """The tail crossfaded (equal power) into the head: seamless loop."""
    f = int(RATE * fade)
    k = np.linspace(0, 1, f)
    head = s[:f] * np.sin(k * np.pi / 2) + s[-f:] * np.cos(k * np.pi / 2)
    return np.concatenate([head, s[f:-f]])


def crack():
    n = int(RATE * 0.35)
    t = np.arange(n) / RATE
    noise = rng.uniform(-1, 1, n)
    s = noise * np.exp(-t / 0.012) * 1.6  # the crack: broadband, 12 ms
    s += np.sin(2 * np.pi * 70 * t * (1 - t)) * np.exp(-t / 0.03) * 0.8  # its punch
    s += arc(0.35) * np.exp(-t / 0.08) * 0.8  # the arc taking hold
    return s


def write(name, s, gain_db):
    s = np.tanh(s / np.percentile(np.abs(s), 99.9))  # snaps soft-clipped, the arc's body kept loud
    s = s / np.max(np.abs(s)) * 10 ** (gain_db / 20)
    with tempfile.NamedTemporaryFile(suffix=".wav") as f:
        with wave.open(f.name, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes((s * 32767).astype("<i2").tobytes())
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", f.name, "-ar", "22050",
                        "-c:a", "libvorbis", "-q:a", "5", os.path.join(OUT, name)], check=True)


write("lightning.ogg", looped(arc(4.0), 0.3), -10.0)
write("lightning_start.ogg", crack(), -1.0)
