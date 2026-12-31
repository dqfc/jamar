#!/usr/bin/env python3
"""Step 2 of the sound library: turns the recordings into one SoundFont.

    python3 tools/build_sounds.py <folder with the originals>

Reads tools/sounds.json and tools/sounds.lock.json (see fetch_sounds.py) and writes

    Jamar/Resources/Sounds/Jamar Sounds.sf2    the sounds
    Jamar/Resources/Sounds/jamar-sounds.json   the list the app shows
    docs/SOUND_CREDITS.md                      who made what

To scrap a sound, delete its line in tools/sounds.json and run this again.
Nothing is synthesised here: recordings are only cut, tuned, levelled and looped.

The measuring and looping functions come from Lavender Tracker's
tools/prepare_sounds.py (MIT, same author). Needs numpy and ffmpeg.
"""
import json
import os
import struct
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor

os.environ["OPENBLAS_NUM_THREADS"] = "1"
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "Jamar", "Resources", "Sounds")
RATE = 32000
NAMES = "C C# D D# E F F# G G# A A# B".split()


# ------------------------------------------- borrowed from Lavender Tracker ---

def ffmpeg(arguments, data=None):
    run = subprocess.run(["ffmpeg", "-v", "error", *arguments, "-f", "f32le", "-"], input=data,
                         stdin=subprocess.DEVNULL if data is None else None, stdout=subprocess.PIPE, check=True)
    return np.frombuffer(run.stdout, "<f4").astype(float)


def read(path):
    """The sound as one channel, and its rate."""
    info = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=sample_rate,channels",
                           "-of", "csv=p=0", path], stdout=subprocess.PIPE, stdin=subprocess.DEVNULL, check=True).stdout.decode()
    rate, channels = (int(v) for v in info.strip().split(",")[:2])
    x = ffmpeg(["-i", path]).reshape(-1, channels)
    middle = x.mean(axis=1)
    # Two microphones can cancel each other out; then one alone sounds better.
    louder = x[:, np.argmax((x ** 2).sum(axis=0))]
    return (middle if (middle ** 2).sum() > 0.4 * (louder ** 2).sum() else louder), rate


def convert(x, rate, new_rate, cents=0.0):
    """Changes the rate, and the pitch by that many cents."""
    # Pretend that the sound was recorded at a much higher rate, to hit the pitch exactly.
    ratio = 2 ** (cents / 1200)
    return ffmpeg(["-f", "f32le", "-ar", str(rate * 16), "-ac", "1", "-i", "-", "-af",
                   f"asetrate={round(rate * 16 * ratio)},aresample={new_rate * 16}:filter_size=64:cutoff=0.95,asetrate={new_rate}"],
                  x.astype("<f4").tobytes())


def average(x, n):
    """The average of every n neighbours."""
    total = np.concatenate([[0.0], np.cumsum(x)])
    return (total[n:] - total[:-n]) / n


def loudness(x, rate):
    """The level of the loudest 200 ms."""
    return float(np.sqrt(average(x ** 2, min(len(x), int(rate * 0.2))).max()))


def pitch(x, rate, low=25.0, high=4500.0):
    """The number of the note (60 = middle C, with a fraction)."""
    start = int(rate * 0.15)
    part = x[start:start + int(rate * 0.8)]
    part = part - part.mean()
    n = 1 << (len(part) * 2 - 1).bit_length()
    same = np.fft.irfft(np.abs(np.fft.rfft(part * np.hanning(len(part)), n)) ** 2)[:len(part) // 2]
    weight = np.fft.irfft(np.abs(np.fft.rfft(np.hanning(len(part)), n)) ** 2)[:len(part) // 2]
    same = same / np.maximum(weight, weight[0] * 1e-3)
    same = same / same[0]
    a, b = int(rate / high), min(int(rate / low), len(same) - 2)
    peaks = [i for i in range(max(a, 1), b) if same[i] >= same[i - 1] and same[i] > same[i + 1]]
    top = max(same[i] for i in peaks)
    lag = float(next(i for i in peaks if same[i] > 0.9 * top))
    # Measuring over many cycles makes the result precise.
    cycles = 1
    while True:
        i = int(round(lag * cycles))
        if i + 3 >= b or cycles > 12:
            break
        reach = max(1, int(lag / 12))
        if i - reach < 1:
            break
        j = i - reach + int(np.argmax(same[i - reach:i + reach + 1]))
        if same[j] < 0.6 * top or not 0 < j < len(same) - 1:
            break
        y0, y1, y2 = same[j - 1:j + 2]
        bend = y0 - 2 * y1 + y2
        lag = (j + (0.5 * (y0 - y2) / bend if bend else 0)) / cycles
        cycles += 1
    return 69 + 12 * np.log2(rate / lag / 440)


def trim(x, rate, seconds, fade):
    """Removes the silence at the start and lets the end fade away."""
    level = np.abs(x)
    first = int(np.argmax(level > level.max() * 0.06))
    lead = int(rate * 0.002)
    x = x[max(0, first - lead):][:int(rate * seconds)].copy()
    x[:lead] *= np.linspace(0, 1, lead)
    n = int(len(x) * fade)
    if n:
        x[-n:] *= np.cos(np.linspace(0, np.pi / 2, n)) ** 2
    return x


def level_out(x, rate, start):
    """Evens out slow changes in loudness from there on, so that a loop does not pulse."""
    n = int(rate * 0.4)
    padded = np.pad(x ** 2, (n // 2, n - n // 2 - 1), "reflect")
    level = np.sqrt(np.maximum(average(padded, n), 0)) + 1e-9
    gain = np.clip(level[start] / level, 0.5, 2.0)
    blend = np.clip((np.arange(len(x)) - start * 0.5) / (start * 0.5), 0, 1)
    return x * gain ** blend


def add_loop(x, rate, blend):
    """Finds two places that look alike and blends them. Returns the sound and the loop."""
    fade = int(rate * blend)
    first = 0.45 + blend                           # leave the start of the note alone
    x = level_out(x, rate, int(rate * first))
    best = (-2.0, 0, 0)
    ends = np.arange(int(len(x) * 0.80), len(x) - 1)
    total = np.concatenate([[0], np.cumsum(x ** 2)])
    n = 1 << (len(x) + fade).bit_length()
    spectrum = np.fft.rfft(x, n)
    for start in range(int(rate * first), int(rate * (first + 0.4)), int(rate * 0.004)):
        piece = x[start - fade:start]
        match = np.fft.irfft(spectrum * np.conj(np.fft.rfft(piece, n)), n)
        score = match[ends - fade] / np.sqrt((total[ends] - total[ends - fade]) * (piece ** 2).sum() + 1e-12)
        i = int(np.argmax(score))
        if score[i] > best[0]:
            best = (float(score[i]), start, int(ends[i]))
    score, start, end = best
    t = np.linspace(0, 1, fade)
    # Keeps the loudness steady, however alike the two pieces are.
    norm = np.sqrt((1 - t) ** 2 + t ** 2 + 2 * max(score, 0) * t * (1 - t))
    x = x.copy()
    x[end - fade:end] = (x[end - fade:end] * (1 - t) + x[start - fade:start] * t) / norm
    return x[:end], (start, end), score


# -------------------------------------------------------------- the sounds ---

def hear(x, rate):
    """The pitch, or nothing if the sound has no clear one."""
    try:
        with np.errstate(all="ignore"):
            note = pitch(x, rate)
    except (ValueError, IndexError, StopIteration):
        return None
    return note if np.isfinite(note) else None


def shape(job, sound, folder):
    """One recording, ready to be stored: samples, loop, root key, notes for the report."""
    x, rate = read(os.path.join(folder, f"{sound['id']}.ogg"))
    drums, remarks = job.get("drums"), []
    if drums:
        x = trim(x, rate, job["seconds"], 0.15)
        x, rate = (convert(x, rate, 44100), 44100) if rate != 44100 else (x, rate)
        return dict(x=x / np.abs(x).max() * sound.get("gain", 0.9), loop=None, root=sound["key"], cents=0, rate=rate, remarks=remarks)
    x = x - x.mean()
    if job.get("oneshot"):
        # A kick that can be played in tune. "tuned" is the note of its tail, measured by hand: distortion and the
        # falling start fool pitch(). It is laid two octaves up, so that the keys around middle C play it.
        x = convert(trim(x, rate, job["seconds"], 0.06), rate, 44100)
        root = round(sound["tuned"])
        return dict(x=x / np.abs(x).max() * 0.6, loop=None, root=root + 24, cents=(sound["tuned"] - root) * 100, rate=44100, remarks=remarks)
    x = trim(x, rate, job["seconds"], 0)
    heard = hear(x, rate) if len(x) > rate * 0.3 else None
    if "note" in sound:
        root, cents = sound["note"], 0
        if heard is not None:
            off = (heard - root + 6) % 12 - 6            # it may have heard an overtone
            if abs(off) < 0.6:
                cents = off * 100
            else:
                remarks.append(f"{NAMES[root % 12]}{root // 12 - 1} sounds {off:+.1f} semitones off")
    else:
        # Only the letter is known; the octave has to be heard.
        letter = NAMES.index(sound["pitch"])
        heard = hear(x, rate) if heard is None else heard
        if heard is None:
            remarks.append("has no clear pitch")
            heard = letter + 48
        root = min((letter + 12 * o for o in range(1, 9)), key=lambda n: abs(n - heard))
        cents = (heard - root) * 100
        if abs(cents) > 60:
            remarks.append(f"labelled {sound['pitch']}, but sounds {cents / 100:+.1f} semitones off")
            cents = 0
    x = convert(x, rate, RATE)
    loop, blend = None, job["loop"]
    if blend and len(x) > RATE * (1.0 + blend):
        part = lambda a, b: np.sqrt((x[int(a * RATE):int(b * RATE)] ** 2).mean())
        end = len(x) / RATE
        if part(end - 0.4, end - 0.05) > 0.18 * part(0.05, 0.5):
            x, loop, score = add_loop(x, RATE, blend)
            if score < 0.5:
                remarks.append(f"loop may be audible ({score:.2f})")
    if not loop:
        n = int(len(x) * 0.35)
        x[-n:] *= np.cos(np.linspace(0, np.pi / 2, n)) ** 2
    x = x * min(0.14 / loudness(x, RATE), 0.95 / np.abs(x).max())
    return dict(x=x, loop=loop, root=root, cents=cents, rate=RATE, remarks=remarks)


def work(a):
    return shape(*a)


# ----------------------------------------------------------- the SoundFont ---

def chunk(name, data):
    return name + struct.pack("<I", len(data)) + data + b"\0" * (len(data) % 2)


def text(s, n=20):
    return s.encode("ascii", "replace")[:n - 1].ljust(n, b"\0")


def soundfont(instruments):
    """instruments: (name, bank, preset, release, drums, oneshot, [sample dicts with low and high])"""
    smpl, shdr, inst, ibag, igen, phdr, pbag, pgen = b"", b"", b"", b"", b"", b"", b"", b""
    count, position, blocks = 0, 0, []
    bags = gens = 0
    signed = lambda v: struct.pack("<h", int(round(v)))
    for i, (name, bank, preset, release, drums, oneshot, samples) in enumerate(instruments):
        phdr += text(name) + struct.pack("<HHHIII", preset, bank, i, 0, 0, 0)
        pbag += struct.pack("<HH", i, 0)
        pgen += struct.pack("<HH", 41, i)
        inst += text(name) + struct.pack("<H", bags)
        for s in samples:
            data = np.round(np.clip(s["x"], -1, 1) * 32767).astype("<i2")
            blocks.append(data.tobytes() + b"\0" * 92)
            start, end = position, position + len(data)
            loop = [start + v for v in s["loop"]] if s["loop"] else [start, end]
            shdr += text(f"{name[:14]} {count}") + struct.pack("<IIIIIBbHH", start, end, *loop, s["rate"], s["root"], 0, 0, 1)
            position = end + 46
            zone = [(43, bytes([s["low"], s["high"]])),
                    (38, signed(1200 * np.log2(release))),                   # how long it rings after the key is let go
                    (52, signed(-s["cents"])),
                    (58, struct.pack("<H", s["root"])),
                    (54, struct.pack("<H", 1 if s["loop"] else 0))]
            if drums and s["root"] in (42, 44, 46):
                zone.append((57, struct.pack("<H", 1)))                      # a closed hi-hat stops an open one
            if oneshot:
                zone.append((57, struct.pack("<H", 1)))                      # a kick stops the one before it
            if drums:
                zone.append((56, struct.pack("<H", 100)))
            zone.append((53, struct.pack("<H", count)))
            ibag += struct.pack("<HH", gens, 0)
            igen += b"".join(struct.pack("<H", k) + v for k, v in zone)
            bags, gens, count = bags + 1, gens + len(zone), count + 1
    n = len(instruments)
    phdr += text("EOP") + struct.pack("<HHHIII", 0, 0, n, 0, 0, 0)
    pbag += struct.pack("<HH", n, 0)
    inst += text("EOI") + struct.pack("<H", bags)
    ibag += struct.pack("<HH", gens, 0)
    shdr += text("EOS") + b"\0" * 26
    info = chunk(b"ifil", struct.pack("<HH", 2, 4)) + chunk(b"isng", b"EMU8000\0") + chunk(b"INAM", b"Jamar Sounds\0\0") + \
        chunk(b"ICOP", b"Recordings placed in the public domain (CC0). See SOUND_CREDITS.md\0")
    pdta = b"".join(chunk(k, v) for k, v in ((b"phdr", phdr), (b"pbag", pbag), (b"pmod", b"\0" * 10), (b"pgen", pgen + b"\0" * 4),
                                             (b"inst", inst), (b"ibag", ibag), (b"imod", b"\0" * 10), (b"igen", igen + b"\0" * 4), (b"shdr", shdr)))
    body = chunk(b"LIST", b"INFO" + info) + chunk(b"LIST", b"sdta" + chunk(b"smpl", b"".join(blocks))) + chunk(b"LIST", b"pdta" + pdta)
    return b"RIFF" + struct.pack("<I", len(body) + 4) + b"sfbk" + body


def main(folder):
    jobs = json.load(open(os.path.join(HERE, "sounds.json")))["instruments"]
    lock = json.load(open(os.path.join(HERE, "sounds.lock.json")))
    os.makedirs(OUT, exist_ok=True)
    tasks = [(j, s, folder) for j in jobs for s in lock[j["name"]]]
    with ProcessPoolExecutor(4) as pool:
        done = iter(list(pool.map(work, tasks, chunksize=4)))
    instruments, listed = [], []
    credits = ["# Where the sounds come from\n",
               "All recordings below were placed in the public domain with",
               "[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) by their makers, on [Freesound](https://freesound.org).",
               "This list is written by `tools/build_sounds.py`.\n"]
    counts = {0: 0, 128: 0}
    for job in jobs:
        files, drums = lock[job["name"]], bool(job.get("drums"))
        samples = [next(done) for _ in files]
        samples.sort(key=lambda s: s["root"])
        for i, s in enumerate(samples):
            s["low"] = s["high"] = s["root"]
            if not drums:
                s["low"] = 0 if i == 0 else samples[i - 1]["high"] + 1
                s["high"] = 127 if i == len(samples) - 1 else (s["root"] + samples[i + 1]["root"]) // 2
        bank = 128 if drums else 0
        preset, counts[bank] = counts[bank], counts[bank] + 1
        instruments.append((job["name"], bank, preset, job["release"], drums, bool(job.get("oneshot")), samples))
        entry = dict(name=job["name"], category=job["category"], bank=bank, preset=preset)
        if drums:
            entry["drums"] = True
        odd = [r for s in samples for r in s["remarks"]] + (["pitched from a single recording"] if job.get("review") and not drums else [])
        if odd or job.get("review"):
            entry["review"] = odd or ["put together from different makers"]
        listed.append(entry)
        for s in samples:
            for r in s["remarks"]:
                print(f"{job['name']}: {r}")
        credits.append(f"- **{job['name']}**: " + ", ".join(f"[{f['name']}]({'https://freesound.org/s/%d/' % f['id']})" for f in files) + f" by {files[0]['by']}"
                       if not drums else f"- **{job['name']}**: " + ", ".join(f"[{f['name']}](https://freesound.org/s/{f['id']}/) by {f['by']}" for f in files))
    data = soundfont(instruments)
    # Swapped in whole: an engine that has the old file mapped keeps the old file.
    target = os.path.join(OUT, "Jamar Sounds.sf2")
    open(target + ".new", "wb").write(data)
    os.replace(target + ".new", target)
    json.dump({"font": "Jamar Sounds", "sounds": listed}, open(os.path.join(OUT, "jamar-sounds.json"), "w"), indent=1)
    os.makedirs(os.path.join(ROOT, "docs"), exist_ok=True)
    open(os.path.join(ROOT, "docs", "SOUND_CREDITS.md"), "w").write("\n".join(credits) + "\n")
    print(f"{len(instruments)} instruments, {len(data) / 1e6:.1f} MB")


if __name__ == "__main__":
    main(sys.argv[1])
