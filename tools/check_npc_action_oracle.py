#!/usr/bin/env python3
"""Compare forced NPC step, speed, and high-motion actions with the shipping Godot actor."""

from __future__ import annotations

import argparse
import copy
import json
import pathlib
import subprocess
import sys
from typing import Any

from check_godot_project import find_godot


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
SCRATCH = REPO / "scratch" / "tests" / "npc-action-oracle"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
EXPECTED_ACTIONS = (0x04, 0x05, 0x0E, 0x0F, *range(0x90, 0xA0), *range(0xB0, 0xC0), *range(0xC4, 0xE0))
EXPECTED_DIRECTIONS = {1: "east", 2: "west", 4: "north", 8: "south", 5: "northeast",
                       6: "northwest", 9: "southeast", 10: "southwest"}


def directions_for(action: int) -> tuple[int, ...]:
    return tuple(EXPECTED_DIRECTIONS) if action in (0x04, 0x05) else (1, 2, 4, 8)


EXPECTED_CASES = sum(len(directions_for(action)) * 2 for action in EXPECTED_ACTIONS)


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
            record = json.loads(raw, object_pairs_hook=reject_duplicate_keys)
        except (json.JSONDecodeError, OracleError) as exc:
            raise OracleError(f"{path}:{line_number}: {exc}") from exc
        if not isinstance(record, dict) or not isinstance(record.get("record"), str):
            raise OracleError(f"{path}:{line_number}: record must be a JSON object with a string type")
        records.append(record)
    if not records:
        raise OracleError(f"{path}: zero records; VERIFIED NOTHING")
    return records


def index_guest(records: list[dict[str, Any]]) -> tuple[dict[str, dict[str, Any]], dict[tuple[str, int], dict[str, Any]]]:
    metadata = [record for record in records if record["record"] == "metadata"]
    if len(metadata) != 1 or metadata[0].get("schema") != "ffa.npc-action-oracle/v1":
        raise OracleError("guest trace needs exactly one v1 metadata record")
    if metadata[0].get("declared_cases") != EXPECTED_CASES:
        raise OracleError(f"guest metadata declares {metadata[0].get('declared_cases')}/{EXPECTED_CASES} cases")
    cases: dict[str, dict[str, Any]] = {}
    ticks: dict[tuple[str, int], dict[str, Any]] = {}
    for record in records:
        if record["record"] == "case":
            case_id = record.get("case_id")
            if not isinstance(case_id, str) or case_id in cases:
                raise OracleError("guest trace has a missing or duplicate case ID")
            cases[case_id] = record
        elif record["record"] == "tick":
            key = tick_key(record)
            if key in ticks:
                raise OracleError(f"guest trace duplicates tick {key}")
            ticks[key] = record
        elif record["record"] != "metadata":
            raise OracleError(f"guest trace has unknown record type {record['record']!r}")

    expected = {
        (action, direction, collision)
        for action in EXPECTED_ACTIONS
        for direction in directions_for(action)
        for collision in ("allowed", "blocked")
    }
    actual = {(record.get("action"), record.get("direction"), record.get("collision")) for record in cases.values()}
    if actual != expected or len(cases) != EXPECTED_CASES:
        missing = sorted(expected - actual)
        extra = sorted(actual - expected, key=str)
        raise OracleError(
            f"guest case matrix is {len(cases)}/{EXPECTED_CASES}; missing={missing[:4]} extra={extra[:4]}"
        )
    for case_id, record in cases.items():
        expected_id = (
            f"{record['action']:02x}.{EXPECTED_DIRECTIONS[record['direction']]}.{record['collision']}"
        )
        if case_id != expected_id:
            raise OracleError(f"guest case ID {case_id!r} disagrees with semantic fields; expected {expected_id!r}")
    validate_tick_sequences(cases, ticks, "guest")
    return cases, ticks


def index_native(records: list[dict[str, Any]], cases: dict[str, dict[str, Any]]) -> dict[tuple[str, int], dict[str, Any]]:
    metadata = [record for record in records if record["record"] == "metadata"]
    if len(metadata) != 1 or metadata[0].get("schema") != "ffa.npc-action-oracle/v1":
        raise OracleError("native trace needs exactly one v1 metadata record")
    if metadata[0].get("declared_cases") != EXPECTED_CASES:
        raise OracleError(f"native metadata declares {metadata[0].get('declared_cases')}/{EXPECTED_CASES} cases")
    ticks: dict[tuple[str, int], dict[str, Any]] = {}
    for record in records:
        if record["record"] == "metadata":
            continue
        if record["record"] != "tick":
            raise OracleError(f"native trace has unknown record type {record['record']!r}")
        key = tick_key(record)
        if key in ticks:
            raise OracleError(f"native trace duplicates tick {key}")
        ticks[key] = record
    validate_tick_sequences(cases, ticks, "native")
    return ticks


def tick_key(record: dict[str, Any]) -> tuple[str, int]:
    case_id = record.get("case_id")
    tick = record.get("tick")
    if not isinstance(case_id, str) or not isinstance(tick, int) or isinstance(tick, bool) or tick < 0:
        raise OracleError("tick record needs a string case ID and non-negative integer tick")
    return case_id, tick


def validate_tick_sequences(
    cases: dict[str, dict[str, Any]], ticks: dict[tuple[str, int], dict[str, Any]], producer: str
) -> None:
    unknown = sorted({case_id for case_id, _ in ticks} - cases.keys())
    if unknown:
        raise OracleError(f"{producer} trace has ticks for unknown cases {unknown[:4]}")
    for case_id in cases:
        indices = sorted(tick for candidate, tick in ticks if candidate == case_id)
        if not indices:
            raise OracleError(f"{producer} case {case_id} has zero ticks; VERIFIED NOTHING")
        if indices != list(range(len(indices))):
            raise OracleError(f"{producer} case {case_id} tick indices are not contiguous from zero")


def first_difference(left: Any, right: Any, path: str = "") -> tuple[str, Any, Any] | None:
    if type(left) is not type(right):
        return path or "$", left, right
    if isinstance(left, dict):
        if left.keys() != right.keys():
            return f"{path or '$'}.keys", sorted(left), sorted(right)
        for key in left:
            difference = first_difference(left[key], right[key], f"{path}.{key}" if path else key)
            if difference:
                return difference
        return None
    if isinstance(left, list):
        if len(left) != len(right):
            return f"{path}.length", len(left), len(right)
        for index, (left_item, right_item) in enumerate(zip(left, right, strict=True)):
            difference = first_difference(left_item, right_item, f"{path}[{index}]")
            if difference:
                return difference
        return None
    return None if left == right else (path or "$", left, right)


def compare_ticks(
    guest: dict[tuple[str, int], dict[str, Any]], native: dict[tuple[str, int], dict[str, Any]]
) -> tuple[bool, str]:
    guest_keys = sorted(guest)
    native_keys = sorted(native)
    if guest_keys != native_keys:
        missing = sorted(set(guest_keys) - set(native_keys))
        extra = sorted(set(native_keys) - set(guest_keys))
        return False, f"tick set differs: native missing {missing[:2]}, extra {extra[:2]}"
    for key in guest_keys:
        expected = {
            "collision_calls": guest[key].get("collision_calls"),
            "preflight_present": guest[key].get("preflight_present"),
            "before": guest[key].get("before"),
            "after": guest[key].get("after"),
        }
        actual = {
            "collision_calls": native[key].get("collision_calls"),
            "preflight_present": native[key].get("preflight_present"),
            "before": native[key].get("before"),
            "after": native[key].get("after"),
        }
        difference = first_difference(expected, actual)
        if difference:
            path, expected_value, actual_value = difference
            return False, f"{key[0]} tick {key[1]} {path}: guest={expected_value!r} native={actual_value!r}"
    return True, ""


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / "ffa-npc-action-oracle"
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    godot = find_godot()
    if godot is None:
        raise OracleError("Godot 4 executable not found; set GODOT_BIN or install the platform package")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", "ffa-npc-action-oracle"])
    if not executable.is_file():
        raise OracleError(f"build did not produce {executable}")
    run([REPO / "scripts" / "build-rom.sh"])
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run(
        [
            godot,
            "--headless",
            "--audio-driver",
            "Dummy",
            "--path",
            REPO,
            "--script",
            "res://godot/game/npc_action_oracle_runner.gd",
            "--",
            "--guest",
            GUEST,
            "--out",
            NATIVE,
        ]
    )
    cases, guest_ticks = index_guest(load_jsonl(GUEST))
    native_ticks = index_native(load_jsonl(NATIVE), cases)
    exact, message = compare_ticks(guest_ticks, native_ticks)
    if not exact:
        raise OracleError("first NPC action divergence: " + message)

    mutation = copy.deepcopy(native_ticks)
    for mutation_key, field in [
        (("90.east.allowed", 0), "phase"),
        (("0f.east.allowed", 0), "movement_speed"),
        (("05.northeast.allowed", 0), "object_direction"),
    ]:
        mutation[mutation_key]["after"][field] ^= 1
        detected, mutation_message = compare_ticks(guest_ticks, mutation)
        if detected:
            raise OracleError(f"mutation selftest failed: changed native {field} was accepted")
        print(f"mutation selftest: rejected {mutation_key[0]} tick {mutation_key[1]} ({mutation_message})")
        mutation[mutation_key]["after"][field] ^= 1
    allowed = sum(record.get("collision") == "allowed" for record in cases.values())
    blocked = sum(record.get("collision") == "blocked" for record in cases.values())
    print(
        f"NPC action oracle: {len(cases)}/{EXPECTED_CASES} cases and "
        f"{len(native_ticks)}/{len(guest_ticks)} behavior ticks exact"
    )
    print(f"allowed: {allowed}/{EXPECTED_CASES // 2}; blocked: {blocked}/{EXPECTED_CASES // 2}")
    direction_counts = {
        name: sum(record.get("direction") == direction for record in cases.values())
        for direction, name in EXPECTED_DIRECTIONS.items()
    }
    print(
        "directions: "
        + "; ".join(
            f"{name}: {direction_counts[name]}/{sum(direction in directions_for(action) for action in EXPECTED_ACTIONS) * 2}"
            for direction, name in EXPECTED_DIRECTIONS.items()
        )
    )
    return 0


def selftest() -> int:
    records: list[dict[str, Any]] = [
        {
            "record": "metadata",
            "schema": "ffa.npc-action-oracle/v1",
            "declared_cases": EXPECTED_CASES,
        }
    ]
    for action in EXPECTED_ACTIONS:
        for direction in directions_for(action):
            direction_name = EXPECTED_DIRECTIONS[direction]
            for collision in ("allowed", "blocked"):
                case_id = f"{action:02x}.{direction_name}.{collision}"
                records.append(
                    {
                        "record": "case",
                        "case_id": case_id,
                        "action": action,
                        "direction": direction,
                        "collision": collision,
                    }
                )
                records.append(
                    {
                        "record": "tick",
                        "case_id": case_id,
                        "tick": 0,
                        "collision_calls": 1,
                        "preflight_present": True,
                        "before": {"phase": 0},
                        "after": {"phase": 1},
                    }
                )
    cases, matrix_ticks = index_guest(records)
    missing_north = [
        record
        for record in records
        if record.get("case_id") != "90.north.allowed"
    ]
    matrix_rejected = False
    try:
        index_guest(missing_north)
    except OracleError:
        matrix_rejected = True

    event = {
        "record": "tick",
        "case_id": "90.allowed",
        "tick": 0,
        "collision_calls": 1,
        "preflight_present": True,
        "before": {"phase": 0},
        "after": {"phase": 1},
    }
    guest = {("90.allowed", 0): event}
    native = {("90.allowed", 0): copy.deepcopy(event)}
    exact, _ = compare_ticks(guest, native)
    native[("90.allowed", 0)]["after"]["phase"] = 2
    mutated_exact, message = compare_ticks(guest, native)
    if (
        len(cases) != EXPECTED_CASES
        or len(matrix_ticks) != EXPECTED_CASES
        or not matrix_rejected
        or not exact
        or mutated_exact
        or "after.phase" not in message
    ):
        raise OracleError("comparator selftest did not distinguish exact and mutated traces")
    print(f"NPC action oracle selftest: {EXPECTED_CASES}-case matrix accepted, missing north case and changed phase rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError) as exc:
        print(f"NPC action oracle FAILED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
