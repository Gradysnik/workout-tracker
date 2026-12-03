#!/usr/bin/env python3
"""Генерирует мелодии таймера в android/app/src/main/res/raw."""
import math
import struct
import wave
from pathlib import Path

RATE = 22050
OUT = Path(__file__).resolve().parent.parent / 'android/app/src/main/res/raw'


def tone(seconds, partials, decay=0.0):
    samples = []
    total = int(RATE * seconds)
    for i in range(total):
        t = i / RATE
        # Короткие фронты, чтобы не было щелчков.
        edge = min(1.0, i / 200, (total - i) / 200)
        value = sum(a * math.sin(2 * math.pi * f * t) for f, a in partials)
        samples.append(value * edge * math.exp(-decay * t))
    return samples


def silence(seconds):
    return [0.0] * int(RATE * seconds)


def write(name, samples):
    with wave.open(str(OUT / f'{name}.wav'), 'wb') as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(b''.join(
            struct.pack('<h', int(max(-1.0, min(1.0, s)) * 32000)) for s in samples))


beep = tone(0.25, [(880, 0.8)])
write('beep', (beep + silence(0.15)) * 3)
write('bell', tone(1.6, [(660, 0.5), (1320, 0.25), (1980, 0.12)], decay=2.5))
double = tone(0.12, [(1175, 0.8)]) + silence(0.08) + tone(0.18, [(1568, 0.8)])
write('double_beep', double + silence(0.35) + double)
