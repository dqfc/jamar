#!/usr/bin/env python3
"""Checks that the bundled sounds play in tune.

    cd JamarKit && JAMAR_TUNING=<folder> swift test --filter tuning
    python3 tools/check_tuning.py <folder>

Every key is compared with its neighbour: the spectrum has to move by exactly one
semitone, also where one recording ends and the next begins. Then the pitch itself
is measured, from the spacing of the partials.
"""
import json
import os
import sys

import numpy as np

RATE, LOW, HIGH = 24000, 24, 96
N = int(0.8 * RATE)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GRID = np.arange(0, 9000, 5)                                       # cents above 30 Hz


def spectrum(y):
    s = y[int(0.1 * RATE):int(0.6 * RATE)]
    if np.abs(s).max() < 1e-3:
        return None
    size = 1 << 17
    mag = np.abs(np.fft.rfft(s * np.hanning(len(s)), size))
    return mag / mag.max()


def shift(a, b):
    """By how many cents b lies above a, looked for within an octave."""
    f = 30 * 2 ** (GRID / 1200) / RATE * (1 << 17)
    x, y = (np.sqrt(np.interp(f, np.arange(len(m)), m, right=0)) for m in (a, b))
    x, y = x - x.mean(), y - y.mean()
    lags = np.arange(-240, 241)
    score = [np.dot(x[max(0, -k):len(x) - max(0, k)], y[max(0, k):len(y) - max(0, -k)]) for k in lags]
    return int(lags[int(np.argmax(score))]) * 5


def pitch_error(mag, key):
    """Cents off, and how many octaves lower it sounds than written, from how often the wave repeats."""
    same = np.fft.irfft(mag ** 2)
    same = same / same[0]
    want = RATE / (440 * 2 ** ((key - 69) / 12))
    cents = np.arange(-600, 600, 5)
    score = np.array([np.interp(want * 2 ** octave * 2 ** (-cents / 1200), np.arange(len(same)), same) for octave in range(4)])
    # The shortest repeat that is nearly as good as the best one.
    octave = int(np.argmax(score.max(axis=1) > 0.93 * score.max()))
    return int(cents[int(np.argmax(score[octave]))]), octave


def main(folder):
    sounds = json.load(open(os.path.join(ROOT, "Jamar", "Resources", "Sounds", "jamar-sounds.json")))["sounds"]
    for name in [s["name"] for s in sounds if not s.get("drums")]:
        x = np.fromfile(os.path.join(folder, name + ".f32"), "<f4").reshape(HIGH - LOW + 1, N)
        mags = [spectrum(y) for y in x]
        jumps = []
        for i in range(HIGH - LOW):
            if mags[i] is not None and mags[i + 1] is not None:
                off = shift(mags[i], mags[i + 1]) - 100
                if abs(off) > 25:
                    jumps.append(f"{LOW + i}-{LOW + i + 1}: {off:+d}")
        found = [pitch_error(mags[k - LOW], k) for k in range(40, 89, 4) if mags[k - LOW] is not None]
        off, octave = (int(np.median([f[i] for f in found])) for i in (0, 1))
        print(f"{name:21} {off:+4d} cents {'' if octave == 0 else f', {octave} octaves lower than written'} {'JUMPS ' + ', '.join(jumps) if jumps else ''}")


if __name__ == "__main__":
    main(sys.argv[1])
