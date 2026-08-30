#!/usr/bin/env python3
"""Compare FFA's live shield-contact reaction with the shipping Godot rule owner."""

from __future__ import annotations

import argparse
import copy
import json
import pathlib
import subprocess
from typing import Any

from check_godot_project import find_godot


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build-clang"
SCRATCH = REPO / "scratch" / "tests" / "player-shield-contact"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.player-shield-contact/v1"
DIRECTIONS = {1: ("east", 2, (1, 0)), 2: ("west", 1, (-1, 0)), 4: ("north", 8, (0, -1)), 8: ("south", 4, (0, 1))}
CASE_COUNT = len(DIRECTIONS) * 2
COMPARABLE = (
    "direction",
    "push_succeeds",
    "push_direction",
    "player_direction",
    "npc_direction",
    "npc_collision",
    "npc_y",
    "npc_x",
    "npc_delay",
    "npc_damage_timer",
)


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
        if not isinstance(value, dict) or not isinstance(value.get("record"), str):
            raise OracleError(f"{path}:{line_number}: expected an object with a record type")
        records.append(value)
    if not records:
        raise OracleError(f"{path}: zero records; VERIFIED NOTHING")
    return records


def index(records: list[dict[str, Any]], producer: str) -> dict[str, dict[str, Any]]:
    metadata = [record for record in records if record["record"] == "metadata"]
    if len(metadata) != 1 or metadata[0].get("schema") != SCHEMA or metadata[0].get("producer") != producer:
        raise OracleError(f"{producer} trace needs exactly one {SCHEMA} metadata record")
    if metadata[0].get("declared_cases") != CASE_COUNT:
        raise OracleError(f"{producer} declares {metadata[0].get('declared_cases')}/{CASE_COUNT} cases")
    cases: dict[str, dict[str, Any]] = {}
    for record in records:
        if record["record"] == "metadata":
            continue
        if record["record"] != "case" or not isinstance(record.get("case_id"), str):
            raise OracleError(f"{producer} trace contains an unknown or malformed record")
        case_id = record["case_id"]
        if case_id in cases:
            raise OracleError(f"{producer} duplicates case {case_id}")
        cases[case_id] = record
    expected = {f"{name}.{outcome}" for name, _, _ in DIRECTIONS.values() for outcome in ("blocked", "success")}
    if set(cases) != expected:
        raise OracleError(f"{producer} case matrix is {len(cases)}/{CASE_COUNT}; missing={sorted(expected - cases.keys())}")
    return cases


def expected_case(direction: int, push_succeeds: bool) -> dict[str, Any]:
    name, reverse, (delta_x, delta_y) = DIRECTIONS[direction]
    initial_x = 64 + delta_x * 8
    initial_y = 64 + delta_y * 8
    return {
        "case_id": f"{name}.{'success' if push_succeeds else 'blocked'}",
        "direction": direction,
        "push_succeeds": push_succeeds,
        "push_direction": 0x80 | direction,
        "player_direction": (0x40 | direction) if push_succeeds else direction,
        "npc_direction": (0x90 | direction) if push_succeeds else reverse,
        "npc_collision": 0xB1,
        "npc_y": initial_y + (delta_y * 6 if push_succeeds else 0),
        "npc_x": initial_x + (delta_x * 6 if push_succeeds else 0),
        "npc_delay": 1,
        "npc_damage_timer": 1,
    }


def validate_guest(cases: dict[str, dict[str, Any]]) -> None:
    for direction in DIRECTIONS:
        for push_succeeds in (False, True):
            expected = expected_case(direction, push_succeeds)
            record = cases[expected["case_id"]]
            for key in COMPARABLE:
                if type(record.get(key)) is not type(expected[key]) or record.get(key) != expected[key]:
                    raise OracleError(f"guest {expected['case_id']} {key}: got {record.get(key)!r}, expected {expected[key]!r}")
            expected_calls = (2, 1, 1) if push_succeeds else (1, 0, 0)
            calls = tuple(record.get(key) for key in ("boundary_calls", "tile_collision_calls", "object_collision_calls"))
            if record.get("push_calls") != 1 or calls != expected_calls:
                raise OracleError(f"guest {expected['case_id']} call denominator is push={record.get('push_calls')}, layers={calls}")
            if record.get("push_object") != 7 or record.get("player_collision") != 0xC9 or record.get("return_a") != 0xC9:
                raise OracleError(f"guest {expected['case_id']} changed an invariant object/return byte")


def compare(guest: dict[str, dict[str, Any]], native: dict[str, dict[str, Any]]) -> tuple[bool, str]:
    for case_id in sorted(guest):
        for key in COMPARABLE:
            expected = guest[case_id].get(key)
            actual = native[case_id].get(key)
            if type(expected) is not type(actual) or expected != actual:
                return False, f"{case_id}.{key}: guest={expected!r} native={actual!r}"
    return True, ""


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / "ffa-player-shield-contact-oracle"
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build-clang first")
    godot = find_godot()
    if godot is None:
        raise OracleError("Godot 4 executable not found; set GODOT_BIN or install the platform package")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", executable.name])
    run([REPO / "scripts" / "build-rom.sh"])
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run([godot, "--headless", "--path", REPO, "--script",
         "res://godot/game/player_shield_contact_oracle_runner.gd", "--", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-shield-contact")
    validate_guest(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first shield-contact divergence: " + message)
    mutation = copy.deepcopy(native)
    mutation["east.success"]["npc_collision"] ^= 0x10
    detected, mutation_message = compare(guest, mutation)
    if detected:
        raise OracleError("mutation selftest accepted a changed native collision class")
    print(f"Player shield contact oracle: {len(native)}/{CASE_COUNT} direction/outcome cases exact")
    print(f"mutation selftest: rejected changed collision class ({mutation_message})")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [{"record": "metadata", "schema": SCHEMA,
                                      "producer": producer, "declared_cases": CASE_COUNT}]
    for direction in DIRECTIONS:
        for push_succeeds in (False, True):
            record = {"record": "case", **expected_case(direction, push_succeeds)}
            if producer == "sameboy-byte-identical-guest":
                record.update({"push_calls": 1, "boundary_calls": 2 if push_succeeds else 1,
                               "tile_collision_calls": 1 if push_succeeds else 0,
                               "object_collision_calls": 1 if push_succeeds else 0,
                               "push_object": 7, "player_collision": 0xC9, "return_a": 0xC9})
            records.append(record)
    return records


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-shield-contact"), "godot-native-shield-contact")
    validate_guest(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal fixture was rejected: " + message)
    native["east.success"]["npc_x"] += 1
    detected, message = compare(guest, native)
    if detected or "npc_x" not in message:
        raise OracleError("changed NPC position was not identified")
    truncated = fixture("sameboy-byte-identical-guest")[:-1]
    try:
        index(truncated, "sameboy-byte-identical-guest")
    except OracleError:
        pass
    else:
        raise OracleError("7/8 case denominator was accepted")
    print("Player shield contact oracle selftest: exact matrix accepted; changed position and 7/8 cases rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError) as exc:
        print(f"player shield contact oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
