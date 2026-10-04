"""Which files belong in a shipped FFA game directory, and what must never ship.

The native product is a LÖVE game directory plus the maintained fork binary. This
module owns that decision in one place so the Linux and macOS packagers cannot
drift, and so the refusal of game content is a property of the file list rather
than of each writer.
"""

from __future__ import annotations

import dataclasses
import subprocess
from pathlib import Path

#: Files and directories copied into every packaged game directory. ``data/diorama``
#: is the checked-in authored world and ``data/ui`` the RmlUi documents the session
#: loads; ``data/generated`` is the private cache and is deliberately absent.
GAME_ENTRIES: tuple[str, ...] = (
    "conf.lua",
    "main.lua",
    "love",
    "data/diorama",
    "data/ui",
)

#: Suffixes that only ever appear in player-supplied content.
GAME_CONTENT_SUFFIXES: frozenset[str] = frozenset(
    {".gb", ".gbc", ".sgb", ".ips", ".bps", ".sav", ".srm", ".state"}
)

#: Control files that belong in a checkout but never inside a distributed artifact.
UNPACKABLE_NAMES: frozenset[str] = frozenset({".env", ".git", ".gitignore"})


class GameContentError(RuntimeError):
    """A file that must never ship was selected for an artifact."""


@dataclasses.dataclass(frozen=True)
class GameFile:
    """One staged file and the path it takes inside the game directory."""

    source: Path
    relative: Path


def is_game_content(path: Path) -> bool:
    """True when ``path``'s extension marks player-supplied or private derived content."""
    return path.suffix.lower() in GAME_CONTENT_SUFFIXES


def is_unpackable(path: Path) -> bool:
    """True when ``path`` must never appear inside a distributed artifact."""
    return is_game_content(path) or path.name in UNPACKABLE_NAMES


def _walk(entry: Path, root: Path) -> list[GameFile]:
    if entry.is_dir():
        staged: list[GameFile] = []
        for child in sorted(entry.rglob("*")):
            if not child.is_file():
                continue
            if is_unpackable(child):
                raise GameContentError(
                    f"{child} carries game content inside a packaged tree; remove it or keep it out of {root.name}"
                )
            staged.append(GameFile(source=child, relative=child.relative_to(root)))
        return staged
    if not entry.is_file():
        raise FileNotFoundError(f"game entry required by the package manifest is missing: {entry}")
    if is_unpackable(entry):
        raise GameContentError(f"{entry} must never be packaged")
    return [GameFile(source=entry, relative=entry.relative_to(root))]


def collect_game_files(repo_root: Path, entries: tuple[str, ...] = GAME_ENTRIES) -> list[GameFile]:
    """Return the sorted game-directory file list for ``repo_root``.

    Raises :class:`GameContentError` rather than silently dropping content, so a
    stray ROM drop-in in a checkout fails the packager instead of shipping.
    """
    staged: list[GameFile] = []
    for name in entries:
        staged.extend(_walk(repo_root / name, repo_root))
    duplicates = {file.relative for file in staged}
    if len(duplicates) != len(staged):
        raise GameContentError("game manifest entries overlap")
    for file in staged:
        if is_unpackable(file.source):
            raise GameContentError(f"{file.source} must never be packaged")
    return sorted(staged, key=lambda file: file.relative.as_posix())


def game_file_count(repo_root: Path) -> int:
    """Number of files a packaged game directory holds, for release notes."""
    return len(collect_game_files(repo_root))


def content_violations(names: list[str]) -> list[str]:
    """Tracked paths that would commit player content to the repository."""
    return [name for name in names if is_game_content(Path(name))]


def tracked_files(repo_root: Path) -> list[str]:
    """Repository paths under version control, as the content audit sees them."""
    result = subprocess.run(["git", "ls-files", "-z"], cwd=repo_root, check=True, capture_output=True, text=True)
    return [name for name in result.stdout.split("\0") if name]