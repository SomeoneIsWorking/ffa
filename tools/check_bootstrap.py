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

    missing_stderr = io.StringIO()
    with mock.patch.object(bootstrap, "find_godot", return_value=None), contextlib.redirect_stderr(
        missing_stderr
    ):
        missing_status = bootstrap.main([])
    if missing_status != 2 or "Godot 4 executable was not found" not in missing_stderr.getvalue():
        raise SystemExit("bootstrap check failed: missing Godot prerequisite did not refuse explicitly")

    godot = Path("/test/godot")
    with mock.patch.object(bootstrap, "find_godot", return_value=godot), mock.patch.object(
        bootstrap, "run_child", return_value=0
    ) as run_child:
        passthrough_status = bootstrap.main(["--", "--fullscreen"])
    expected_command = [
        str(godot),
        "--path",
        str(PROJECT_ROOT),
        "--scene",
        bootstrap.PROJECT_SCENE,
        "--fullscreen",
    ]
    if passthrough_status != 0 or run_child.call_args != mock.call(expected_command, PROJECT_ROOT):
        raise SystemExit(
            "bootstrap check failed: explicit Godot passthrough changed; "
            f"status={passthrough_status}, call={run_child.call_args!r}"
        )

    print(
        "bootstrap check: child return/interrupt and rejected/explicit/missing-prerequisite paths passed (5/5)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
