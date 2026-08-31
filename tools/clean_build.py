#!/usr/bin/env python3
"""Remove this repository's explicit build trees after validating their scope."""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil


REPO = Path(__file__).resolve().parents[1]
BUILD_NAME = re.compile(r"build(?:-[A-Za-z0-9_.-]+)?\Z")


def build_target(name: str) -> Path:
    if not BUILD_NAME.fullmatch(name):
        raise ValueError(f"refusing non-build target: {name}")
    target = REPO / name
    if target.is_symlink() or target.resolve().parent != REPO:
        raise ValueError(f"refusing build target outside repository root: {target}")
    return target


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true", help="test scope validation without deleting")
    parser.add_argument("trees", nargs="*", help="root build tree names, such as build")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if not args.trees:
        parser.error("at least one build tree is required")
    for name in args.trees:
        try:
            target = build_target(name)
        except ValueError as error:
            parser.error(str(error))
        if not target.exists():
            print(f"build cleanup: {target.name} is already absent")
            continue
        if not target.is_dir():
            raise SystemExit(f"build cleanup refused non-directory: {target}")
        try:
            shutil.rmtree(target)
        except OSError as error:
            raise SystemExit(f"build cleanup failed for {target}: {error}") from error
        print(f"build cleanup: removed {target.name}")
    return 0


def selftest() -> int:
    accepted = ("build", "build-debug", "build-release.1")
    rejected = ("../build", "scratch/build", "_build", "build/")
    for name in accepted:
        build_target(name)
    for name in rejected:
        try:
            build_target(name)
        except ValueError:
            continue
        raise AssertionError(f"unsafe build target was accepted: {name}")
    print(f"build cleanup self-test: accepted {len(accepted)}, rejected {len(rejected)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
