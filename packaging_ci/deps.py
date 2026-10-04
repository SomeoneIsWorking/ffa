"""Native build dependencies for this project, in one place.

The gate needs a Clang toolchain, CMake/Ninja and SDL3; the maintained LÖVE fork
additionally needs the audio, font and codec development packages. Every host's
command lives here so the workflow, a fresh-clone bootstrap and a human all get
the same list, and a missing tool always produces the exact install command for
that host instead of a silent fallback.

SDL3 is provisioned from its pinned release because no supported distribution
packages the version this project builds against; the revision below is the one
the project was configured, built and gated against.
"""

from __future__ import annotations

import dataclasses
import os
import pathlib
import shutil
import subprocess

from packaging_ci import engine

SDL3_REPOSITORY = "https://github.com/libsdl-org/SDL.git"
SDL3_TAG = "release-3.4.16"
SDL3_REVISION = "fa2c02bb6e21974a89ea9824bc53c9932abe5f9c"

#: Tools the project's own gate and the fork build require by name.
TOOLCHAIN_TOOLS: tuple[str, ...] = (
    "clang++",
    "clang-format",
    "clang-tidy",
    "cmake",
    "ninja",
    "ctest",
    "git",
    "pkg-config",
)


class DependencyError(RuntimeError):
    """A native dependency this project's build needs is unavailable."""


@dataclasses.dataclass(frozen=True)
class ToolchainStatus:
    """Which required tools are present and which command supplies the missing ones."""

    found: tuple[str, ...]
    missing: tuple[str, ...]
    install_command: str

    @property
    def ok(self) -> bool:
        return not self.missing


def extra_path_entries(platform: str) -> tuple[pathlib.Path, ...]:
    """Directories the host's tools live in that the default PATH omits."""
    if platform != engine.PLATFORM_MACOS:
        return ()
    brew = shutil.which("brew")
    if brew is None:
        return ()
    prefix = subprocess.run([brew, "--prefix", "llvm"], check=False, capture_output=True, text=True)
    if prefix.returncode != 0:
        return ()
    return (pathlib.Path(prefix.stdout.strip()) / "bin",)


def _resolved(tool: str, platform: str) -> str | None:
    found = shutil.which(tool)
    if found:
        return found
    for directory in extra_path_entries(platform):
        candidate = directory / tool
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate)
    return None


def inspect_toolchain(platform: str) -> ToolchainStatus:
    """Report which required tools this host can run."""
    found = tuple(tool for tool in TOOLCHAIN_TOOLS if _resolved(tool, platform) is not None)
    missing = tuple(tool for tool in TOOLCHAIN_TOOLS if _resolved(tool, platform) is None)
    return ToolchainStatus(found=found, missing=missing, install_command=engine.dependency_command(platform))


def require_toolchain(platform: str) -> ToolchainStatus:
    """Raise with the host's install command when a required tool is absent."""
    status = inspect_toolchain(platform)
    if not status.ok:
        raise DependencyError(
            "the build toolchain is incomplete on this host: missing "
            + ", ".join(status.missing)
            + ". Install it with: "
            + status.install_command
        )
    return status


def run_install_command(platform: str) -> None:
    """Run the host's dependency command with elevation; never swallow its failure."""
    command = engine.dependency_command(platform)
    elevate = ["sudo"] if os.geteuid() != 0 else []
    runner = elevate + ["bash", "-o", "pipefail", "-c", command]
    print("+ " + " ".join(runner), flush=True)
    result = subprocess.run(runner, check=False)
    if result.returncode != 0:
        raise DependencyError(f"the dependency command failed with exit {result.returncode}: {command}")


def sdl3_cmake_prefix(prefix: pathlib.Path) -> pathlib.Path:
    """The ``CMAKE_PREFIX_PATH`` entry a provisioned SDL3 install exposes."""
    return prefix / "lib" / "cmake"


def install_sdl3(prefix: pathlib.Path, checkout: pathlib.Path, jobs: int | None = None) -> pathlib.Path:
    """Build the pinned SDL3 release into ``prefix`` and return the install root."""
    if checkout.exists():
        raise DependencyError(f"{checkout} already exists; remove it before provisioning SDL3")
    checkout.parent.mkdir(parents=True, exist_ok=True)
    commands = [
        ["git", "clone", "--filter=blob:none", "--branch", SDL3_TAG, "--depth", "1", SDL3_REPOSITORY, str(checkout)],
        ["git", "checkout", "--detach", SDL3_REVISION],
    ]
    build = checkout / "build"
    configure = [
        "cmake",
        "-S", str(checkout),
        "-B", str(build),
        "-G", "Ninja",
        "-DCMAKE_BUILD_TYPE=Release",
        f"-DCMAKE_INSTALL_PREFIX={prefix}",
        "-DSDL_SHARED=OFF",
        "-DSDL_STATIC=ON",
        "-DSDL_TEST_LIBRARY=OFF",
        "-DSDL_TESTS=OFF",
    ]
    commands.append(configure)
    commands.append(["cmake", "--build", str(build), f"-j{jobs or os.cpu_count() or 1}", "--target", "install"])
    for command in commands:
        print("+ " + " ".join(command), flush=True)
        result = subprocess.run(command, check=False)
        if result.returncode != 0:
            raise DependencyError(f"{command[0]} failed with exit {result.returncode} while provisioning SDL3")
    cmake_prefix = sdl3_cmake_prefix(prefix)
    if not (cmake_prefix / "SDL3").is_dir() and not (cmake_prefix / "SDL3Config.cmake").is_file():
        raise DependencyError(f"the SDL3 install at {prefix} exposes no SDL3 CMake package")
    return prefix