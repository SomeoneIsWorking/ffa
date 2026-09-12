#!/usr/bin/env python3
"""Exercise the shipping launcher's child-process result boundary."""

from __future__ import annotations

import contextlib
import io
import sys
from pathlib import Path
from unittest import mock

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

import bootstrap


def main() -> int:
    completed = mock.Mock(returncode=7)
    with mock.patch.object(bootstrap.subprocess, "run", return_value=completed) as run:
        normal_status = bootstrap.run_child(["child", "--normal"], PROJECT_ROOT)
    if normal_status != 7 or run.call_args != mock.call(
        ["child", "--normal"], cwd=PROJECT_ROOT, check=False
    ):
        raise SystemExit("bootstrap check failed: normal child status or invocation changed")

    with mock.patch.object(bootstrap.subprocess, "run", side_effect=KeyboardInterrupt):
        interrupted_status = bootstrap.run_child(["child", "--interrupt"], PROJECT_ROOT)
    if interrupted_status != 130:
        raise SystemExit("bootstrap check failed: KeyboardInterrupt did not map to status 130")

    rejected_stderr = io.StringIO()
    with contextlib.redirect_stderr(rejected_stderr):
        try:
            bootstrap.main(["--check"])
        except SystemExit as error:
            rejected_status = int(error.code)
        else:
            rejected_status = 0
    if rejected_status != 2 or "unrecognized arguments: --check" not in rejected_stderr.getvalue():
        raise SystemExit("bootstrap check failed: unknown launcher option did not fail explicitly")

    configured_rom = Path("/configured/ffa.gb")
    with mock.patch.dict(bootstrap.os.environ, {"FFA_ROM": str(configured_rom)}, clear=True), mock.patch.object(
        bootstrap, "validate_source_path", return_value=configured_rom
    ):
        discovered_rom = bootstrap.discover_rom(None, PROJECT_ROOT)
    if discovered_rom != configured_rom:
        raise SystemExit("bootstrap check failed: configured ROM was not resolved and validated")

    missing_stderr = io.StringIO()
    with mock.patch.object(bootstrap, "find_love", return_value=None), contextlib.redirect_stderr(
        missing_stderr
    ):
        missing_status = bootstrap.main([])
    if missing_status != 2 or "maintained LÖVE fork" not in missing_stderr.getvalue():
        raise SystemExit("bootstrap check failed: missing LÖVE prerequisite did not refuse explicitly")

    with mock.patch.dict(bootstrap.os.environ, {"PATH": "/stock/bin"}, clear=True):
        fork_candidate = bootstrap.love_candidate(None, PROJECT_ROOT)
        explicit_candidate = bootstrap.love_candidate(Path("/chosen/love"), PROJECT_ROOT)
    if fork_candidate != PROJECT_ROOT.parents[1] / "love" / "build" / "love" or (
        explicit_candidate != Path("/chosen/love")
    ):
        raise SystemExit("bootstrap check failed: launcher selected stock LÖVE or ignored an explicit fork")

    fork_version = mock.Mock(returncode=0, stdout=bootstrap.FORK_VERSION_MARKER)
    headless_help = mock.Mock(returncode=0, stdout=bootstrap.HEADLESS_HELP_MARKER)
    with mock.patch.object(bootstrap.subprocess, "run", side_effect=[fork_version, headless_help]):
        if not bootstrap.supports_windowless_run(Path("/chosen/love")):
            raise SystemExit("bootstrap check failed: fork's --headless capability was rejected")
    with mock.patch.object(bootstrap.subprocess, "run", return_value=mock.Mock(
        returncode=0, stdout="LOVE 11.5 (Mysterious Mysteries)"
    )):
        if bootstrap.supports_windowless_run(Path("/stock/love")):
            raise SystemExit("bootstrap check failed: stock LÖVE was accepted")

    love = Path("/test/love")
    with mock.patch.object(bootstrap, "find_love", return_value=love), mock.patch.object(
        bootstrap, "discover_rom", return_value=None
    ), mock.patch.object(bootstrap, "run_child", return_value=0
    ) as run_child:
        passthrough_status = bootstrap.main(["--", "--fullscreen"])
    expected_command = [
        str(love),
        str(PROJECT_ROOT),
        "--fullscreen",
    ]
    if passthrough_status != 0 or run_child.call_args != mock.call(expected_command, PROJECT_ROOT):
        raise SystemExit(
            "bootstrap check failed: explicit LÖVE passthrough changed; "
            f"status={passthrough_status}, call={run_child.call_args!r}"
        )

    print(
        "bootstrap check: child return/interrupt, ROM resolution, fork-only selection, and launcher refusal passed"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
