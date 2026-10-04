"""Obtain the maintained LÖVE fork binary that hosts the native FFA product.

The engine is a separate repository pinned by exact revision; this module is the
only place that knows how to find it, how to build it, and which native packages
a host needs before it can. Missing native dependencies produce a refusal naming
the exact package-manager command for that host, never a silent fallback to a
second engine.
"""

from __future__ import annotations

import dataclasses
import os
import pathlib
import shutil
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import bootstrap

FORK_REPOSITORY = "https://github.com/SomeoneIsWorking/love.git"
FORK_REVISION = "36906892207bf4a877f3a59032ca82ea1fa72e36"
ENGINE_TARGET = "love"

#: Host keys accepted by :func:`dependency_command`.
PLATFORM_LINUX = "linux"
PLATFORM_LINUX_RPM = "linux-rpm"
PLATFORM_MACOS = "macos"
PLATFORM_WINDOWS = "windows"

DEPENDENCY_COMMANDS: dict[str, str] = {
    PLATFORM_LINUX_RPM: (
        "sudo dnf install -y clang clang-tools-extra cmake ninja-build gcc-c++ pkgconf-pkg-config "
        "alsa-lib-devel freetype-devel harfbuzz-devel openal-soft-devel libmodplug-devel "
        "libtheora-devel libvorbis-devel libogg-devel zlib-devel mpg123-devel dbus-devel "
        "libudev-devel"
    ),
    PLATFORM_LINUX: (
        "sudo apt-get install --assume-yes cmake ninja-build build-essential git clang "
        "clang-tools-extra clang-format clang-tidy pkg-config libasound2-dev libpulse-dev "
        "libjack-dev libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxfixes-dev "
        "libxi-dev libxinerama-dev libxxf86vm-dev libxss-dev libxtst-dev libgl1-mesa-dev "
        "libdbus-1-dev libudev-dev libgles2-mesa-dev libegl1-mesa-dev libibus-1.0-dev "
        "fcitx-libs-dev libsamplerate0-dev libsndio-dev libwayland-dev libxkbcommon-dev "
        "libdrm-dev libgbm-dev libcurl4-openssl-dev libfuse2 librsvg2-bin "
        "libfreetype-dev libharfbuzz-dev libopenal-dev libmodplug-dev libtheora-dev "
        "libvorbis-dev libogg-dev libmpg123-dev zlib1g-dev"
    ),
    PLATFORM_MACOS: (
        "brew install llvm cmake ninja pkg-config freetype harfbuzz openal libmodplug "
        "libtheora libvorbis libogg mpg123 zlib"
    ),
    PLATFORM_WINDOWS: (
        "winget install --id Kitware.CMake --exact "
        "&& winget install --id Ninja.Ninja --exact "
        "&& vcpkg install sdl3:x64-windows freetype:x64-windows harfbuzz:x64-windows "
        "openal:x64-windows libmodplug:x64-windows libtheora:x64-windows "
        "libvorbis:x64-windows libogg:x64-windows zlib:x64-windows"
    ),
}

#: Windows has no qualified toolchain in this repository yet: the C++ oracle gate
#: has only ever been run under Clang on Linux and AppleClang on macOS, and the
#: maintained fork has not been built there. Callers must refuse rather than
#: assume. See docs/project-state.md row S017.
UNQUALIFIED_PLATFORMS: dict[str, str] = {
    PLATFORM_WINDOWS: (
        "no Windows build of the C++ oracle gate or of the maintained LÖVE fork has been "
        "run; MSVC/clang-cl and vcpkg are required before a Windows artifact can be "
        "claimed, and no job ships until one is qualified"
    ),
}


class EngineUnavailable(RuntimeError):
    """The maintained fork binary could not be located or built on this host."""


@dataclasses.dataclass(frozen=True)
class Engine:
    """A verified maintained-fork executable and the checkout that produced it."""

    executable: pathlib.Path
    checkout: pathlib.Path
    version_output: str


def engine_binary_name(platform: str = PLATFORM_LINUX) -> str:
    """Executable file name the fork installs for ``platform``."""
    if platform == PLATFORM_WINDOWS:
        return "love.exe"
    return "love"


def dependency_command(platform: str) -> str:
    """The exact command that installs this project's native build dependencies."""
    try:
        return DEPENDENCY_COMMANDS[platform]
    except KeyError as error:
        raise EngineUnavailable(f"unknown platform {platform!r}") from error


def refuse_unqualified(platform: str) -> None:
    """Raise when ``platform`` has no qualified build in this repository."""
    reason = UNQUALIFIED_PLATFORMS.get(platform)
    if reason is not None:
        raise EngineUnavailable(f"{platform} is not qualified: {reason}")


def find_engine(explicit: pathlib.Path | None, repo_root: pathlib.Path) -> pathlib.Path:
    """Return the fork executable selected by the developer override or the sibling checkout.

    Uses ``bootstrap``'s single selection rule, so the launcher, the gate and this
    packager all accept exactly the same engines.
    """
    candidate = bootstrap.love_candidate(explicit, repo_root)
    resolved = candidate.expanduser().resolve()
    if resolved.is_file() and bootstrap.supports_windowless_run(resolved):
        return resolved
    raise EngineUnavailable(
        f"the maintained LÖVE fork with --headless support was not found at {resolved}; "
        "build it with "
        f"`git clone {FORK_REPOSITORY} && git -C love checkout {FORK_REVISION}` "
        f"and then `cmake -S love -B love/build -G Ninja && cmake --build love/build`, "
        f"or set LOVE_BIN to its executable. Native dependencies: "
        f"{dependency_command(PLATFORM_LINUX_RPM if sys.platform.startswith('linux') else PLATFORM_MACOS)}"
    )


def describe_engine(executable: pathlib.Path) -> Engine:
    """Verify and describe a fork executable through the shared marker rule."""
    version = subprocess.run([str(executable), "--version"], capture_output=True, text=True, check=False)
    if version.returncode != 0 or bootstrap.FORK_VERSION_MARKER not in version.stdout:
        raise EngineUnavailable(
            f"{executable} is not the maintained LÖVE fork: expected {bootstrap.FORK_VERSION_MARKER!r}"
        )
    return Engine(
        executable=executable,
        checkout=executable.parent.parent,
        version_output=version.stdout.strip().splitlines()[0] if version.stdout.strip() else "",
    )


def _run(command: list[str], cwd: pathlib.Path, env: dict[str, str]) -> None:
    print("+ " + " ".join(command), flush=True)
    subprocess.run(command, cwd=cwd, env=env, check=True)


def build_engine(
    checkout: pathlib.Path,
    platform: str,
    jobs: int | None = None,
    cmake: str = "cmake",
) -> pathlib.Path:
    """Clone the pinned fork and build its engine target; return the executable.

    ``checkout`` must not exist. The revision is pinned by the dependency
    declaration here, so a moved fork head cannot silently change the host engine.
    """
    refuse_unqualified(platform)
    if checkout.exists():
        raise EngineUnavailable(f"{checkout} already exists; remove it before a fresh pinned build")
    for tool in (cmake, "ninja", "git", shutil.which("clang++") or "clang++"):
        if shutil.which(tool) is None:
            raise EngineUnavailable(f"{tool} is required to build the maintained LÖVE fork")
    _run(["git", "clone", "--filter=blob:none", FORK_REPOSITORY, str(checkout)],
         cwd=checkout.parent, env=os.environ.copy())
    _run(["git", "checkout", "--detach", FORK_REVISION], cwd=checkout, env=os.environ.copy())
    build = checkout / "build"
    configure_env = os.environ.copy()
    configure_env["CXX"] = shutil.which("clang++") or "clang++"
    configure = [
        cmake,
        "-S",
        str(checkout),
        "-B",
        str(build),
        "-G",
        "Ninja",
        "-DCMAKE_BUILD_TYPE=Release",
        f"-DCMAKE_CXX_COMPILER={configure_env['CXX']}",
    ]
    if platform == PLATFORM_MACOS:
        configure.append("-DCMAKE_OSX_DEPLOYMENT_TARGET=12.0")
    _run(configure, cwd=checkout, env=configure_env)
    _run([cmake, "--build", str(build), "--target", ENGINE_TARGET, f"-j{jobs or os.cpu_count() or 1}"],
         cwd=checkout, env=configure_env)
    executable = build / engine_binary_name(platform)
    if not executable.is_file():
        raise EngineUnavailable(f"the fork build produced no {executable}")
    return executable