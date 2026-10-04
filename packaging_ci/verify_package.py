"""Re-read a produced artifact and prove what a release note would claim.

The writer in :mod:`packaging_ci.package` stages files; this module opens the
finished archive again and checks the artifact as a player would receive it:
the right members, no game content, a runnable maintained-fork engine, and a
game directory whose file set equals the manifest exactly.
"""

from __future__ import annotations

import dataclasses
import os
import pathlib
import plistlib
import shutil
import stat
import subprocess
import sys
import tarfile
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import bootstrap
from packaging_ci import manifest, package


class PackageVerificationError(RuntimeError):
    """The artifact does not match what the release would claim."""


#: Repository trees that must never appear beside the product inside an artifact.
#: Checked at the artifact's top level only: the authored world legitimately
#: contains a ``data/diorama/voxels/src`` directory.
NON_PRODUCT_TREES = frozenset(
    {".git", ".github", "build", "src", "tests", "docs", "reference", "scratch", "third_party", "packaging_ci"}
)


@dataclasses.dataclass(frozen=True)
class VerificationReport:
    """The facts a release note can quote about one artifact."""

    platform: str
    kind: str
    archive: pathlib.Path
    members: int
    game_files: int
    engine: str
    engine_smoke: str
    size: int


#: The windowless smoke the gate already runs, replayed against the packaged game.
ENGINE_SMOKE_SECONDS = 60


def _extract(archive: pathlib.Path, destination: pathlib.Path, expected_root: str) -> list[str]:
    """Extract ``archive`` under ``destination`` and return its member names."""
    names: list[str] = []
    if archive.suffix == ".zip":
        with zipfile.ZipFile(archive) as bundle:
            names = bundle.namelist()
            bundle.extractall(destination)
    else:
        with tarfile.open(archive) as tar:
            names = tar.getnames()
            tar.extractall(destination, filter="data")
    root = destination / expected_root
    if not root.is_dir():
        raise PackageVerificationError(f"{archive.name} has no {expected_root}/ root; got {names[:5]}")
    for name in names:
        if manifest.is_unpackable(pathlib.PurePosixPath(name)):
            raise PackageVerificationError(f"{archive.name} ships game content: {name}")
        if name.startswith(f"{expected_root}/data/generated"):
            raise PackageVerificationError(f"{archive.name} ships the private generated cache: {name}")
        top_level = name.split("/")[1:2]
        if top_level and top_level[0] in NON_PRODUCT_TREES:
            raise PackageVerificationError(f"{archive.name} ships a non-product tree: {name}")
    return names


def _check_game_tree(game_root: pathlib.Path, expected: set[str] | None = None) -> int:
    if not (game_root / "main.lua").is_file() or not (game_root / "conf.lua").is_file():
        raise PackageVerificationError(f"the packaged game directory is missing its entry points: {game_root}")
    staged = {path.relative_to(game_root).as_posix() for path in game_root.rglob("*") if path.is_file()}
    for required in ("love/app.lua", "data/diorama", "data/ui"):
        if not (game_root / required).exists():
            raise PackageVerificationError(f"the packaged game directory is missing {required}")
    for member in sorted(staged):
        if manifest.is_unpackable(pathlib.PurePosixPath(member)):
            raise PackageVerificationError(f"the packaged game directory ships game content: {member}")
    if expected is not None and staged != expected:
        missing = sorted(expected - staged)
        extra = sorted(staged - expected)
        raise PackageVerificationError(
            f"the packaged game directory does not match the manifest; missing {missing[:5]}, extra {extra[:5]}"
        )
    return len(staged)


def _check_engine(executable: pathlib.Path) -> str:
    if not executable.is_file():
        raise PackageVerificationError(f"the artifact has no engine at {executable}")
    mode = executable.stat().st_mode
    if not mode & stat.S_IXUSR:
        raise PackageVerificationError(f"the packaged engine is not executable: {executable}")
    try:
        version = subprocess.run([str(executable), "--version"], capture_output=True, text=True, check=False)
        help_result = subprocess.run([str(executable), "--help"], capture_output=True, text=True, check=False)
    except OSError as error:
        raise PackageVerificationError(
            f"the packaged engine cannot run on this host ({error}); verify each artifact on its own platform"
        ) from error
    if version.returncode != 0 or bootstrap.FORK_VERSION_MARKER not in version.stdout:
        raise PackageVerificationError(
            f"the packaged engine is not the maintained fork: {version.stdout.strip()!r} {version.stderr.strip()!r}"
        )
    if help_result.returncode != 0 or bootstrap.HEADLESS_HELP_MARKER not in help_result.stdout:
        raise PackageVerificationError("the packaged engine lacks the windowless --headless entry the gate uses")
    return version.stdout.strip().splitlines()[0]


def run_engine_smoke(engine: pathlib.Path, game: pathlib.Path) -> str:
    """Boot the packaged game with the packaged engine, windowless, and require exit 0.

    This is the strongest runtime check a displayless host can make: the artifact's
    own engine starts the artifact's own game directory with no video or audio
    device, exactly as the gate's windowless smoke does in the checkout.
    """
    smoke_env = os.environ.copy()
    smoke_env.pop("DISPLAY", None)
    smoke_env.pop("WAYLAND_DISPLAY", None)
    smoke_env["SDL_VIDEODRIVER"] = "invalid"
    smoke_env["SDL_AUDIODRIVER"] = "invalid"
    try:
        result = subprocess.run(
            [str(engine), "--headless", str(game), "--engine-smoke"],
            check=False, capture_output=True, text=True, timeout=ENGINE_SMOKE_SECONDS, env=smoke_env,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        raise PackageVerificationError(f"the packaged engine could not run the windowless smoke: {error}") from error
    if result.returncode != 0:
        raise PackageVerificationError(
            f"the packaged engine failed the windowless smoke with exit {result.returncode}: "
            f"{result.stdout.strip()[-400:]} {result.stderr.strip()[-400:]}"
        )
    summary = (result.stdout.strip() or "no output").splitlines()[-1]
    return f"exit 0 ({summary})"


def verify(
    archive: pathlib.Path,
    workspace: pathlib.Path,
    expected_game_files: set[str] | None = None,
) -> VerificationReport:
    """Verify one artifact by extracting it into ``workspace``."""
    if not archive.is_file() or archive.stat().st_size == 0:
        raise PackageVerificationError(f"{archive} is not a produced artifact")
    extract_root = workspace / f"verify-{archive.stem}"
    if extract_root.exists():
        raise PackageVerificationError(f"{extract_root} already exists; verify into a clean workspace")
    if archive.suffix == ".zip":
        expected_root = package.MACOS_BUNDLE_NAME
    else:
        expected_root = package.APP_NAME
    extract_root.mkdir(parents=True)
    try:
        names = _extract(archive, extract_root, expected_root)
        root = extract_root / expected_root
        if archive.suffix == ".zip":
            bundle = root / "Contents"
            info = plistlib.loads((bundle / "Info.plist").read_bytes())
            if info.get("CFBundleExecutable") != package.MACOS_EXECUTABLE:
                raise PackageVerificationError(f"Info.plist does not launch {package.MACOS_EXECUTABLE}")
            if not info.get("CFBundleIdentifier"):
                raise PackageVerificationError("Info.plist declares no bundle identifier")
            game_archive = bundle / "Resources" / package.GAME_ARCHIVE_NAME
            if not game_archive.is_file():
                raise PackageVerificationError(f"the bundle has no {package.GAME_ARCHIVE_NAME} game directory")
            game_root = extract_root / "game-unpacked"
            with zipfile.ZipFile(game_archive) as bundle_zip:
                bundle_zip.extractall(game_root / "game")
            game_count = _check_game_tree(game_root / "game", expected_game_files)
            engine_executable = bundle / "MacOS" / package.MACOS_EXECUTABLE
            engine_text = _check_engine(engine_executable)
            smoke = run_engine_smoke(engine_executable, game_archive)
            platform = "macos"
        else:
            game_count = _check_game_tree(root / "usr" / "share" / package.APP_NAME / "game", expected_game_files)
            engine_executable = root / "usr" / "bin" / "love"
            engine_text = _check_engine(engine_executable)
            smoke = run_engine_smoke(engine_executable, root / "usr" / "share" / package.APP_NAME / "game")
            apprun = root / "AppRun"
            if not apprun.is_file() or not apprun.stat().st_mode & stat.S_IXUSR:
                raise PackageVerificationError("AppRun is missing or not executable")
            platform = "linux"
        return VerificationReport(
            platform=platform,
            kind=archive.suffix.lstrip("."),
            archive=archive,
            members=len(names),
            game_files=game_count,
            engine=engine_text,
            engine_smoke=smoke,
            size=archive.stat().st_size,
        )
    finally:
        if os.environ.get("FFA_PACKAGING_KEEP_WORKSPACE") != "1":
            shutil.rmtree(extract_root)