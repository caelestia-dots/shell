#!/usr/bin/env python3
"""Synthesizes Coco's own sounds into assets/sounds (original, no third-party audio)."""
import math, struct, wave, pathlib

RATE = 22050
OUT = pathlib.Path(__file__).resolve().parent.parent / "assets" / "sounds"
TAU = 2 * math.pi


def env(i, n, attack=0.005, decay=4):
    return min(1, i / (RATE * attack)) * math.exp(-decay * i / n)


def bell(f, d, gain=0.5):
    # inharmonic partials = metallic "ding"
    n = int(RATE * d)
    return [gain * env(i, n, decay=5) * sum(a * math.sin(TAU * f * m * i / RATE) for m, a in ((1, 1), (2.76, 0.5), (5.4, 0.25))) / 1.75 for i in range(n)]


def blip(f, d, gain=0.35):
    # square wave = hard "tick"
    n = int(RATE * d)
    return [gain * env(i, n, 0.001, 6) * (1 if math.sin(TAU * f * i / RATE) >= 0 else -1) for i in range(n)]


def buzz(f0, f1, d, gain=0.4):
    # sawtooth sliding down = "wah-wah" error
    n = int(RATE * d)
    out, ph = [], 0.0
    for i in range(n):
        ph = (ph + (f0 + (f1 - f0) * i / n) / RATE) % 1
        out.append(gain * env(i, n, 0.01, 2) * (2 * ph - 1))
    return out


def sweep(f0, f1, d, gain=0.5):
    # smooth sine glide = "whoosh"
    n = int(RATE * d)
    out, ph = [], 0.0
    for i in range(n):
        ph += (f0 + (f1 - f0) * i / n) / RATE
        out.append(gain * math.sin(TAU * ph) * math.sin(math.pi * i / n))
    return out


def silence(d):
    return [0.0] * int(RATE * d)


def mix(*parts):
    # parts: (start_seconds, samples)
    out = [0.0] * max(int(RATE * s) + len(p) for s, p in parts)
    for s, p in parts:
        for i, v in enumerate(p):
            out[int(RATE * s) + i] += v
    return out


def save(name, samples):
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))


SOUNDS = {
    # ding-dong twice: "I need you"
    "ask": mix((0, bell(880, 0.5)), (0.22, bell(1174.66, 0.6)), (0.9, bell(880, 0.5)), (1.12, bell(1174.66, 0.7))),
    # two quick dry ticks: "ok, got it"
    "approve": mix((0, blip(1318.5, 0.04)), (0.07, blip(1760, 0.05))),
    # fast sparkle up an arpeggio: "finished"
    "done": mix(*[(0.07 * k, bell(f, 0.9, 0.35)) for k, f in enumerate((523.25, 659.25, 783.99, 1046.5, 1318.5))]),
    # low descending buzz, twice: "something broke"
    "oops": mix((0, buzz(220, 130, 0.35)), (0.4, buzz(196, 110, 0.5))),
    # rising whoosh ending in a soft ding: "focus on"
    "focus-start": mix((0, sweep(250, 700, 0.55)), (0.5, bell(1046.5, 0.7, 0.4))),
    # falling whoosh then a deep gong: "focus off"
    "focus-end": mix((0, sweep(700, 250, 0.55)), (0.5, bell(196, 1.2, 0.6))),
}

if __name__ == "__main__":
    for name, samples in SOUNDS.items():
        save(name, samples)
    secs = sorted(round(len(s) / RATE, 2) for s in SOUNDS.values())
    assert len(set(secs)) == len(secs), "two sounds have the same length, make them more distinct"
