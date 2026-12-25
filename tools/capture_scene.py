#!/usr/bin/env python3
"""Render named scenes of the shipping App in the fork's hidden-window mode to PNGs.

    uv run --frozen python tools/capture_scene.py                   # every scene
    uv run --frozen python tools/capture_scene.py topple cave --suffix=-after
    uv run --frozen python tools/capture_scene.py view-76-26-12 view-40-51-16 --sheet=west --size=960x540 --columns=1
    uv run --frozen python tools/capture_scene.py --check           # the gate's proof

Each scene is reached through love/app/render_capture.lua's route over the App selftests' walks and
written to scratch/screenshots/<scene><suffix>.png, or with --sheet all of them together on one picture. The window is unmapped on the user's own display
session; the run is silent and an error exits non-zero.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import bootstrap  # noqa: E402

HILLSIDE = ("hill-hut", "hill-landing", "hill-ledges", "hill-east", "hill-meadow", "hill-woods", "hill-lake",
            "hill-desert", "hill-stairs", "hill-vine", "hill-south-exit", "meadow-bridge", "meadow-wood", "meadow-field", "meadow-pond", "meadow-lake",
            "hill-whole")
SCENES = ("title", "spawn", "options", "naming", "menu", "key-items", "gear-found", "gear-replaces", "fanfare", "level-up", "weapon-wheel", "magic-wheel", "locked-door", "secret-wall-shut", "secret-wall-broken", "desert-cave-shut", "desert-cave-open", "topple", "topple-inn", "cave", "overview", "bogards-house", "bogards-shutter", *HILLSIDE)
# The player at a picture cell of the overworld, or WIDTH cells of the designed world around it.
MADE_UP = re.compile(r"cell-\d+-\d+|view-\d+-\d+-\d+|place-[0-9a-f]{2}-\d+-\d+(-\d+)?|dungeon-[a-z-]+(-\d+)?"
                     r"|boss-\d+-\d+|attack-\d+-\d+|spell-\d-\d+|fall-\d+|hurt-\d+|bossfall-\d+-\d+|ending-\d+|(?:felling|cutting)-\d+-\d+-[a-z]+-\d+|ride-chocobo[a-z]*-\d+-\d+")
COLOUR_MODES = ("gb", "colour")
OUTPUT_DIRECTORY = ROOT / "scratch" / "screenshots"
HIDDEN_HELP_MARKER = "love --hidden path/to/game"
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
# The gate renders with the ROM the Lua selftest already reads.
GATE_ROM = ROOT / "third_party" / "FFA-Disassembly" / "rom.gb"
GATE_SCENE = "spawn"
TIMEOUT_SECONDS = 300


class CaptureError(RuntimeError):
    """A capture could not run or did not produce a picture."""


def hidden_fork() -> Path:
    fork = bootstrap.find_love(None, ROOT)
    if fork is None:
        bootstrap.print_missing_love()
        raise CaptureError("the maintained LÖVE fork was not found")
    usage = subprocess.run([str(fork), "--help"], capture_output=True, text=True, check=False)
    if HIDDEN_HELP_MARKER not in usage.stdout:
        raise CaptureError(f"{fork} has no --hidden mode; rebuild the maintained fork")
    if not (os.environ.get("WAYLAND_DISPLAY") or os.environ.get("DISPLAY")):
        raise CaptureError("hidden-window capture needs the user's display session (WAYLAND_DISPLAY or DISPLAY)")
    return fork


def capture(fork: Path, scene: str, rom: Path, output: Path, colour_mode: str = "gb",
            lean: str | None = None, vines: str = "custom", fire: str = "burning", tree: str = "ffa", touch: bool = False, layout: list[str] | None = None) -> Path:
    output.parent.mkdir(parents=True, exist_ok=True)
    output.unlink(missing_ok=True)
    command = [str(fork), "--hidden", str(ROOT), "--capture-scene", scene, "--capture-colour", colour_mode,
               "--capture-rom", str(rom), "--capture-output", str(output)]
    if vines == "ffa":
        command += ["--capture-vines", vines]
    if fire == "drawn":
        command += ["--capture-fire", fire]
    if tree != "ffa":
        command += ["--capture-tree", tree]
    if touch:
        command += ["--capture-touch", "on"]
    command += layout or []
    if lean:
        command += ["--capture-lean", lean]
    result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, check=False,
                            timeout=TIMEOUT_SECONDS)
    if result.returncode != 0:
        raise CaptureError(f"scene {scene} exited {result.returncode}:\n{result.stdout}{result.stderr}")
    if not output.is_file() or output.stat().st_size <= len(PNG_SIGNATURE):
        raise CaptureError(f"scene {scene} wrote no picture to {output}")
    if output.read_bytes()[: len(PNG_SIGNATURE)] != PNG_SIGNATURE:
        raise CaptureError(f"scene {scene} wrote {output}, which is not a PNG")
    return output


def check() -> int:
    """The gate's proof that the tool runs: one scene, exit 0, a non-empty PNG."""
    try:
        written = capture(hidden_fork(), GATE_SCENE, GATE_ROM, OUTPUT_DIRECTORY / f"gate-{GATE_SCENE}.png")
    except CaptureError as error:
        print(f"scene capture check failed: {error}", file=sys.stderr)
        return 1
    print(f"scene capture check: {GATE_SCENE} rendered hidden to {written.relative_to(ROOT)} "
          f"({written.stat().st_size} bytes)")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("scenes", nargs="*", metavar="SCENE",
                        help=f"scenes to render (default all): {', '.join(SCENES)}; also cell-X-ROW and "
                             "view-X-ROW-WIDTH, picture cells of the overworld, and place-MAP-X-ROW[-WIDTH] and boss-ID-TICKS")
    parser.add_argument("--rom", type=Path, help="FFA base ROM (default: FFA_ROM, .env or a drop-in)")
    parser.add_argument("--suffix", default="", help="appended to each PNG's name, e.g. --suffix=-before")
    parser.add_argument("--colour", choices=(*COLOUR_MODES, "both"), default="gb",
                        help="Game Boy shades, the authored colour palettes (adds -colour to the name), or both")
    parser.add_argument("--vines", choices=("custom", "ffa"), default="custom", help="the twining vines or FFA's own")
    parser.add_argument("--fire", choices=("burning", "drawn"), default="burning", help="burning fires or the drawn ones")
    parser.add_argument("--tree", choices=("ffa", "ancient", "hanging"), default="ffa", help="which Mana Tree: FFA's own, the ancient or the hanging one")
    parser.add_argument("--hud", choices=("ffa", "minimal"), default="ffa", help="FFA's status bar or the minimal one")
    parser.add_argument("--touch", action="store_true", help="with the buttons a phone shows")
    parser.add_argument("--moments", type=int, default=1, help="with --sheet and one scene: so many pictures of it, 1/30 s apart")
    parser.add_argument("--lean", metavar="YAW,PITCH", help="degrees the camera leans off its place, e.g. --lean=6,-3")
    parser.add_argument("--size", metavar="WxH", help="pixels of each picture, e.g. --size=960x540; a view shows its WIDTH cells across it")
    parser.add_argument("--sheet", metavar="NAME", help="lay all the scenes on one picture of this name")
    parser.add_argument("--columns", type=int, default=2, help="pictures to a row of the sheet (default 2)")
    parser.add_argument("--check", action="store_true", help="render the gate scene and verify the PNG")
    args = parser.parse_args(argv)
    if unknown := [scene for scene in args.scenes if scene not in SCENES and not MADE_UP.fullmatch(scene)]:
        parser.error(f"unknown scene {', '.join(unknown)}; choose from {', '.join(SCENES)}, cell-X-ROW, view-X-ROW-WIDTH")
    if args.size and not re.fullmatch(r"\d+x\d+", args.size):
        parser.error("--size is WIDTHxHEIGHT")
    if args.sheet and not args.scenes:
        parser.error("--sheet needs its scenes named")
    if args.check:
        return check()
    try:
        rom = bootstrap.discover_rom(args.rom, ROOT)
    except bootstrap.RomConfigurationError as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    if rom is None:
        print("error: no FFA ROM; pass --rom or set FFA_ROM", file=sys.stderr)
        return 2
    try:
        fork = hidden_fork()
        modes = COLOUR_MODES if args.colour == "both" else (args.colour,)
        size = args.size or ("960x720" if args.sheet else None)
        layout = ["--capture-size", size] if size else []
        if args.hud != "ffa":
            layout += ["--capture-hud", args.hud]
        if args.sheet:
            layout += ["--capture-columns", str(min(args.columns, max(args.moments, len(args.scenes))))]
        if args.moments > 1:
            if not args.sheet or len(args.scenes) != 1:
                parser.error("--moments needs --sheet and one scene")
            layout += ["--capture-moments", str(args.moments)]
        for scene in ["+".join(args.scenes)] if args.sheet else args.scenes or SCENES:
            for mode in modes:
                name = f"{args.sheet or scene}{args.suffix}{'' if mode == 'gb' else '-colour'}.png"
                written = capture(fork, scene, rom, OUTPUT_DIRECTORY / name, mode, args.lean, args.vines, args.fire, args.tree, args.touch, layout)
                print(f"{scene} ({mode}): {written.relative_to(ROOT)}")
    except CaptureError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
