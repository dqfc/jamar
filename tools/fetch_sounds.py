#!/usr/bin/env python3
"""Step 1 of the sound library: looks up the CC0 recordings on Freesound and downloads them.

    python3 tools/fetch_sounds.py <folder for the originals>

Which recordings are wanted is in tools/sounds.json. Every search is limited to
the "Creative Commons 0" licence, so nothing else can come back. What was found
is written to tools/sounds.lock.json, which the credits are made from.
Step 2 is tools/build_sounds.py.
"""
import html
import json
import os
import re
import subprocess
import sys
import urllib.parse
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
SITE = "https://freesound.org"


def get(url, dest=None):
    for _ in range(3):
        run = subprocess.run(["curl", "-sfL", "-m", "40", url] + (["-o", dest] if dest else []), capture_output=True)
        if run.returncode == 0:
            return run.stdout
    sys.exit(f"Could not download {url}")


def search(filters, query=""):
    """All matching CC0 sounds: id, name, maker, duration, address."""
    found, page = {}, 1
    while True:
        f = 'license:"Creative Commons 0" ' + filters
        text = get(f"{SITE}/search/?cm=1&g=0&q={urllib.parse.quote(query)}&f={urllib.parse.quote(f)}&page={page}").decode()
        for m in re.finditer(r'<div[^>]*class="bw-player"[^>]*>', text, re.S):
            d = dict(re.findall(r'data-([a-z0-9-]+)="([^"]*)"', m[0]))
            found[int(d["sound-id"])] = {"id": int(d["sound-id"]), "name": html.unescape(d["title"]), "by": d["username"],
                                         "seconds": float(d["duration"]), "url": d["ogg"].replace("-lq.", "-hq.")}
        if f"page={page + 1}" not in text:
            return list(found.values())
        page += 1


def notes_of(job):
    """Picks the notes to sample from a pack that has (nearly) every note."""
    sounds = search(f'username:"{job["by"]}" pack:"{job["pack"]}"')
    by_note = {}
    for s in sounds:
        # "Yamaha CS-30L - Saw - C#4 (Saw-61-127.aif)": the note, and how hard it was played.
        m = re.search(r" - ([A-G])(#?)(-?\d) \((.*)\)$", s["name"])
        if m:
            note = "C D EF G A B".index(m[1]) + len(m[2]) + 12 * (int(m[3]) + 1)
            # This maker's letters are a semitone too low from F to G (next to "G4" stands 68, which is G#4).
            # The numbers are right, where there are any.
            note += m[1] == "F" or m[1] + m[2] == "G"
            told = re.search(r"-(\d+)-(\d+)[-.]", m[4]) or re.match(r"(\d\d+)()[A-G]", m[4])
            note = int(told[1]) if told else note
            velocity = int(told[2]) if told and told[2] else 0
            if note not in by_note or velocity > by_note[note][0]:
                by_note[note] = (velocity, s)
    chosen = {}
    for want in job["notes"]:
        near = min(by_note, key=lambda n: abs(n - want), default=None)
        if near is not None and abs(near - want) <= 3:
            chosen[near] = dict(by_note[near][1], note=near)
    return [chosen[n] for n in sorted(chosen)]


def one(sound_id):
    hits = [s for s in search(f"id:{sound_id}") if s["id"] == sound_id]
    if not hits:
        sys.exit(f"Sound {sound_id} is not there, or not CC0.")
    return hits[0]


def resolve(job):
    if "pack" in job:
        files = notes_of(job)
    else:
        files = [dict(one(z["id"]), **{k: v for k, v in z.items() if k != "id"}) for z in job["sounds"]]
    return job["name"], files


def main(folder):
    jobs = json.load(open(os.path.join(HERE, "sounds.json")))["instruments"]
    lock_path = os.path.join(HERE, "sounds.lock.json")
    lock = json.load(open(lock_path)) if os.path.exists(lock_path) else {}
    lock = {j["name"]: lock[j["name"]] for j in jobs if j["name"] in lock}
    os.makedirs(folder, exist_ok=True)
    with ThreadPoolExecutor(8) as pool:
        for name, files in pool.map(resolve, [j for j in jobs if j["name"] not in lock]):
            lock[name] = files
            print(f"{name}: {len(files)} sounds")
        json.dump(lock, open(lock_path, "w"), indent=1, ensure_ascii=False)
        wanted = {f["id"]: f["url"] for files in lock.values() for f in files}
        missing = [(u, os.path.join(folder, f"{i}.ogg")) for i, u in wanted.items() if not os.path.exists(os.path.join(folder, f"{i}.ogg"))]
        list(pool.map(lambda a: get(*a), missing))
    print(f"{len(wanted)} recordings, {len(missing)} of them new")


if __name__ == "__main__":
    main(sys.argv[1])
