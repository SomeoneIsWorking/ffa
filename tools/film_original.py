#!/usr/bin/env python3
"""Film the original, played by somebody's key recording of it, for the comparison with our game (plan 0196).

    python3 tools/film_original.py MOVIE [--frames N]

MOVIE is a BizHawk movie (.bk2), or the zip TASVideos hands out with one in it: https://tasvideos.org/10461S is prieR57's run
of the USA cartridge without the warp glitch (CC BY 2.0). The user's own ROM is played in SameBoy; film.mp4 and film.log land in
env-assets/compare/original and stay on this machine.
"""

from __future__ import annotations

import argparse
import io
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import bootstrap  # noqa: E402

FRAMES_PER_SECOND = 59.7275
EVERY = 4
# ffa::gb::Button's order, against the columns of BizHawk's log: Up Down Left Right Start Select B A Power.
COLUMNS = (3, 2, 0, 1, 7, 6, 5, 4)
# The recorder's machine shows the real boot screen, ours a short one; and after each of the run's four soft resets with a
# Continue ours is one frame quicker. Found by search: anything else falls out of step within some rooms.
SKIP = -252
SHIFTS = ("177205:-1", "201697:-1", "205057:-1", "208471:-1")


def pad_log(movie: Path) -> bytes:
    data = movie.read_bytes()
    with zipfile.ZipFile(io.BytesIO(data)) as outer:
        inner = [name for name in outer.namelist() if name.endswith(".bk2")]
        if inner:
            data = outer.read(inner[0])
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        lines = archive.read("Input Log.txt").decode().splitlines()
    frames = bytearray()
    for line in lines:
        if line.startswith("|"):
            frames.append(sum(1 << bit for bit, column in enumerate(COLUMNS) if line[1 + column] != "."))
    return bytes(frames)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("movie", type=Path)
    parser.add_argument("--frames", type=int, help="only so many of the recording's frames")
    parser.add_argument("--out", type=Path, default=ROOT / "env-assets" / "compare" / "original")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    keys = args.out / "keys.bin"
    keys.write_bytes(pad_log(args.movie)[:args.frames])
    play = [str(ROOT / "build" / "ffa-original-film"), "--project-dir", str(ROOT), "--rom", str(bootstrap.discover_rom(None, ROOT)),
            "--keys", str(keys), "--log", str(args.out / "film.log"), "--skip", str(SKIP), "--every", str(EVERY)]
    if not args.frames:
        play += ["--tail", "36000"]
    for shift in SHIFTS:
        play += ["--shift", shift]
    encode = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "160x144",
              "-r", str(FRAMES_PER_SECOND / EVERY), "-i", "-", "-vf", "scale=480:432:flags=neighbor", "-c:v", "libx264",
              "-preset", "veryfast", "-crf", "23", "-g", "30", "-pix_fmt", "yuv420p", "-threads", "2", str(args.out / "film.mp4")]
    with subprocess.Popen(play, stdout=subprocess.PIPE) as player:
        encoded = subprocess.run(encode, stdin=player.stdout, check=False).returncode
    return player.returncode or encoded


if __name__ == "__main__":
    raise SystemExit(main())
