#!/usr/bin/env python3
"""Provision and launch the native LÖVE2D development target."""

from __future__ import annotations

import argparse
import hashlib
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

BASE_ROM_SIZE = 0x40000
BASE_ROM_SHA1 = "8b93c55ee2660c60cf86dd70058f96ace98782c8"
MAX_ARCHIVE_BYTES = 64 * 1024 * 1024
ROM_ENV_KEYS = ("FFA_ROM", "GODOT_FFA_ROM")
ROM_DROP_INS = ("ffa.gb", "rom.gb", "Final Fantasy Adventure (USA).gb")


class RomConfigurationError(ValueError):
    """A configured ROM cannot be used by the native product."""


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Launch the native FFA LÖVE2D game.")
    parser.add_argument("--love", type=Path, help="LÖVE executable to use")
    parser.add_argument("--rom", type=Path, help="validated FFA base ROM to pass to LÖVE")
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
    try:
        rom = discover_rom(args.rom, project_root)
    except RomConfigurationError as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    command = [str(love), str(project_root)]
    if rom is not None:
        command.extend(["--ffa-rom", str(rom)])
    command.extend(passthrough)
    return run_child(command, project_root)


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


def discover_rom(explicit: Path | None, project_root: Path) -> Path | None:
    """Resolve one user ROM without making the LÖVE process own configuration policy."""
    configured: list[tuple[Path, str]] = []
    if explicit is not None:
        configured.append((explicit, "--rom"))
    for key in ROM_ENV_KEYS:
        value = os.environ.get(key, "").strip()
        if value:
            configured.append((Path(value), key))
            break
    if not configured:
        dotenv = project_root / ".env"
        if dotenv.is_file():
            values = read_dotenv(dotenv)
            for key in ROM_ENV_KEYS:
                if values.get(key, "").strip():
                    configured.append((Path(values[key].strip()), f"{dotenv.name}:{key}"))
                    break
    if configured:
        path, source = configured[0]
        return validate_source_path(resolve_user_path(path, project_root), source)

    candidates = [project_root / name for name in ROM_DROP_INS if (project_root / name).is_file()]
    if len(candidates) > 1:
        names = ", ".join(str(path.name) for path in candidates)
        raise RomConfigurationError(f"multiple repo-local FFA ROM drop-ins found: {names}")
    if candidates:
        return validate_source_path(candidates[0], "repo-local drop-in")
    return None


def validate_source_path(path: Path, source: str) -> Path:
    """Validate cheap launcher prerequisites; LÖVE owns content identity for ZIP sources."""
    if path.suffix.lower() == ".zip":
        if not path.is_file():
            raise RomConfigurationError(f"FFA archive selected by {source} does not exist: {path}")
        try:
            size = path.stat().st_size
        except OSError as error:
            raise RomConfigurationError(f"could not inspect FFA archive selected by {source}: {error}") from error
        if size > MAX_ARCHIVE_BYTES:
            raise RomConfigurationError(
                f"FFA archive at {path} has {size} bytes; the limit is {MAX_ARCHIVE_BYTES}"
            )
        return path.resolve()
    return validate_rom_path(path, source)


def read_dotenv(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for line_number, raw_line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[7:].strip()
        if "=" not in line:
            raise RomConfigurationError(f"malformed {path} line {line_number}: expected KEY=value")
        key, value = (part.strip() for part in line.split("=", 1))
        if key not in ROM_ENV_KEYS:
            continue
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        values[key] = value
    return values


def resolve_user_path(path: Path, project_root: Path) -> Path:
    expanded = path.expanduser()
    return expanded if expanded.is_absolute() else (project_root / expanded)


def validate_rom_path(path: Path, source: str) -> Path:
    if not path.is_file():
        raise RomConfigurationError(f"FFA ROM selected by {source} does not exist: {path}")
    try:
        data = path.read_bytes()
    except OSError as error:
        raise RomConfigurationError(f"could not read FFA ROM selected by {source}: {error}") from error
    if len(data) != BASE_ROM_SIZE:
        raise RomConfigurationError(f"FFA ROM at {path} has {len(data)} bytes; expected {BASE_ROM_SIZE}")
    digest = hashlib.sha1(data).hexdigest()
    if digest != BASE_ROM_SHA1:
        raise RomConfigurationError(f"FFA ROM at {path} has SHA-1 {digest}; expected {BASE_ROM_SHA1}")
    return path.resolve()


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
