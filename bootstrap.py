#!/usr/bin/env python3
"""Provision and launch the native Godot development target."""

from __future__ import annotations

import argparse
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path


PROJECT_SCENE = "res://godot/game.tscn"
PROVISION_SCRIPT = "res://godot/app/native_asset_provision.gd"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Launch the native FFA Godot game.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--editor", action="store_true", help="open the project in Godot's editor")
    mode.add_argument("--check", action="store_true", help="run the non-launching Godot project checks")
    mode.add_argument(
        "--provision", action="store_true", help="build the private FFA asset cache without launching"
    )
    parser.add_argument("--godot", type=Path, help="Godot executable to use")
    args, passthrough = parser.parse_known_args(argv)
    project_root = Path(__file__).resolve().parent

    godot = find_godot(args.godot)
    if godot is None:
        print_missing_godot()
        return 2

    if args.check:
        command = [sys.executable, str(project_root / "tools" / "check_godot_project.py")]
        return subprocess.run(command, cwd=project_root, check=False).returncode

    if args.provision:
        command = [str(godot), "--headless", "--path", str(project_root), "--script", PROVISION_SCRIPT]
        command.extend(passthrough)
        return subprocess.run(command, cwd=project_root, check=False).returncode

    command = [str(godot), "--path", str(project_root)]
    if args.editor:
        command.append("--editor")
    else:
        command.extend(["--scene", PROJECT_SCENE])
    command.extend(passthrough)
    return subprocess.run(command, cwd=project_root, check=False).returncode


def find_godot(explicit: Path | None) -> Path | None:
    candidates: list[Path] = []
    if explicit is not None:
        return executable_path(explicit)
    configured = os.environ.get("GODOT_BIN", "").strip()
    if configured:
        return executable_path(Path(configured))
    for name in ("godot", "godot4"):
        resolved = shutil.which(name)
        if resolved:
            candidates.append(Path(resolved))

    dev_root = Path.home() / "dev"
    if dev_root.is_dir():
        candidates.extend(sorted(dev_root.glob("Godot*/Godot*"), reverse=True))

    seen: set[Path] = set()
    for candidate in candidates:
        resolved = executable_path(candidate)
        if resolved is None:
            continue
        if resolved in seen:
            continue
        seen.add(resolved)
        return resolved
    return None


def executable_path(candidate: Path) -> Path | None:
    resolved = candidate.expanduser()
    if not resolved.is_absolute():
        resolved = (Path.cwd() / resolved).resolve()
    else:
        resolved = resolved.resolve()
    if resolved.is_file() and os.access(resolved, os.X_OK):
        return resolved
    return None


def print_missing_godot() -> None:
    system = platform.system()
    print("error: Godot 4 executable was not found.", file=sys.stderr)
    print("Set GODOT_BIN=/path/to/Godot or install Godot, then rerun ./run.sh.", file=sys.stderr)
    if system == "Darwin":
        print("Homebrew: brew install --cask godot", file=sys.stderr)
    elif system == "Linux":
        print("Fedora/RHEL: sudo dnf install godot", file=sys.stderr)
        print("Debian/Ubuntu: sudo apt install godot", file=sys.stderr)
    elif system == "Windows":
        print("winget: winget install GodotEngine.GodotEngine", file=sys.stderr)
    else:
        print("Install Godot 4 from its official distribution for this platform.", file=sys.stderr)


if __name__ == "__main__":
    raise SystemExit(main())
