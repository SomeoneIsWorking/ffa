#!/usr/bin/env python3
"""Compare Ice steering through the real guest entry and shipping native attack executor."""

from __future__ import annotations

import argparse
from pathlib import Path
import subprocess

from check_godot_project import find_godot


REPO = Path(__file__).resolve().parents[1]
TRACE = REPO / "scratch" / "tests" / "steerable-attack-oracle" / "guest.jsonl"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    godot = find_godot()
    if godot is None:
        parser.error("Godot 4 not found; install it or set GODOT_BIN")
    if not args.selftest:
        TRACE.parent.mkdir(parents=True, exist_ok=True)
        for command in (
            ["cmake", "--build", "build", "--target", "ffa-steerable-attack-oracle"],
            [str(REPO / "scripts" / "build-rom.sh")],
            [str(REPO / "build" / "ffa-steerable-attack-oracle"), "--project-dir", str(REPO), "--out", str(TRACE)],
        ):
            subprocess.run(command, cwd=REPO, check=True)
    command = [str(godot), "--headless", "--path", str(REPO), "--script",
               "res://godot/game/steerable_attack_oracle_runner.gd", "--"]
    command += ["--selftest"] if args.selftest else ["--guest", str(TRACE)]
    result = subprocess.run(command, cwd=REPO, capture_output=True, text=True, check=False)
    output = result.stdout + result.stderr
    print(output, end="")
    # Godot can finish a SceneTree script with exit zero after an uncaught script error.
    return result.returncode or (1 if "SCRIPT ERROR" in output or "Parse Error" in output else 0)


if __name__ == "__main__":
    raise SystemExit(main())
