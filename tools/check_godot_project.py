#!/usr/bin/env python3
"""Load the Godot project and fail on script errors without opening a window."""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import subprocess
import sys


def godot_candidates() -> list[Path]:
    candidates: list[Path] = []
    configured = os.environ.get("GODOT_BIN")
    if configured:
        candidates.append(Path(configured).expanduser())
    for name in ("godot", "godot4"):
        resolved = shutil.which(name)
        if resolved:
            candidates.append(Path(resolved))
    dev_root = Path.home() / "dev"
    if dev_root.is_dir():
        for path in sorted(dev_root.glob("Godot*/Godot*")):
            if path.is_file() and os.access(path, os.X_OK):
                candidates.append(path)
    return candidates


def find_godot() -> Path | None:
    seen: set[Path] = set()
    for candidate in godot_candidates():
        resolved = candidate.resolve()
        if resolved in seen:
            continue
        seen.add(resolved)
        if resolved.is_file() and os.access(resolved, os.X_OK):
            return resolved
    return None


def main() -> int:
    godot = find_godot()
    if godot is None:
        print("Godot 4 executable not found.", file=sys.stderr)
        print("Set GODOT_BIN to a Godot 4 executable or install it with:", file=sys.stderr)
        if sys.platform == "darwin":
            print("  brew install --cask godot", file=sys.stderr)
        elif sys.platform.startswith("linux"):
            print("  sudo dnf install godot", file=sys.stderr)
            print("  # Debian/Ubuntu alternative: sudo apt install godot", file=sys.stderr)
        elif sys.platform == "win32":
            print("  winget install GodotEngine.GodotEngine", file=sys.stderr)
        return 2

    project_root = Path(__file__).resolve().parents[1]
    command = [str(godot), "--headless", "--path", str(project_root), "--editor", "--quit"]
    result = subprocess.run(command, capture_output=True, text=True, check=False)
    output = result.stdout + result.stderr
    failures = [line for line in output.splitlines() if "SCRIPT ERROR" in line or "Parse Error" in line]
    if result.returncode != 0 or failures:
        print(f"Godot project check failed using {godot}", file=sys.stderr)
        print(output, file=sys.stderr)
        return result.returncode or 1
    print(f"Godot project check: editor load passed using {godot}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
