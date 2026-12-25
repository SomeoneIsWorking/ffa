#!/usr/bin/env python3
"""Film the shots of a trailer in our game: camera moves through its places, no menus, 60 pictures a second.

    python3 tools/film_teaser.py SHOTS.lua OUT [--size 3840x2160] [--only NAME,NAME] [--stills]

tools/story/teaser.lua says what a shot is. The film is half --size, which smooths FFA's pixels as they move. --stills takes only each
shot's first, middle and last picture. Hidden window, silent; run it through build_turn.py --game. The films stay on this machine.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT / "tools")]
import bootstrap  # noqa: E402
from capture_scene import hidden_fork  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("shots", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--size", default="3840x2160")
    parser.add_argument("--only")
    parser.add_argument("--stills", action="store_true")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    command = [str(hidden_fork()), "--hidden", str(ROOT), "--teaser", str(args.shots.resolve()), "--teaser-out", str(args.out.resolve()),
               "--teaser-size", args.size, "--live-rom", str(bootstrap.discover_rom(None, ROOT))]
    command += ["--teaser-only", args.only] if args.only else []
    command += ["--teaser-stills"] if args.stills else []
    return subprocess.run(command, cwd=ROOT, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
