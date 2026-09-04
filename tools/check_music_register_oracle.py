#!/usr/bin/env python3
"""Compare native music sequencing with the live FFA sound engine."""

from __future__ import annotations

import argparse
import copy
import json
import pathlib
import subprocess
from typing import Any

from check_godot_project import find_godot


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
SCRATCH = REPO / "scratch" / "tests" / "music-register"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.music-register-frames/v1"
REQUEST_COUNT = 30
FRAMES_PER_REQUEST = 240
BASE_REGISTERS = {
    "channel_1_duty",
    "channel_1_volume",
    "channel_1_frequency_low",
    "channel_1_frequency_high",
    "channel_2_duty",
    "channel_2_volume",
    "channel_2_frequency_low",
    "channel_2_frequency_high",
    "channel_3_enable",
    "channel_3_volume",
    "channel_3_frequency_low",
    "channel_3_frequency_high",
    "stereo_pan",
}
VALID_REGISTERS = BASE_REGISTERS | {f"wave_{index:02d}" for index in range(16)}


class OracleError(RuntimeError):
    pass


def reject_duplicate_keys(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise OracleError(f"duplicate JSON key {key!r}")
        result[key] = value
    return result


def load_jsonl(path: pathlib.Path) -> list[dict[str, Any]]:
    if not path.is_file():
        raise OracleError(f"missing trace {path}")
    records: list[dict[str, Any]] = []
    for line_number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not raw.strip():
            continue
        try:
            value = json.loads(raw, object_pairs_hook=reject_duplicate_keys)
        except (json.JSONDecodeError, OracleError) as exc:
            raise OracleError(f"{path}:{line_number}: {exc}") from exc
        if not isinstance(value, dict):
            raise OracleError(f"{path}:{line_number}: expected an object")
        records.append(value)
    if not records:
        raise OracleError(f"{path}: zero records; VERIFIED NOTHING")
    return records


def index(
    records: list[dict[str, Any]], producer: str
) -> dict[tuple[int, int], list[dict[str, Any]]]:
    metadata = [record for record in records if record.get("record") == "metadata"]
    if (
        len(metadata) != 1
        or metadata[0].get("schema") != SCHEMA
        or metadata[0].get("producer") != producer
        or metadata[0].get("declared_cases") != REQUEST_COUNT
        or metadata[0].get("frames_per_case") != FRAMES_PER_REQUEST
    ):
        raise OracleError(
            f"{producer} needs one {SCHEMA} metadata record declaring "
            f"{REQUEST_COUNT} cases x {FRAMES_PER_REQUEST} frames"
        )
    frames: dict[tuple[int, int], list[dict[str, Any]]] = {}
    for record in records:
        if record.get("record") == "metadata":
            continue
        request_id = record.get("request_id")
        frame = record.get("frame")
        writes = record.get("writes")
        key = (request_id, frame)
        if (
            record.get("record") != "frame"
            or type(request_id) is not int
            or type(frame) is not int
            or not 1 <= request_id <= REQUEST_COUNT
            or not 0 <= frame < FRAMES_PER_REQUEST
            or key in frames
            or not isinstance(writes, list)
        ):
            raise OracleError(f"{producer} has an unknown, malformed, or duplicate frame")
        for write in writes:
            if (
                not isinstance(write, dict)
                or set(write) != {"register", "value"}
                or write.get("register") not in VALID_REGISTERS
                or type(write.get("value")) is not int
                or not 0 <= write["value"] <= 0xFF
            ):
                raise OracleError(f"{producer} request {request_id} frame {frame} has a malformed write")
        frames[key] = writes
    expected = {
        (request_id, frame)
        for request_id in range(1, REQUEST_COUNT + 1)
        for frame in range(FRAMES_PER_REQUEST)
    }
    if set(frames) != expected:
        missing = sorted(expected - frames.keys())
        extra = sorted(frames.keys() - expected)
        raise OracleError(
            f"{producer} frame matrix is {len(frames)}/{len(expected)}; "
            f"missing={missing[:5]} extra={extra[:5]}"
        )
    return frames


def compare(
    guest: dict[tuple[int, int], list[dict[str, Any]]],
    native: dict[tuple[int, int], list[dict[str, Any]]],
) -> tuple[bool, str]:
    for key in sorted(guest):
        if guest[key] != native[key]:
            return False, f"request ${key[0]:02x} frame {key[1]} register writes differ"
    return True, ""


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [
        {
            "record": "metadata",
            "schema": SCHEMA,
            "producer": producer,
            "rom_sha1": "fixture",
            "declared_cases": REQUEST_COUNT,
            "frames_per_case": FRAMES_PER_REQUEST,
        }
    ]
    for request_id in range(1, REQUEST_COUNT + 1):
        for frame in range(FRAMES_PER_REQUEST):
            writes = []
            if frame == 0:
                writes = [{"register": "channel_2_frequency_low", "value": request_id}]
            records.append(
                {
                    "record": "frame",
                    "request_id": request_id,
                    "frame": frame,
                    "writes": writes,
                }
            )
    return records


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    godot = find_godot()
    if godot is None:
        raise OracleError("Godot 4 executable not found")
    executable = BUILD / "ffa-music-register-oracle"
    if not executable.is_file():
        raise OracleError(f"missing oracle executable {executable}; build the project first")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run([executable, "--out", GUEST])
    run(
        [
            godot,
            "--headless",
            "--path",
            REPO,
            "--script",
            "res://godot/audio/music_register_oracle_runner.gd",
            "--",
            "--out",
            NATIVE,
        ]
    )
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-music-sequencer")
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError(message)
    write_count = sum(len(writes) for writes in guest.values())
    if write_count == 0:
        raise OracleError("7,200 frames produced zero register writes; VERIFIED NOTHING")
    print(
        f"Music register oracle: exact {REQUEST_COUNT}/{REQUEST_COUNT} requests, "
        f"{len(guest)} frames, {write_count} writes"
    )
    return 0


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-music-sequencer"), "godot-native-music-sequencer")
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal fixture rejected: " + message)
    mutated = copy.deepcopy(native)
    mutated[(0x1C, 0)][0]["value"] ^= 1
    detected, message = compare(guest, mutated)
    if detected or "request $1c frame 0" not in message:
        raise OracleError("register mutation was not identified")
    incomplete = fixture("godot-native-music-sequencer")[:-1]
    try:
        index(incomplete, "godot-native-music-sequencer")
    except OracleError:
        pass
    else:
        raise OracleError("incomplete 7,199/7,200 frame matrix was accepted")
    print("Music register comparator selftest: equality accepted; mutation and incomplete matrix rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    try:
        return selftest() if args.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError) as exc:
        print(f"Music register oracle FAILED: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
