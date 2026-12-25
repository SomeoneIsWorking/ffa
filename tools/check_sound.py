#!/usr/bin/env python3
"""Do our songs and sound effects sound like the original's? (issue 0254)

    python3 tools/check_sound.py [--music ID]... [--effect ID]... [--keep DIR]

The other sound checks compare register writes. This one compares what is heard: the user's ROM played by SameBoy
(build/ffa-original-sound) against ours (love/oracle/sound.lua). Both become a picture of loudness per half-tone and 1/60 s,
and the two pictures must agree (their correlation, 1 = the same). Without arguments it takes every song, every effect, and an
effect over a song. The recordings are the game's own sound: --keep only into a folder git ignores.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import bootstrap  # noqa: E402

RATE = 32768
SONGS, EFFECTS = 30, 37
SONG_FRAMES, EFFECT_FRAMES = 1200, 120
# An effect over the title's song, which gives channel 1 up and gets it back.
TOGETHER = ((1, 1), (1, 14), (3, 6))
GOOD_ENOUGH = 0.9
POP, RING = RATE // 15, RATE // 40
SILENT = 60  # a peak below this is nothing to hear


def original(music: int, effect: int, at: int, frames: int) -> np.ndarray:
    command = [ROOT / "build" / "ffa-original-sound", "--project-dir", ROOT, "--rom", bootstrap.discover_rom(None, ROOT),
               "--music", music, "--effect", effect, "--effect-frame", at, "--frames", frames]
    return samples(command)


def ours(music: int, effect: int, at: int, frames: int) -> np.ndarray:
    return samples(["luajit", ROOT / "love" / "oracle" / "sound.lua", ROOT, music, effect, at, frames])


def samples(command: list) -> np.ndarray:
    done = subprocess.run([str(part) for part in command], stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    if done.returncode:
        raise SystemExit(f"{command[0]} failed: {done.stderr.decode()[-500:]}")
    return np.frombuffer(done.stdout, dtype="<i2").astype(float)


def picture(sound: np.ndarray, start: int, count: int) -> np.ndarray:
    """Loudness of each half-tone from 65 Hz to 7 kHz, one row per 1/60 s. Above that the two only differ in how
    they round a square wave's corners."""
    size, hop = 2048, RATE // 60
    padded = np.concatenate([np.zeros(size // 2), sound, np.zeros(size + count * hop)])
    window = np.hanning(size)
    rows = np.stack([np.abs(np.fft.rfft(padded[start + row * hop:start + row * hop + size] * window)) for row in range(count)])
    frequencies = np.fft.rfftfreq(size, 1 / RATE)
    tones = np.round(12 * np.log2(np.maximum(frequencies, 1) / 65.4)).astype(int)
    bands = [rows[:, tones == tone].max(axis=1) for tone in range(82) if (tones == tone).any()]
    return np.log1p(np.stack(bands, axis=1) / 2000)


def likeness(theirs: np.ndarray, mine: np.ndarray, frames: int) -> float:
    """The best agreement with ours moved by up to four frames: a request is taken up at a slightly different moment."""
    if max(np.abs(theirs).max(), np.abs(mine).max()) < SILENT:
        return 1.0
    count = frames - 8
    reference = picture(theirs, 4 * (RATE // 60), count).ravel()
    best = -1.0
    for shift in range(-4 * 546, 4 * 546, 137):
        other = picture(mine, 4 * (RATE // 60) + shift, count).ravel()
        if other.std() > 0 and reference.std() > 0:
            best = max(best, float(np.corrcoef(reference, other)[0, 1]))
    return best


def without_pop(theirs: np.ndarray, mine: np.ndarray) -> np.ndarray:
    """With no song on, the original pops as an effect gives channel 1 back with both its sides off (0f:414d). We leave the pop
    out, so up to POP of theirs is dropped where ours has gone quiet; anything longer stays in and fails."""
    sounding = np.flatnonzero(np.abs(mine) > SILENT)
    end = max(0, sounding[-1] + 1 - RING) if len(sounding) else 0
    rest = np.flatnonzero(np.abs(theirs[end:]) > SILENT)
    return np.where(np.arange(len(theirs)) < end, theirs, 0) if len(rest) and rest[-1] - rest[0] < POP else theirs


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--music", type=int, action="append", default=[])
    parser.add_argument("--effect", type=int, action="append", default=[])
    parser.add_argument("--keep", type=Path, help="write the recordings here")
    args = parser.parse_args()
    cases = [(song, 0) for song in args.music] + [(0, effect) for effect in args.effect]
    if not cases:
        cases = [(song, 0) for song in range(1, SONGS + 1)] + [(0, effect) for effect in range(1, EFFECTS + 1)] + list(TOGETHER)
    wrong = 0
    for music, effect in cases:
        frames, at = (SONG_FRAMES, 0) if not effect else (EFFECT_FRAMES, 8) if not music else (300, 120)
        theirs, mine = original(music, effect, at, frames), ours(music, effect, at, frames)
        name = " + ".join(part for part in (f"song {music:2}" if music else "", f"effect {effect:2}" if effect else "") if part)
        if args.keep:
            args.keep.mkdir(parents=True, exist_ok=True)
            for whose, sound in (("original", theirs), ("ours", mine)):
                (args.keep / f"{music:02}-{effect:02}-{whose}.pcm").write_bytes(sound.astype("<i2").tobytes())
        if not music:
            theirs = without_pop(theirs, mine)
        alike = likeness(theirs, mine, frames)
        good = alike >= GOOD_ENOUGH
        wrong += not good
        print(f"{'ok   ' if good else 'WRONG'} {name:22} {alike:.3f}  loudest {np.abs(theirs).max():6.0f} {np.abs(mine).max():6.0f}")
    print(f"{len(cases) - wrong} of {len(cases)} sound like the original")
    return 1 if wrong else 0


if __name__ == "__main__":
    raise SystemExit(main())
