#!/usr/bin/env python3
"""Provision and launch the native LÖVE2D development target."""

from __future__ import annotations

import argparse
import hashlib
import os
import subprocess
import sys
from pathlib import Path

BASE_ROM_SIZE = 0x40000
BASE_ROM_SHA1 = "8b93c55ee2660c60cf86dd70058f96ace98782c8"
MAX_ARCHIVE_BYTES = 64 * 1024 * 1024
ROM_ENV_KEYS = ("FFA_ROM",)
ROM_DROP_INS = ("ffa.gb", "rom.gb", "Final Fantasy Adventure (USA).gb")
FORK_VERSION_MARKER = "LOVE 12.0 (Bestest Friend)"
HEADLESS_HELP_MARKER = "love --headless path/to/game"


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

    love = find_love(args.love, project_root)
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


def find_love(explicit: Path | None, project_root: Path) -> Path | None:
    candidate = love_candidate(explicit, project_root)
    resolved = candidate.expanduser().resolve()
    if resolved.is_file() and os.access(resolved, os.X_OK) and supports_windowless_run(resolved):
        return resolved
    return None


def love_candidate(explicit: Path | None, project_root: Path) -> Path:
    if explicit is not None:
        return explicit
    if configured := os.environ.get("LOVE_BIN", "").strip():
        return Path(configured)
    return project_root.parents[1] / "love" / "build" / "love"


def supports_windowless_run(executable: Path) -> bool:
    version = subprocess.run([str(executable), "--version"], capture_output=True, text=True, check=False)
    if version.returncode != 0 or FORK_VERSION_MARKER not in version.stdout:
        return False
    help_result = subprocess.run([str(executable), "--help"], capture_output=True, text=True, check=False)
    return help_result.returncode == 0 and HEADLESS_HELP_MARKER in help_result.stdout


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
    print("error: the maintained LÖVE fork with --headless support was not found.", file=sys.stderr)
    print("Build https://github.com/SomeoneIsWorking/love in ../../love, or set LOVE_BIN to its executable.",
          file=sys.stderr)


if __name__ == "__main__":
    raise SystemExit(main())
