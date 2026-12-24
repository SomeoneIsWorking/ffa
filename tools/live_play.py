#!/usr/bin/env python3
"""Play the game by hand from a shell: press some keys, look at the picture, choose the next ones.

    python3 tools/live_play.py start [SAVE]          # a save of tools/play_story.lua, or the title screen
    python3 tools/live_play.py do right:40 up+z:6 look wait:30
    python3 tools/live_play.py undo                  # forgets the last `do`
    python3 tools/live_play.py keep                  # goes on from here: the room is entered anew, as a save's is

A `do` presses all keys since the start or the last keep again, tick for tick the same, so the game never waits for an answer
and holds nothing between two looks. Pictures and keys lie in scratch/live/NAME. Hidden window, silent, colours on.
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))
import bootstrap  # noqa: E402
from capture_scene import hidden_fork  # noqa: E402


def play(folder: Path, colour: str, keep: Path | None = None) -> int:
    turns = (folder / "turns").read_text().splitlines()
    # Only the newest turn is looked at; the ones before it are pressed through.
    pressed = [" ".join(word for word in turn.split() if word != "look") for turn in turns[:-1]] + turns[-1:]
    (folder / "keys").write_text("\n".join(pressed))
    for picture in folder.glob("look-*.png"):
        picture.unlink()
    command = [str(hidden_fork()), "--hidden", str(ROOT), "--live", str(folder), "--live-rom",
               str(bootstrap.discover_rom(None, ROOT)), "--live-colour", colour]
    if (folder / "save").exists():
        command += ["--live-save", str(folder / "save")]
    if keep:
        command += ["--live-keep", str(keep)]
    result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, check=False, timeout=170)
    print((result.stdout + result.stderr).strip())
    return result.returncode


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--name", default="game")
    parser.add_argument("--colour", choices=("gb", "colour"), default="colour")
    parser.add_argument("action", choices=("start", "do", "undo", "keep"))
    parser.add_argument("words", nargs="*")
    args = parser.parse_args()
    folder = ROOT / "scratch" / "live" / args.name
    turns = folder / "turns"
    if args.action == "start":
        shutil.rmtree(folder, ignore_errors=True)
        folder.mkdir(parents=True)
        if args.words:
            shutil.copyfile(args.words[0], folder / "save")
        turns.write_text("wait:60\n")
        return play(folder, args.colour)
    lines = turns.read_text().splitlines()
    if args.action == "do":
        turns.write_text("\n".join([*lines, " ".join(args.words)]) + "\n")
        return play(folder, args.colour)
    if args.action == "undo":
        turns.write_text("\n".join(lines[:-1]) + "\n")
        return 0
    code = play(folder, args.colour, folder / "next")
    if code == 0:
        (folder / "next").replace(folder / "save")
        turns.write_text("wait:60\n")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
