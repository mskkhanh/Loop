#!/usr/bin/env python3
"""Synthesize the five original, seamlessly loopable sounds bundled with Loop."""

from array import array
import math
from pathlib import Path
import random
import sys
import wave

RATE = 24_000
SECONDS = 24
CROSSFADE = RATE
FRAME_COUNT = RATE * SECONDS
TAU = math.tau
OUTPUT = Path(__file__).resolve().parents[1] / "Resources" / "Sounds"


def render(kind, seed):
    rng = random.Random(seed)
    slow = warm = mid = previous = drops = 0.0
    samples = []
    chirps = []

    if kind == "night":
        for cluster in range(13):
            start = cluster * 1.9 + rng.uniform(0.2, 0.7)
            frequency = rng.uniform(2_800, 4_100)
            for call in range(rng.randint(2, 4)):
                chirps.append((start + call * 0.17, rng.uniform(0.045, 0.082), frequency))

    chirp_index = 0
    for frame in range(FRAME_COUNT + CROSSFADE):
        time = frame / RATE
        white = rng.uniform(-1, 1)
        slow += 0.016 * (white - slow)
        warm += 0.082 * (white - warm)
        mid += 0.39 * (white - mid)
        high = white - mid

        if kind == "dark-noise":
            value = 2.3 * slow + 0.38 * warm + 0.11 * mid + 0.028 * white
        elif kind == "bright-noise":
            value = 0.82 * high + 0.24 * (white - previous) + 0.20 * mid
        elif kind == "ocean":
            tide = 0.5 + 0.5 * math.sin(TAU * (3 * time / SECONDS - 0.13))
            ripple = 0.5 + 0.5 * math.sin(TAU * 13 * time / SECONDS)
            crest = tide ** 2.2
            value = (0.37 + 2.0 * crest) * slow
            value += (0.19 + crest * (0.74 + 0.14 * ripple)) * (mid - warm)
            value += (0.035 + 0.25 * crest) * high
        elif kind == "rain":
            if rng.random() < 0.0036:
                drops = min(drops + rng.uniform(0.08, 0.32), 1.0)
            drops *= 0.969
            value = 0.31 * warm + 0.57 * (mid - warm) + (0.20 + drops) * high
        else:
            breeze = 0.86 + 0.14 * math.sin(TAU * 3 * time / SECONDS)
            value = breeze * (0.51 * slow + 0.25 * warm + 0.068 * high)
            while chirp_index < len(chirps):
                start, duration, frequency = chirps[chirp_index]
                elapsed = time - start
                if elapsed < 0:
                    break
                if elapsed < duration:
                    envelope = math.sin(math.pi * elapsed / duration) ** 2
                    pulse = 0.72 + 0.28 * math.sin(TAU * 92 * elapsed)
                    phase = TAU * (frequency * elapsed - 380 * elapsed ** 2)
                    value += 0.091 * envelope * pulse * (math.sin(phase) + 0.17 * math.sin(2 * phase))
                    break
                chirp_index += 1

        previous = white
        samples.append(value)

    for frame in range(CROSSFADE):
        blend = math.pi / 2 * frame / CROSSFADE
        samples[frame] = samples[FRAME_COUNT + frame] * math.cos(blend) + samples[frame] * math.sin(blend)

    del samples[FRAME_COUNT:]
    rms = math.sqrt(sum(value * value for value in samples) / FRAME_COUNT)
    peak = max(abs(value) for value in samples)
    target_rms = 0.024 if kind == "night" else 0.035
    gain = min(target_rms / rms, 0.24 / peak)
    pcm = array("h", (round(value * gain * 32_767) for value in samples))
    if sys.byteorder != "little":
        pcm.byteswap()
    return pcm


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for seed, kind in enumerate(("dark-noise", "bright-noise", "night", "ocean", "rain"), 97):
        destination = OUTPUT / f"{kind}.wav"
        with wave.open(str(destination), "wb") as wav:
            wav.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
            wav.writeframes(render(kind, seed).tobytes())


if __name__ == "__main__":
    main()
