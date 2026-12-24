#!/usr/bin/env python3
"""Film the scripted player's run through our game, chapter by chapter, for the comparison with the original (plan 0196).

    python3 tools/film_story.py [--first N] [--last N]

Each chapter leaves NN.mp4, NN.log (what happened at which tick) and NN.save in env-assets/compare/ours. The films hold the
game's pictures: they stay on this machine. Hidden window, silent.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))
import bootstrap  # noqa: E402
from capture_scene import hidden_fork  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--first", type=int, default=1)
    parser.add_argument("--last", type=int, default=99)
    parser.add_argument("--colour", choices=("gb", "colour"), default="colour")
    parser.add_argument("--out", type=Path, default=ROOT / "env-assets" / "compare" / "ours")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    command = [str(hidden_fork()), "--hidden", str(ROOT), "--film", str(args.out), "--live-rom",
               str(bootstrap.discover_rom(None, ROOT)), "--live-colour", args.colour,
               "--film-first", str(args.first), "--film-last", str(args.last)]
    return subprocess.run(command, cwd=ROOT, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
