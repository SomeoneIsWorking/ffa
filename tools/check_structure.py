#!/usr/bin/env python3
"""Fail when a legacy monolith grows or a new first-party source becomes one."""

from __future__ import annotations

from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
LEGACY_LIMITS = {
    "godot/app/native_game_session.gd": 821,
    "src/main.cpp": 2000,
    "src/world/diorama_mesh.cpp": 800,
    "src/render/diorama.cpp": 720,
    "src/probe/explorer.cpp": 815,
}
DEFAULT_LIMIT = 700


def line_count(path: Path) -> int:
    return len(path.read_text(encoding="utf-8").splitlines())


def main() -> int:
    failures: list[str] = []
    checked = 0
    for folder in (ROOT / "godot", ROOT / "src", ROOT / "tests"):
        for path in sorted(folder.rglob("*")):
            if path.suffix not in {".cpp", ".gd", ".h"}:
                continue
            checked += 1
            relative = path.relative_to(ROOT).as_posix()
            limit = LEGACY_LIMITS.get(relative, DEFAULT_LIMIT)
            lines = line_count(path)
            if lines > limit:
                failures.append(f"{relative}: {lines} lines exceeds {limit}")

    if failures:
        print("structure check failed:", file=sys.stderr)
        for failure in failures:
            print(f"  {failure}", file=sys.stderr)
        return 1
    print(
        f"structure check: {checked} files; new-file cap {DEFAULT_LIMIT}; "
        f"{len(LEGACY_LIMITS)} legacy ratchets"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
