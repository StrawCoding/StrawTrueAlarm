#!/usr/bin/env python3
"""Generate original, deterministic mono PCM WAV tones (no external audio)."""
import argparse
import hashlib
import math
import struct
import wave
from pathlib import Path

RATE = 22050
OUT = Path(__file__).resolve().parents[1] / "App" / "Sounds"


# Each entry is (frequency, start time, duration, amplitude).
patterns = {
    "sunrise": [(392, 0.0, .65, .36), (523.25, .52, .65, .36), (659.25, 1.04, .65, .36), (783.99, 1.56, .8, .36)],
    "digital": [(880 if i % 2 == 0 else 660, i*.35, .22, .50) for i in range(8)],
    "bell": [(1046.5, i*.8, .7, .42) for i in range(4)],
    "pulse": [(740 if i%2 else 550, i*.24, .16, .52) for i in range(12)],
}
# New original patterns: each note is (frequency, onset, duration, amplitude).
# Distinct timbres and rhythmic shapes; no samples from commercial ringtones.
patterns.update({
    "piano": [(f, i*.58, .78, .38) for i,f in enumerate([261.63, 329.63, 392, 523.25, 440, 523.25])],
    "chime": [(f, i*.46, .85, .30) for i,f in enumerate([784, 987.77, 1174.66, 1046.50, 1318.51, 1567.98])],
    "marimba": [(f, i*.30, .32, .44) for i,f in enumerate([392, 523.25, 659.25, 523.25, 587.33, 698.46, 783.99, 659.25, 523.25, 392])],
    "breeze": [(f, start, .95, .22) for start in [0, 1.1, 2.2] for f in [261.63, 392, 523.25]],
    "orbit": [(f, i*.30, .24, .45) for i,f in enumerate([523.25, 698.46, 880, 1046.5, 880, 698.46]*2)],
    "sonar": [(620, i*.92, .68, .50) for i in range(4)],
    "arcade": [(f, i*.20, .15, .43) for i,f in enumerate([440, 587.33, 659.25, 880, 659.25, 783.99, 1046.5, 880]*2)],
    "metro": [(440 if i%4 else 880, i*.25, .105, .60 if i%4==0 else .34) for i in range(16)],
    "retro": [(760 if i%2 else 570, i*.42, .28, .49) for i in range(9)],
    "twinbell": [(f, start, .45, .32) for start in [0, .57, 1.55, 2.12, 3.1] for f in [920, 1250]],
    "urgent": [(f, i*.22, .17, .63) for i,f in enumerate([880, 1175, 880, 1175, 880, 1175, 660, 660]*2)],
    "beacon": [(f, start, .25, .52) for start,f in [(0, 700),(.32, 1000),(.64, 1300),(1.4,700),(1.72,1000),(2.04,1300),(2.8,700),(3.12,1000),(3.44,1300)]],
})

def synthesize(name, notes):
    samples = [0.0] * (RATE * 4)
    for freq, start, duration, amplitude in notes:
        for i in range(int(duration * RATE)):
            idx = int(start * RATE) + i
            if idx >= len(samples):
                break
            t = i / RATE
            envelope = max(0, min(t / .02, 1, (duration-t)/.06))
            phase = 2 * math.pi * freq * t
            value = math.sin(phase) + .2 * math.sin(2 * phase)
            if name in ("bell", "piano", "chime", "marimba", "twinbell"):
                decay = {"bell":3, "piano":3.3, "chime":2.5, "marimba":8, "twinbell":3.7}[name]
                envelope *= math.exp(-decay*t)
                if name == "piano":
                    value = math.sin(phase) + .35*math.sin(2*phase) + .12*math.sin(3*phase)
                elif name in ("chime", "twinbell"):
                    value = math.sin(phase) + .25*math.sin(2.76*phase) + .12*math.sin(4.1*phase)
                elif name == "marimba":
                    value = math.sin(phase) + .16*math.sin(4*phase)
            elif name == "breeze":
                envelope *= min(t/.25, 1) * min((duration-t)/.25, 1)
                value = math.sin(phase) + .08*math.sin(2*phase)
            elif name == "sonar":
                phase += 2*math.pi*90*t*t
                envelope *= math.exp(-2*t)
                value = math.sin(phase)
            elif name in ("arcade", "retro", "urgent"):
                value = (math.sin(phase) + .28*math.sin(3*phase) + .12*math.sin(5*phase)) / 1.4
            samples[idx] += value*envelope*amplitude
    # Keep legacy waveforms and gain behavior; new sounds get peak headroom.
    if name not in ("sunrise","digital","bell","pulse"):
        peak = max(abs(s) for s in samples)
        if peak > .90:
            samples = [s * .90 / peak for s in samples]
    return samples

def filename(name, gain):
    return f"sta-{name}{'' if gain == 100 else '-'+str(gain)}.wav"

def generate():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, notes in patterns.items():
        samples = synthesize(name, notes)
        for gain in range(10, 101, 10):
            path = OUT / filename(name, gain)
            with wave.open(str(path), "wb") as audio:
                audio.setnchannels(1)
                audio.setsampwidth(2)
                audio.setframerate(RATE)
                audio.writeframes(b"".join(struct.pack("<h", int(max(-1,min(1,s))*32767*gain/100)) for s in samples))
            print(path.name, path.stat().st_size)

def verify(directory):
    hashes = set()
    for name in patterns:
        full = None
        for gain in range(100, 0, -10):
            path = directory / filename(name, gain)
            with wave.open(str(path), "rb") as audio:
                assert (audio.getnchannels(),audio.getsampwidth(),audio.getframerate(),audio.getnframes()) == (1,2,RATE,RATE*4), path
                frames = audio.readframes(audio.getnframes())
            samples = struct.unpack("<" + "h"*(len(frames)//2), frames)
            peak = max(abs(v) for v in samples)
            assert peak > 100, path
            if gain == 100:
                full = samples
                digest = hashlib.sha256(frames).digest()
                assert digest not in hashes, f"Duplicate tone: {name}"
                hashes.add(digest)
            else:
                assert all(abs(x-y*gain/100) <= 2 for x,y in zip(samples, full)), f"Gain mismatch: {path}"
    print(f"Verified {len(patterns)} distinct tones and {len(patterns)*10} WAV resources in {directory}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--verify", type=Path, help="Verify previously generated WAV resources")
    args = parser.parse_args()
    if args.verify:
        verify(args.verify)
    else:
        generate()
        verify(OUT)
