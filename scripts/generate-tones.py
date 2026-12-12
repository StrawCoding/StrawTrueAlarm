#!/usr/bin/env python3
"""Generate original, deterministic mono PCM WAV tones (no external audio)."""
import math
import struct
import wave
from pathlib import Path

RATE = 22050
OUT = Path(__file__).resolve().parents[1] / "App" / "Sounds"
OUT.mkdir(parents=True, exist_ok=True)

# Each entry is (frequency, start time, duration, amplitude).
patterns = {
    "sunrise": [(392, 0.0, .65, .36), (523.25, .52, .65, .36), (659.25, 1.04, .65, .36), (783.99, 1.56, .8, .36)],
    "digital": [(880 if i % 2 == 0 else 660, i*.35, .22, .50) for i in range(8)],
    "bell": [(1046.5, i*.8, .7, .42) for i in range(4)],
    "pulse": [(740 if i%2 else 550, i*.24, .16, .52) for i in range(12)],
}
for name, notes in patterns.items():
    samples = [0.0] * (RATE * 4)
    for freq, start, duration, amplitude in notes:
        for i in range(int(duration * RATE)):
            t = i / RATE
            envelope = min(t / .02, 1, (duration-t)/.06)
            if name == "bell":
                envelope *= math.exp(-3*t)
            value = math.sin(2*math.pi*freq*t) + .2*math.sin(4*math.pi*freq*t)
            samples[int(start*RATE)+i] += value*envelope*amplitude
    for gain in range(10, 101, 10):
        suffix = "" if gain == 100 else f"-{gain}"
        path = OUT / f"sta-{name}{suffix}.wav"
        with wave.open(str(path), "wb") as audio:
            audio.setnchannels(1)
            audio.setsampwidth(2)
            audio.setframerate(RATE)
            audio.writeframes(b"".join(struct.pack("<h", int(max(-1,min(1,s))*32767*gain/100)) for s in samples))
        print(path.name, path.stat().st_size)
