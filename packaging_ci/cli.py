"""Command-line entry point for the FFA packaging and release checks.

Usage:
    uv run --frozen python -m packaging_ci engine --build
    uv run --frozen python -m packaging_ci package --output dist

``engine`` resolves the maintained fork (building the pinned revision with
``--build``); ``package`` stages, verifies and reports one artifact for this host.
Both refuse with the exact missing command rather than degrading silently.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import shutil
import sys

from packaging_ci import deps, engine, manifest, package, verify_package

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]


def write_github_env(destination: pathlib.Path, assignments: dict[str, str]) -> None:
    """Append ``KEY=VALUE`` lines for a workflow to read into its environment."""
    with destination.open("a", encoding="utf-8") as handle:
        for key, value in sorted(assignments.items()):
            handle.write(f"{key}={value}\n")


def host_platform() -> str:
    """This host's packaging platform key."""
    if sys.platform == "darwin":
        return engine.PLATFORM_MACOS
    if sys.platform.startswith("linux"):
        return engine.PLATFORM_LINUX
    if os.name == "nt":
        return engine.PLATFORM_WINDOWS
    raise SystemExit(f"no packaging platform is declared for sys.platform={sys.platform!r}")


def host_icon_tool(platform: str) -> str:
    """The icon rasteriser key for this host."""
    if platform != engine.PLATFORM_LINUX:
        return engine.PLATFORM_MACOS
    for candidate in (engine.PLATFORM_LINUX_RPM, engine.PLATFORM_LINUX):
        if any(shutil.which(arguments[0]) for arguments, _ in package.ICON_TOOLS[candidate]):
            return candidate
    return engine.PLATFORM_LINUX_RPM


def resolve_engine(build: bool, checkout: pathlib.Path | None) -> pathlib.Path:
    """Find or build the maintained fork executable."""
    if build:
        target = checkout or REPO_ROOT.parents[1] / "love"
        return engine.build_engine(target, host_platform())
    return engine.find_engine(None, REPO_ROOT)


def run_engine_command(build: bool, checkout: pathlib.Path | None, github_env: pathlib.Path | None) -> int:
    executable = resolve_engine(build, checkout)
    described = engine.describe_engine(executable)
    if github_env is not None:
        write_github_env(github_env, {"LOVE_BIN": str(described.executable)})
    print(json.dumps({
        "executable": str(described.executable),
        "version": described.version_output,
        "revision": engine.FORK_REVISION,
    }, indent=2))
    return 0


def run_deps_command(
    platform: str,
    install: bool,
    check: bool,
    sdl3_prefix: pathlib.Path | None,
    sdl3_checkout: pathlib.Path | None,
    github_env: pathlib.Path | None,
    print_path: bool,
) -> int:
    """Install or check the host's native dependencies and its pinned SDL3."""
    if print_path:
        for entry in deps.extra_path_entries(platform):
            print(entry)
        return 0
    if install:
        deps.run_install_command(platform)
    status = deps.inspect_toolchain(platform)
    if not status.ok:
        print(f"error: missing tool(s) {', '.join(status.missing)}", file=sys.stderr)
        print(f"install them with: {status.install_command}", file=sys.stderr)
        return 2
    if sdl3_prefix is not None:
        prefix = deps.install_sdl3(sdl3_prefix, sdl3_checkout or sdl3_prefix.parent / "SDL")
        if github_env is not None:
            write_github_env(github_env, {"CMAKE_PREFIX_PATH": str(deps.sdl3_cmake_prefix(prefix))})
    if check:
        deps.require_toolchain(platform)
    print(json.dumps({
        "platform": platform,
        "tools": list(status.found),
        "sdl3_prefix": str(sdl3_prefix) if sdl3_prefix is not None else None,
        "sdl3_revision": deps.SDL3_REVISION,
    }, indent=2))
    return 0


def run_package(platform: str, output: pathlib.Path, staging: pathlib.Path) -> int:
    """Stage, verify and report this host's artifact."""
    executable = resolve_engine(build=False, checkout=None)
    engine.refuse_unqualified(platform)
    output.mkdir(parents=True, exist_ok=True)
    if staging.exists():
        raise SystemExit(f"{staging} already exists; remove it or pass another --staging directory")
    staging.mkdir(parents=True)
    expected = {file.relative.as_posix() for file in manifest.collect_game_files(REPO_ROOT)}
    if platform == engine.PLATFORM_LINUX:
        release = package.package_linux(REPO_ROOT, executable, output, host_icon_tool(platform), staging)
    else:
        release = package.package_macos(REPO_ROOT, executable, output, staging)
    report = verify_package.verify(release.path, staging.parent, expected)
    print(json.dumps({
        "archive": str(report.archive),
        "platform": report.platform,
        "kind": report.kind,
        "bytes": report.size,
        "members": report.members,
        "game_files": report.game_files,
        "engine": report.engine,
        "engine_smoke": report.engine_smoke,
        "sha256": release.sha256,
    }, indent=2))
    return 0


def run_audit() -> int:
    """Fail when version control tracks player content."""
    tracked = manifest.tracked_files(REPO_ROOT)
    violations = manifest.content_violations(tracked)
    print(json.dumps({
        "tracked_files": len(tracked),
        "content_violations": violations,
    }, indent=2))
    return 1 if violations else 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    subcommands = parser.add_subparsers(dest="command", required=True)
    engine_command = subcommands.add_parser("engine", help="resolve or build the maintained LÖVE fork")
    engine_command.add_argument("--build", action="store_true", help="build the pinned fork revision")
    engine_command.add_argument("--checkout", type=pathlib.Path, help="where to clone the fork for a fresh build")
    engine_command.add_argument("--github-env", type=pathlib.Path, help="append LOVE_BIN to this env file")
    deps_command = subcommands.add_parser("deps", help="install or check this host's native build dependencies")
    deps_command.add_argument("--platform", choices=sorted(engine.DEPENDENCY_COMMANDS), default="")
    deps_command.add_argument("--install", action="store_true", help="run the host's package-manager command")
    deps_command.add_argument("--check", action="store_true", help="fail when a required tool is missing")
    deps_command.add_argument("--print-path", action="store_true", help="print directories to prepend to PATH")
    deps_command.add_argument("--sdl3-prefix", type=pathlib.Path, help="install the pinned SDL3 release here")
    deps_command.add_argument("--sdl3-checkout", type=pathlib.Path, help="where to clone SDL3 for that build")
    deps_command.add_argument("--github-env", type=pathlib.Path, help="append CMAKE_PREFIX_PATH to this env file")
    subcommands.add_parser("audit", help="fail when version control tracks player content")
    package_command = subcommands.add_parser("package", help="stage, verify and report this host's artifact")
    package_command.add_argument("--platform", choices=sorted(engine.DEPENDENCY_COMMANDS), default="")
    package_command.add_argument("--output", type=pathlib.Path, default=REPO_ROOT / "scratch" / "dist")
    package_command.add_argument("--staging", type=pathlib.Path, default=REPO_ROOT / "scratch" / "packaging-staging")
    return parser


def main(argv: list[str] | None = None) -> int:
    arguments = build_parser().parse_args(argv)
    try:
        if arguments.command == "engine":
            return run_engine_command(arguments.build, arguments.checkout, arguments.github_env)
        if arguments.command == "audit":
            return run_audit()
        platform = arguments.platform or host_platform()
        if arguments.command == "deps":
            return run_deps_command(platform, arguments.install, arguments.check, arguments.sdl3_prefix,
                                    arguments.sdl3_checkout, arguments.github_env, arguments.print_path)
        return run_package(platform, arguments.output, arguments.staging)
    except (engine.EngineUnavailable, package.PackageError, verify_package.PackageVerificationError,
            deps.DependencyError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())