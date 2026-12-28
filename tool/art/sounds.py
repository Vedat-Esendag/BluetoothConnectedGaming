"""Makes Pool's sounds: `python sounds.py OUT_DIR`.

Each one is a few decaying tones, the way a struck object rings, with a puff of
noise for the contact itself. A phone's speaker plays little below 300 Hz, so
even the thuds carry something above that.
"""

import sys
import wave

import numpy as np

RATE = 44100
rng = np.random.default_rng(8)


def rings(seconds, *tones):
    """Decaying tones, each (hertz, half-life in ms, level)."""
    t = np.arange(int(RATE * seconds)) / RATE
    return sum(level * np.sin(2 * np.pi * hz * t) * 0.5 ** (t * 1000 / half) for hz, half, level in tones)


def puff(seconds, low, high, half, level):
    """Noise between two frequencies, fading by half every `half` ms."""
    n = int(RATE * seconds)
    spectrum = np.fft.rfft(rng.standard_normal(n))
    hz = np.fft.rfftfreq(n, 1 / RATE)
    spectrum *= 1 / (1 + (low / np.maximum(hz, 1)) ** 4) / (1 + (hz / high) ** 4)
    noise = np.fft.irfft(spectrum, n)
    noise /= np.abs(noise).max()
    return level * noise * 0.5 ** (np.arange(n) / RATE * 1000 / half)


def add(*parts):
    """Mix parts, each (start in ms, samples)."""
    starts = [int(RATE * ms / 1000) for ms, _ in parts]
    out = np.zeros(max(s + len(x) for s, (_, x) in zip(starts, parts)))
    for start, (_, samples) in zip(starts, parts):
        out[start : start + len(samples)] += samples
    return out


def knock(level):
    return level * add(
        (0, rings(0.16, (210, 16, 0.8), (340, 12, 0.7), (560, 7, 0.45))),
        (0, puff(0.16, 250, 1400, 5, 0.6)),
    )


SOUNDS = {
    # Two hard balls: bright and over at once.
    "click": add(
        (0, rings(0.12, (2350, 3.0, 0.7), (3900, 2.2, 0.55), (6100, 1.3, 0.25), (820, 5, 0.22))),
        (0, puff(0.12, 1500, 7000, 1.2, 0.5)),
        (2, puff(0.12, 500, 3000, 16, 0.05)),
    ),
    # The same, hit hard: more of the top, and the table answers.
    "crack": add(
        (0, rings(0.2, (2500, 3.4, 0.6), (4200, 2.8, 0.7), (6900, 1.8, 0.5), (900, 7, 0.35), (260, 18, 0.3))),
        (0, puff(0.2, 1800, 11000, 1.4, 0.9)),
        (2, puff(0.2, 400, 3500, 24, 0.10)),
    ),
    # Rubber under cloth.
    "cushion": add(
        (0, rings(0.16, (150, 22, 0.7), (310, 13, 0.6), (470, 8, 0.35))),
        (0, puff(0.16, 200, 1100, 9, 0.45)),
    ),
    # Into the leather, a second bounce, then settling in the pocket.
    "drop": add((0, knock(1.0)), (95, knock(0.45)), (165, knock(0.22)), (60, puff(0.32, 200, 700, 70, 0.10))),
    # A leather tip on a hard ball.
    "cue": add(
        (0, rings(0.12, (1150, 4.5, 0.7), (2100, 2.6, 0.4), (420, 10, 0.5))),
        (0, puff(0.12, 600, 3200, 2.5, 0.6)),
    ),
}

if __name__ == "__main__":
    for name, samples in SOUNDS.items():
        samples = samples / np.abs(samples).max() * 0.89
        # Start and stop at silence, so nothing pops.
        samples[:12] *= np.linspace(0, 1, 12)
        samples[-400:] *= np.linspace(1, 0, 400)
        with wave.open(f"{sys.argv[1]}/{name}.wav", "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes((samples * 32767).astype("<i2").tobytes())
