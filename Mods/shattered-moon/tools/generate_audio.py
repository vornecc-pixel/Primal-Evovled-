"""Rebuild this mod's original, dependency-free PCM audio assets."""
from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "assets" / "audio"
RATE = 22050


def write_mono(name: str, samples: list[float]) -> None:
    ROOT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(ROOT / name), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))


def theme() -> None:
    duration = 32.0
    count = int(RATE * duration)
    notes = (55.0, 82.5, 110.0, 165.0, 220.0)
    result = []
    for i in range(count):
        t = i / RATE
        # All oscillators make an integer number of cycles in 32 seconds, so
        # the loop boundary is continuous. Slow amplitude drift gives it motion.
        slow = 0.78 + 0.22 * math.sin(2 * math.pi * t / 32.0)
        tone = sum(math.sin(2 * math.pi * f * t + p) / (n + 1) for n, (f, p) in enumerate(zip(notes, (0, .4, .8, 1.2, 1.6))))
        overtone = 0.18 * math.sin(2 * math.pi * 330.0 * t) + 0.08 * math.sin(2 * math.pi * 440.0 * t)
        result.append(0.15 * slow * (tone / 2.3 + overtone))
    write_mono("shattered_moon_theme.wav", result)


def chime() -> None:
    duration = 2.4
    result = []
    partials = ((523.25, 0.42, 2.8), (784.0, 0.22, 2.1), (1046.5, 0.12, 1.7), (1318.5, 0.06, 1.3))
    for i in range(int(RATE * duration)):
        t = i / RATE
        value = sum(amp * math.exp(-decay * t) * math.sin(2 * math.pi * hz * t) for hz, amp, decay in partials)
        result.append(value)
    write_mono("moon_chime.wav", result)


def clash() -> None:
    rng = random.Random(2411)
    duration = 0.85
    noise = [rng.uniform(-1, 1) for _ in range(int(RATE * duration))]
    result = []
    for i, raw in enumerate(noise):
        t = i / RATE
        attack = min(1.0, t * 90)
        decay = math.exp(-5.5 * t)
        ring = 0.28 * math.sin(2 * math.pi * (660 - 280 * t) * t)
        result.append((0.32 * raw + ring) * attack * decay)
    write_mono("glass_clash.wav", result)


if __name__ == "__main__":
    theme()
    chime()
    clash()
    print(f"Wrote original PCM assets to {ROOT}")
