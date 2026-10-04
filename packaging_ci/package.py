"""Write one verified release artifact per shipping platform.

Linux produces an AppDir tree plus a deterministic ``.tar.gz``; macOS produces a
LÖVE-shaped ``.app`` bundle plus a ``.zip``. Both embed the maintained fork binary
and the staged game directory, and both refuse to finish when a host tool they need
is missing instead of emitting a package that cannot run.
"""

from __future__ import annotations

import dataclasses
import gzip
import hashlib
import os
import pathlib
import shutil
import stat
import subprocess
import tarfile
import tomllib
import zipfile

from packaging_ci import manifest

#: Fixed member timestamp (1980-01-01) so repeated runs produce identical archives.
FIXED_TIMESTAMP = 315532800
ARCHIVE_MODE = 0o644
EXECUTABLE_MODE = 0o755
MACOS_BUNDLE_NAME = "Final Fantasy Adventure.app"
MACOS_IDENTIFIER = "io.github.SomeoneIsWorking.ffa"
MACOS_EXECUTABLE = "love"
GAME_ARCHIVE_NAME = "game.love"
APP_NAME = "ffa-native"

#: SVG rasterisers per host, in preference order; the first installed tool wins.
#: Each template names the source and destination through ``{input}``/``{output}``
#: because rasterisers disagree about where an operator may appear.
ICON_TOOLS: dict[str, tuple[tuple[tuple[str, ...], str], ...]] = {
    "linux-rpm": (
        (("rsvg-convert", "-w", "256", "-h", "256", "{input}", "{output}"),
         "sudo dnf install -y librsvg2-tools"),
        (("magick", "{input}", "-background", "none", "-resize", "256x256", "-strip", "{output}"),
         "sudo dnf install -y ImageMagick"),
    ),
    "linux": (
        (("rsvg-convert", "-w", "256", "-h", "256", "{input}", "{output}"),
         "sudo apt-get install --assume-yes librsvg2-bin"),
        (("magick", "{input}", "-background", "none", "-resize", "256x256", "-strip", "{output}"),
         "sudo apt-get install --assume-yes imagemagick"),
    ),
    "macos": (
        (("rsvg-convert", "-w", "256", "-h", "256", "{input}", "{output}"), "brew install librsvg"),
        (("magick", "{input}", "-background", "none", "-resize", "256x256", "-strip", "{output}"),
         "brew install imagemagick"),
    ),
}

INFO_PLIST = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>{executable}</string>
    <key>CFBundleIdentifier</key>
    <string>{identifier}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>{name}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>{version}</string>
    <key>CFBundleVersion</key>
    <string>{version}</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
"""

APPRUN = """#!/bin/sh
# Zero-argument entry point of the packaged FFA product: the maintained LÖVE fork
# running the game directory staged beside it. Not a build or maintainer tool.
here=$(dirname "$(readlink -f "$0")")
exec "$here/usr/bin/love" "$here/usr/share/ffa-native/game" "$@"
"""

DESKTOP_ENTRY = """[Desktop Entry]
Type=Application
Name=Final Fantasy Adventure
Comment=Native LÖVE2D remake of Final Fantasy Adventure
Exec=AppRun %f
Icon=ffa-native
Categories=Game;
Terminal=false
"""


class PackageError(RuntimeError):
    """A platform artifact could not be produced on this host."""


@dataclasses.dataclass(frozen=True)
class Release:
    """One produced artifact and the facts a release note needs."""

    path: pathlib.Path
    platform: str
    kind: str
    sha256: str
    size: int


def project_version(repo_root: pathlib.Path) -> str:
    """The project version, read from the one place that declares it."""
    with (repo_root / "pyproject.toml").open("rb") as handle:
        return str(tomllib.load(handle)["project"]["version"])


def _write_bytes(path: pathlib.Path, payload: bytes, mode: int = ARCHIVE_MODE) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(payload)
    path.chmod(mode)


def stage_game_directory(destination: pathlib.Path, files: list[manifest.GameFile]) -> int:
    """Copy the manifest's files into ``destination`` and return the count."""
    for file in files:
        target = destination / file.relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(file.source, target)
        target.chmod(ARCHIVE_MODE)
    return len(files)


def render_icon(repo_root: pathlib.Path, destination: pathlib.Path, tool_key: str) -> pathlib.Path:
    """Rasterise the checked-in SVG icon, or refuse with the host's install command."""
    source = repo_root / "packaging" / f"{MACOS_IDENTIFIER}.svg"
    if not source.is_file():
        raise PackageError(f"the packaging icon {source} is missing")
    try:
        candidates = ICON_TOOLS[tool_key]
    except KeyError as error:
        raise PackageError(f"no icon rasteriser is declared for {tool_key}") from error
    command: list[str] | None = None
    refusals: list[str] = []
    for arguments, install_command in candidates:
        if shutil.which(arguments[0]) is not None:
            command = [part.format(input=source, output=destination) for part in arguments]
            break
        refusals.append(install_command)
    if command is None:
        raise PackageError(
            "no SVG rasteriser is installed for the product icon; install one with "
            + " or ".join(refusals)
        )
    destination.parent.mkdir(parents=True, exist_ok=True)
    result = subprocess.run(command, check=False, capture_output=True, text=True)
    if result.returncode != 0 or not destination.is_file() or destination.stat().st_size == 0:
        raise PackageError(f"{command[0]} could not rasterise {source}: {result.stderr.strip()}")
    destination.chmod(ARCHIVE_MODE)
    return destination


def tar_gz(directory: pathlib.Path, archive: pathlib.Path, arcname: str) -> pathlib.Path:
    """Write a deterministic gzip tar of ``directory`` rooted at ``arcname``.

    The gzip header carries neither the source name nor the wall clock, so two runs
    over the same tree produce byte-identical archives.
    """
    archive.parent.mkdir(parents=True, exist_ok=True)
    with archive.open("wb") as raw, gzip.GzipFile(
        filename="", mode="wb", fileobj=raw, compresslevel=9, mtime=FIXED_TIMESTAMP
    ) as compressed, tarfile.open(fileobj=compressed, mode="w", format=tarfile.PAX_FORMAT) as tar:
        for path in sorted(directory.rglob("*")):
            relative = path.relative_to(directory)
            info = tar.gettarinfo(str(path), arcname=f"{arcname}/{relative.as_posix()}")
            info.uid = info.gid = 0
            info.uname = info.gname = ""
            info.mtime = FIXED_TIMESTAMP
            if path.is_symlink():
                tar.addfile(info, path)
            elif path.is_file():
                with path.open("rb") as handle:
                    tar.addfile(info, handle)
            else:
                info.type = tarfile.DIRTYPE
                tar.addfile(info)
    return archive


def zip_path(directory: pathlib.Path, archive: pathlib.Path, arcname: str) -> pathlib.Path:
    """Write a deterministic zip of ``directory`` rooted at ``arcname``."""
    archive.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as bundle:
        for path in sorted(directory.rglob("*")):
            relative = f"{arcname}/{path.relative_to(directory).as_posix()}"
            info = zipfile.ZipInfo(relative, date_time=(1980, 1, 1, 0, 0, 0))
            info.external_attr = (0o755 if path.stat().st_mode & stat.S_IXUSR else 0o644) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            if path.is_file():
                bundle.writestr(info, path.read_bytes())
            else:
                info.external_attr = (0o755 << 16) | 0x10
                bundle.writestr(info, b"")
    return archive


def _describe(path: pathlib.Path, platform: str, kind: str) -> Release:
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    return Release(path=path, platform=platform, kind=kind, sha256=digest, size=path.stat().st_size)


def package_linux(
    repo_root: pathlib.Path,
    engine_executable: pathlib.Path,
    output_dir: pathlib.Path,
    icon_tool_key: str,
    staging_dir: pathlib.Path,
) -> Release:
    """Stage an AppDir tree and return its deterministic tarball."""
    version = project_version(repo_root)
    app_dir = staging_dir / f"{APP_NAME}.AppDir"
    if app_dir.exists():
        raise PackageError(f"{app_dir} already exists; use a clean staging directory")
    files = manifest.collect_game_files(repo_root)
    stage_game_directory(app_dir / "usr" / "share" / APP_NAME / "game", files)
    engine_target = app_dir / "usr" / "bin" / "love"
    engine_target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(engine_executable, engine_target)
    engine_target.chmod(EXECUTABLE_MODE)
    render_icon(repo_root, app_dir / f"{APP_NAME}.png", icon_tool_key)
    shutil.copyfile(app_dir / f"{APP_NAME}.png", app_dir / "usr" / "share" / APP_NAME / f"{APP_NAME}.png")
    _write_bytes(app_dir / "AppRun", APPRUN.encode("utf-8"), EXECUTABLE_MODE)
    _write_bytes(app_dir / f"{APP_NAME}.desktop", DESKTOP_ENTRY.encode("utf-8"))
    archive = output_dir / f"{APP_NAME}-{version}-linux-{os.uname().machine}.tar.gz"
    tar_gz(app_dir, archive, APP_NAME)
    return _describe(archive, "linux", "tar.gz")


def package_macos(
    repo_root: pathlib.Path,
    engine_executable: pathlib.Path,
    output_dir: pathlib.Path,
    staging_dir: pathlib.Path,
) -> Release:
    """Stage a LÖVE-shaped .app bundle and return its deterministic zip."""
    version = project_version(repo_root)
    bundle = staging_dir / MACOS_BUNDLE_NAME
    if bundle.exists():
        raise PackageError(f"{bundle} already exists; use a clean staging directory")
    files = manifest.collect_game_files(repo_root)
    game_dir = staging_dir / "game-staging"
    stage_game_directory(game_dir, files)
    resources = bundle / "Contents" / "Resources"
    zip_path(game_dir, resources / GAME_ARCHIVE_NAME, "game")
    shutil.rmtree(game_dir)
    executable = bundle / "Contents" / "MacOS" / MACOS_EXECUTABLE
    executable.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(engine_executable, executable)
    executable.chmod(EXECUTABLE_MODE)
    _write_bytes(
        bundle / "Contents" / "Info.plist",
        INFO_PLIST.format(executable=MACOS_EXECUTABLE, identifier=MACOS_IDENTIFIER, name="Final Fantasy Adventure",
                          version=version).encode("utf-8"),
    )
    _write_bytes(bundle / "Contents" / "PkgInfo", b"APPL????")
    archive = output_dir / f"{APP_NAME}-{version}-macos-{os.uname().machine}.zip"
    zip_path(bundle, archive, MACOS_BUNDLE_NAME)
    shutil.rmtree(bundle)
    return _describe(archive, "macos", "zip")