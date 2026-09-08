#!/usr/bin/env python3
"""Provision and launch the native LÖVE2D development target."""

from __future__ import annotations

import argparse
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Launch the native FFA LÖVE2D game.")
    parser.add_argument("--love", type=Path, help="LÖVE executable to use")
    parser.add_argument(
        "love_args",
        nargs=argparse.REMAINDER,
        help="optional LÖVE arguments after an explicit -- separator",
    )
    args = parser.parse_args(argv)
    passthrough = args.love_args
    if passthrough[:1] == ["--"]:
        passthrough = passthrough[1:]
    project_root = Path(__file__).resolve().parent

    love = find_love(args.love)
    if love is None:
        print_missing_love()
        return 2
    return run_child([str(love), str(project_root), *passthrough], project_root)


def run_child(command: list[str], project_root: Path) -> int:
    """Return the child status, translating a user interrupt without exposing Python internals."""
    try:
        return subprocess.run(command, cwd=project_root, check=False).returncode
    except KeyboardInterrupt:
        return 130


def find_love(explicit: Path | None) -> Path | None:
    candidates: list[Path] = []
    if explicit is not None:
        candidates.append(explicit)
    configured = os.environ.get("LOVE_BIN", "").strip()
    if configured:
        candidates.append(Path(configured))
    for name in ("love", "love-11.5", "love-11.4"):
        resolved = shutil.which(name)
        if resolved:
            candidates.append(Path(resolved))

    seen: set[Path] = set()
    for candidate in candidates:
        resolved = candidate.expanduser()
        if not resolved.is_absolute():
            resolved = (Path.cwd() / resolved).resolve()
        else:
            resolved = resolved.resolve()
        if resolved in seen:
            continue
        seen.add(resolved)
        if resolved.is_file() and os.access(resolved, os.X_OK):
            return resolved
    return None


def print_missing_love() -> None:
    system = platform.system()
    print("error: LÖVE 11.5 executable was not found.", file=sys.stderr)
    print("Set LOVE_BIN=/path/to/love or install LÖVE, then rerun ./run.sh.", file=sys.stderr)
    if system == "Darwin":
        print("Homebrew: brew install --cask love", file=sys.stderr)
    elif system == "Linux":
        print("Fedora/RHEL: sudo dnf install love", file=sys.stderr)
        print("Debian/Ubuntu: sudo apt install love", file=sys.stderr)
    elif system == "Windows":
        print("Install LÖVE 11.5 from https://love2d.org and set LOVE_BIN.", file=sys.stderr)
    else:
        print("Install LÖVE 11.5 from https://love2d.org and set LOVE_BIN.", file=sys.stderr)


if __name__ == "__main__":
    raise SystemExit(main())
