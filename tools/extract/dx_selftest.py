#!/usr/bin/env python3
"""Prove the DX colour gate can FAIL — the check issue #56 says was missing.

Issue #56's finding was that `check-extract.sh` reported "pixel-identical to the machine's own
picture" while a colour bug had put every DX-rendered pixel one value below the game on 2414 of
20480. Both of its fixtures ran the BASE ROM, where `dx_colour` returns None and the renderer uses
the four DMG shades, so the whole DX colour path sat outside the gate. A gate that never renders a
DX pixel cannot fail on a DX fault, however green it is.

This is the other half of that. It takes DX fixtures already captured from the real machine
(screenshot + OAM + state dump + the patched image) and re-runs the REAL `check_extraction.py`
against them with the decoder mutated, one fault at a time.

    tools/extract/dx_selftest.py --dx-image <image> \\
        --fixture 9:4,2:state.txt:screen.png:oam.bin [--fixture ...]

Each mutation must be rejected by AT LEAST ONE fixture, because no single room can see every fault:
a room whose two selector tables agree structurally cannot see "palette taken from the attribute
table", and a room with a non-zero selector cannot see "sentinel read as block $1f". The set is the
gate, so coverage is judged over the set — and anything the set cannot see is printed as a
statement about what the gate still does not check.

It re-implements nothing: a mutation is applied to a COPY of `tools/extract`, and that copy's
`check_extraction.py` does the comparing, so "not caught" means the real check accepted a wrong
decode, not that a model of it here was lenient.
"""

from __future__ import annotations

import argparse
import pathlib
import shutil
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent

# (name, the exact line to mutate, what replaces it, whether the set is REQUIRED to see it)
MUTATIONS: list[tuple[str, str, str, bool]] = [
    (
        "sentinel read as block $1f (the old issue #51 belief)",
        "        return (SENTINEL_BLOCK,",
        "        return (0x1F,   # MUTATION",
        True,
    ),
    (
        "sentinel read as block 0 (white-on-black)",
        "        return (SENTINEL_BLOCK,",
        "        return (0x00,   # MUTATION",
        True,
    ),
    (
        "5-bit expansion back to v * 255 // 31",
        "    return (value << 3) | (value >> 2)",
        "    return value * 255 // 31   # MUTATION",
        True,
    ),
    (
        "palette block taken from the ATTRIBUTE table (issue #53)",
        "    raw = selector(image, map_id, scene, PAL_PAGE_BIAS)",
        "    raw = selector(image, map_id, scene, PAGE_BIAS)   # MUTATION",
        True,
    ),
    (
        "attribute page taken from the PALETTE table",
        "    return selector(image, map_id, scene, PAGE_BIAS)",
        "    return selector(image, map_id, scene, PAL_PAGE_BIAS)   # MUTATION",
        True,
    ),
    (
        "the two selector tables collapsed onto one bias",
        "def selector(image: bytes, map_id: int, scene: int, bias: int) -> int:",
        "def selector(image: bytes, map_id: int, scene: int, bias: int) -> int:  # MUTATION\n"
        "    bias = 0x41",
        True,
    ),
    (
        "block stride $40 -> $20",
        "    at = PAL_BANK * 0x4000 + (PAL_BASE + block * 0x40 - 0x4000)",
        "    at = PAL_BANK * 0x4000 + (PAL_BASE + block * 0x20 - 0x4000)   # MUTATION",
        True,
    ),
    (
        "per-tile palette index not masked to its 3 bits",
        "    return [b & 0x07 for b in image[at:at + 256]]",
        "    return list(image[at:at + 256])   # MUTATION",
        False,
    ),
]

# Why the last one is not required: bank $12 does hold bytes above 7 (3700 of them across 93 of its
# 256 pages, the CGB priority/flip/bank flags), but only a few rooms' tiles land on them — map $01
# (7,5) and map $0f (7,0) — and NEITHER renders clean for reasons of its own, so there is no passing
# fixture that can witness the mask. That is a statement about the gate's reach, printed below, and
# not something to be quietly dropped.
UNCOVERED_REASON = "no passing fixture uses a tile whose page byte carries bits above 2"


def run_check(tools: pathlib.Path, rom: pathlib.Path, dx: pathlib.Path, fixture) -> subprocess.CompletedProcess:
    state, screen, oam = fixture
    return subprocess.run(
        [sys.executable, str(tools / "check_extraction.py"),
         "--rom", str(rom), "--dx-image", str(dx),
         "--state-dump", str(state), "--screenshot", str(screen), "--oam", str(oam)],
        capture_output=True, text=True)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", type=pathlib.Path, required=True, help="the BASE rom (room geometry)")
    ap.add_argument("--dx-image", type=pathlib.Path, required=True)
    ap.add_argument("--fixture", action="append", required=True,
                    metavar="MAP:X,Y|STATE|SCREEN|OAM",
                    help="a captured DX fixture; repeatable. MAP:X,Y is only used for the report.")
    args = ap.parse_args()
    if not args.dx_image.is_file():
        print(f"error: no DX image at {args.dx_image} — CHECKED NOTHING", file=sys.stderr)
        return 2

    fixtures = []
    for raw in args.fixture:
        where, _, paths = raw.partition("|")
        parts = paths.split("|")
        if len(parts) != 3:
            print(f"error: --fixture wants MAP:X,Y|STATE|SCREEN|OAM, not {raw!r} — CHECKED NOTHING",
                  file=sys.stderr)
            return 2
        state, screen, oam = (pathlib.Path(p) for p in parts)
        fixture = (pathlib.Path(state), pathlib.Path(screen), pathlib.Path(oam))
        for path in fixture:
            if not path.is_file():
                print(f"error: no file at {path} — CHECKED NOTHING", file=sys.stderr)
                return 2
        fixtures.append((where, fixture))
    print(f"{len(fixtures)} DX fixture(s): " + ", ".join(w for w, _ in fixtures))

    # Every fixture must pass CLEAN. A red fixture cannot witness a fault: it would reject
    # everything, so every mutation would "pass" while measuring nothing.
    for where, fixture in fixtures:
        clean = run_check(HERE, args.rom, args.dx_image, fixture)
        if clean.returncode != 0:
            print(f"error: fixture {where} does not pass on the CLEAN decoder, so it cannot witness "
                  f"a fault — every mutation would be rejected for the wrong reason. CHECKED "
                  f"NOTHING.", file=sys.stderr)
            print(clean.stdout[-1500:], file=sys.stderr)
            return 2
    print("all fixtures pass on the clean decoder, so each can witness a fault\n")

    source = HERE / "dx_palette.py"
    original = source.read_text()
    failures: list[str] = []
    print(f"{'mutation':58s} caught by")
    print(f"{'-' * 58} " + "-" * 26)
    for name, needle, replacement, required in MUTATIONS:
        if original.count(needle) != 1:
            failures.append(f"{name}: the line to mutate appears {original.count(needle)} times in "
                            f"{source.name}; the mutation would not mean what it claims")
            continue
        caught_by = []
        for where, fixture in fixtures:
            with tempfile.TemporaryDirectory(prefix="dx-mutant-") as tmp:
                tools = pathlib.Path(tmp) / "extract"
                shutil.copytree(HERE, tools, ignore=shutil.ignore_patterns("__pycache__"))
                (tools / "dx_palette.py").write_text(original.replace(needle, replacement))
                result = run_check(tools, args.rom, args.dx_image, fixture)
            if result.returncode != 0:
                caught_by.append(where)
        if caught_by:
            print(f"{name:58s} {', '.join(caught_by)}")
        elif required:
            print(f"{name:58s} NOTHING  <-- outside the gate")
            failures.append(f"{name}: no fixture rejected it, so this fault class is outside the "
                            f"DX colour gate")
        else:
            print(f"{name:58s} nothing ({UNCOVERED_REASON})")

    print()
    if failures:
        for f in failures:
            print(f"SELFTEST FAIL  {f}", file=sys.stderr)
        print(f"{len(failures)} fault class(es) are OUTSIDE the DX colour gate", file=sys.stderr)
        return 1
    required = sum(1 for m in MUTATIONS if m[3])
    print(f"all {required} required decoder mutations were rejected by check_extraction.py against "
          f"this machine's own picture.")
    print("The DX colour path is inside the gate and the gate bites. Sensitivity per fault class is "
          "the table above.")
    return 0


if __name__ == "__main__":
    sys.exit(main())