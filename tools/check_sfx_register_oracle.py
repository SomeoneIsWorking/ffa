#!/usr/bin/env python3
"""Compare native decoded SFX register programs with the live FFA sound engine."""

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
SCRATCH = REPO / "scratch" / "tests" / "sfx-register"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.sfx-register-program/v1"
REQUEST_COUNT = 37
CHANNEL_REGISTER_COUNTS = {"channel_1": 5, "channel_4": 2}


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


def index(records: list[dict[str, Any]], producer: str) -> dict[int, dict[str, Any]]:
    metadata = [record for record in records if record.get("record") == "metadata"]
    if (
        len(metadata) != 1
        or metadata[0].get("schema") != SCHEMA
        or metadata[0].get("producer") != producer
        or metadata[0].get("declared_cases") != REQUEST_COUNT
    ):
        raise OracleError(f"{producer} needs one {SCHEMA} metadata record declaring 37 cases")
    cases: dict[int, dict[str, Any]] = {}
    for record in records:
        if record.get("record") == "metadata":
            continue
        request_id = record.get("request_id")
        if (
            record.get("record") != "case"
            or type(request_id) is not int
            or not 1 <= request_id <= REQUEST_COUNT
            or request_id in cases
        ):
            raise OracleError(f"{producer} has an unknown, malformed, or duplicate request")
        validate_case(record, producer)
        cases[request_id] = record
    expected = set(range(1, REQUEST_COUNT + 1))
    if set(cases) != expected:
        raise OracleError(
            f"{producer} request matrix is {len(cases)}/{REQUEST_COUNT}; "
            f"missing={sorted(expected - cases.keys())} extra={sorted(cases.keys() - expected)}"
        )
    return cases


def validate_case(record: dict[str, Any], producer: str) -> None:
    greatest_end = 0
    has_loop = False
    for channel_name, register_count in CHANNEL_REGISTER_COUNTS.items():
        channel = record.get(channel_name)
        if not isinstance(channel, dict) or not isinstance(channel.get("events"), list):
            raise OracleError(f"{producer} request {record.get('request_id')} lacks {channel_name}")
        previous_end = 0
        events = channel["events"]
        for event in events:
            if not isinstance(event, dict):
                raise OracleError(f"{producer} has a malformed {channel_name} event")
            start = event.get("start_tick")
            duration = event.get("duration_ticks")
            registers = event.get("registers")
            if (
                type(start) is not int
                or type(duration) is not int
                or start != previous_end
                or not 0 < duration < 0xF0
                or not isinstance(registers, list)
                or len(registers) != register_count
                or any(type(value) is not int or not 0 <= value <= 0xFF for value in registers)
            ):
                raise OracleError(f"{producer} has a non-contiguous or malformed {channel_name} event")
            previous_end = start + duration
        loop_index = channel.get("loop_event_index")
        loop_start = channel.get("loop_start_tick")
        loop_period = channel.get("loop_period_ticks")
        if type(loop_index) is not int or type(loop_start) is not int or type(loop_period) is not int:
            raise OracleError(f"{producer} has malformed {channel_name} loop metadata")
        if loop_index >= 0:
            has_loop = True
            if (
                loop_index >= len(events)
                or loop_start != events[loop_index]["start_tick"]
                or loop_period <= 0
                or loop_start + loop_period != previous_end
            ):
                raise OracleError(f"{producer} has an invalid {channel_name} loop span")
        elif (loop_index, loop_start, loop_period) != (-1, -1, 0):
            raise OracleError(f"{producer} has stray {channel_name} loop metadata")
        if channel.get("total_ticks") != previous_end:
            raise OracleError(f"{producer} has an inconsistent {channel_name} duration")
        greatest_end = max(greatest_end, previous_end)
    expected_total = -1 if has_loop else greatest_end
    if record.get("total_ticks") != expected_total:
        raise OracleError(f"{producer} request {record.get('request_id')} has an inconsistent duration")


def compare(
    guest: dict[int, dict[str, Any]], native: dict[int, dict[str, Any]]
) -> tuple[bool, str]:
    for request_id in range(1, REQUEST_COUNT + 1):
        for field in ("total_ticks", "channel_1", "channel_4"):
            if guest[request_id].get(field) != native[request_id].get(field):
                return False, f"request ${request_id:02x}.{field} differs"
    return True, ""


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [
        {
            "record": "metadata",
            "schema": SCHEMA,
            "producer": producer,
            "rom_sha1": "fixture",
            "declared_cases": REQUEST_COUNT,
        }
    ]
    for request_id in range(1, REQUEST_COUNT + 1):
        records.append(
            {
                "record": "case",
                "request_id": request_id,
                "total_ticks": 1,
                "channel_1": {
                    "events": [{"start_tick": 0, "duration_ticks": 1, "registers": [0, 1, 2, 3, 4]}],
                    "total_ticks": 1,
                    "loop_event_index": -1,
                    "loop_start_tick": -1,
                    "loop_period_ticks": 0,
                },
                "channel_4": {
                    "events": [],
                    "total_ticks": 0,
                    "loop_event_index": -1,
                    "loop_start_tick": -1,
                    "loop_period_ticks": 0,
                },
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
    executable = BUILD / "ffa-sfx-register-oracle"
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
            "res://godot/audio/sfx_register_oracle_runner.gd",
            "--",
            "--out",
            NATIVE,
        ]
    )
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-sfx-decoder")
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError(message)
    event_count = sum(
        len(case[channel]["events"])
        for case in guest.values()
        for channel in CHANNEL_REGISTER_COUNTS
    )
    if event_count == 0:
        raise OracleError("37 requests produced zero register events; VERIFIED NOTHING")
    print(f"SFX register oracle: exact {REQUEST_COUNT}/{REQUEST_COUNT} requests, {event_count} events")
    return 0


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-sfx-decoder"), "godot-native-sfx-decoder")
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal fixture rejected: " + message)
    mutated = copy.deepcopy(native)
    mutated[0x06]["channel_1"]["events"][0]["registers"][3] ^= 1
    detected, message = compare(guest, mutated)
    if detected or "request $06.channel_1" not in message:
        raise OracleError("register mutation was not identified")
    try:
        index(fixture("godot-native-sfx-decoder")[:-1], "godot-native-sfx-decoder")
    except OracleError:
        pass
    else:
        raise OracleError("incomplete 36/37 matrix was accepted")
    print("SFX register comparator selftest: equal matrix accepted; register mutation and 36/37 rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    try:
        return selftest() if args.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError) as exc:
        print(f"SFX register oracle FAILED: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
