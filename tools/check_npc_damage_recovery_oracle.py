#!/usr/bin/env python3
"""Differentially check the native NPC damage-recovery owner against the C++ oracle."""

from __future__ import annotations

import argparse
import copy
import math
import pathlib
from typing import Any

from check_godot_project import find_godot
from check_npc_action_oracle import OracleError, first_difference, load_jsonl, run


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
SCRATCH = REPO / "scratch" / "tests" / "npc-damage-recovery"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.npc-damage-recovery/v1"
STATE_FIELDS = (
    "behavior", "action", "speed", "saved_speed", "delay", "timer", "pending_damage", "hp",
    "direction", "collision_flags", "source_collision_flags", "x", "y",
)
CASE_FIELDS = (
    "record", "case_id", "kind", "collision_direction", "initial", "sample", "due",
    "recovery_calls", "damage_calls", "boundary_count", "sfx_calls", "last_sfx",
)
METADATA_FIELDS = (
    "record", "schema", "rom_sha1", "declared_cases", "entry_address", "tick_address",
    "tick_sample_address", "npc_object_slot",
)
NATIVE_METADATA_FIELDS = (*METADATA_FIELDS, "producer")
EXPECTED_CASES = 1241
PENDING_DAMAGE_VALUES = (0, 3, 0x8000, 0x8003, 0x8008, 0x8010)


def _integer(value: Any, name: str) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise OracleError(f"{name} must be an integer")
    return value


def _normalize_godot_numbers(value: Any) -> Any:
    """Godot JSON emits numeric properties as floats; accept only integral finite values."""
    if isinstance(value, dict):
        return {key: _normalize_godot_numbers(item) for key, item in value.items()}
    if isinstance(value, list):
        return [_normalize_godot_numbers(item) for item in value]
    if isinstance(value, float):
        if not math.isfinite(value) or not value.is_integer():
            raise OracleError("native trace contains a non-integral or non-finite JSON number")
        return int(value)
    return value


def _state(record: Any, where: str) -> dict[str, Any]:
    if not isinstance(record, dict):
        raise OracleError(f"{where} must be an object")
    unknown = sorted(set(record) - set(STATE_FIELDS))
    missing = sorted(set(STATE_FIELDS) - set(record))
    if unknown:
        raise OracleError(f"{where} has unknown fields {unknown}")
    if missing:
        raise OracleError(f"{where} is missing fields {missing}")
    for field in STATE_FIELDS:
        value = _integer(record[field], f"{where}.{field}")
        if value < 0 or value > 0xFFFF:
            raise OracleError(f"{where}.{field} is outside unsigned 16-bit range")
    for field in ("action", "behavior", "speed", "saved_speed", "delay", "timer",
                  "direction", "collision_flags", "source_collision_flags", "x", "y"):
        if record[field] > 0xFF:
            raise OracleError(f"{where}.{field} is outside unsigned byte range")
    return record


def _validate_record(record: dict[str, Any], producer: str) -> None:
    record_type = record.get("record")
    if not isinstance(record_type, str):
        raise OracleError(f"{producer} record has no string record type")
    allowed = NATIVE_METADATA_FIELDS if producer == "native" and record_type == "metadata" else (
        METADATA_FIELDS if record_type == "metadata" else CASE_FIELDS
    )
    unknown = sorted(set(record) - set(allowed))
    if unknown:
        raise OracleError(f"{producer} {record_type} has unknown fields {unknown}")
    if record_type == "metadata":
        missing = sorted(set(METADATA_FIELDS) - set(record))
        if missing:
            raise OracleError(f"{producer} metadata is missing fields {missing}")
        if record["schema"] != SCHEMA or not isinstance(record["schema"], str):
            raise OracleError(f"{producer} metadata has schema {record.get('schema')!r}, expected {SCHEMA!r}")
        if not isinstance(record["rom_sha1"], str) or len(record["rom_sha1"]) != 40:
            raise OracleError(f"{producer} metadata has malformed rom_sha1")
        for field in ("declared_cases", "entry_address", "tick_address", "tick_sample_address", "npc_object_slot"):
            if _integer(record[field], f"{producer}.metadata.{field}") < 0:
                raise OracleError(f"{producer} metadata has negative {field}")
        if producer == "native" and record.get("producer") != "godot-native-npc-damage-recovery":
            raise OracleError("native metadata has an unexpected producer")
        return
    if record_type != "case":
        raise OracleError(f"{producer} has unknown record type {record_type!r}")
    missing = sorted(set(CASE_FIELDS) - set(record))
    if missing:
        raise OracleError(f"{producer} case is missing fields {missing}")
    if not isinstance(record["case_id"], str) or not record["case_id"]:
        raise OracleError(f"{producer} case has malformed case_id")
    if record["kind"] not in ("entry", "tick"):
        raise OracleError(f"{producer} case {record['case_id']} has unknown kind")
    direction = _integer(record["collision_direction"], f"{producer}.{record['case_id']}.collision_direction")
    if direction not in (1, 2, 4, 8):
        raise OracleError(f"{producer} case {record['case_id']} has invalid collision direction")
    _state(record["initial"], f"{producer}.{record['case_id']}.initial")
    _state(record["sample"], f"{producer}.{record['case_id']}.sample")
    due = record["due"]
    if not isinstance(due, bool):
        raise OracleError(f"{producer} case {record['case_id']}.due must be boolean")
    for field in ("recovery_calls", "damage_calls", "boundary_count", "sfx_calls"):
        value = _integer(record[field], f"{producer}.{record['case_id']}.{field}")
        if value < 0:
            raise OracleError(f"{producer} case {record['case_id']}.{field} is negative")
    last_sfx = _integer(record["last_sfx"], f"{producer}.{record['case_id']}.last_sfx")
    if last_sfx < -1 or last_sfx > 0xFF:
        raise OracleError(f"{producer} case {record['case_id']} has invalid last_sfx")


def _expected_ids(pending: tuple[int, ...]) -> set[str]:
    result = {
        f"entry-{behavior}-{flags}-{speed}-{direction}"
        for behavior in (0, 5, 31, 32)
        for flags in (0x91, 0xA9, 0xA8)
        for speed in (0, 3, 7)
        for direction in (1, 2, 4, 8)
    }
    result.update(
        f"tick-{timer}-{speed}-{saved}-{behavior}-{damage}"
        for timer in (60, 45, 44, 43, 1, 0)
        for speed in (0, 1, 2, 7, 64)
        for saved in (0, 5)
        for behavior in (0, 5, 32)
        for damage in pending
    )
    result.update(f"waiting-{delay}-{timer}" for delay in (0, 2) for timer in (44, 1))
    result.update(f"restoration-{source}-{live}" for source in (0x91, 0xA9, 0xB5)
                  for live in (0x19, 0x1A, 0x15))
    result.update(f"reverse-{direction}" for direction in (1, 2, 4, 8))
    return result


def _decimal_parts(case_id: str, prefix: str, count: int) -> list[int]:
    parts = case_id.split("-")
    if parts[0] != prefix or len(parts) != count:
        raise OracleError(f"case {case_id} has malformed {prefix} ID")
    try:
        return [int(part, 10) for part in parts[1:]]
    except ValueError as exc:
        raise OracleError(f"case {case_id} has non-decimal matrix fields") from exc


def _validate_case_matrix(case_id: str, record: dict[str, Any], producer: str) -> None:
    initial = record["initial"]
    if case_id.startswith("entry-"):
        behavior, flags, speed, direction = _decimal_parts(case_id, "entry", 5)
        expected = {
            "behavior": behavior, "collision_flags": flags, "speed": speed,
            "collision_direction": direction,
        }
    elif case_id.startswith("tick-"):
        timer, speed, saved, behavior, pending = _decimal_parts(case_id, "tick", 6)
        expected = {
            "timer": timer, "speed": speed, "saved_speed": saved,
            "behavior": behavior, "pending_damage": pending,
        }
    elif case_id.startswith("waiting-"):
        delay, timer = _decimal_parts(case_id, "waiting", 3)
        expected = {"delay": delay, "timer": timer}
    elif case_id.startswith("restoration-"):
        source, live = _decimal_parts(case_id, "restoration", 3)
        expected = {"source_collision_flags": source, "collision_flags": live, "timer": 1}
    elif case_id.startswith("reverse-"):
        (direction,) = _decimal_parts(case_id, "reverse", 2)
        expected = {"direction": direction, "timer": 44}
    else:
        raise OracleError(f"{producer} case {case_id} has an unknown matrix prefix")
    for field, value in expected.items():
        actual = record["collision_direction"] if field == "collision_direction" else initial[field]
        if actual != value:
            raise OracleError(
                f"{producer} case {case_id} disagrees with initial {field}: "
                f"ID={value} initial={actual}"
            )


def _index(records: list[dict[str, Any]], producer: str) -> tuple[dict[str, Any], dict[str, dict[str, Any]]]:
    if producer == "native":
        records[:] = [_normalize_godot_numbers(record) for record in records]
    for record in records:
        _validate_record(record, producer)
    metadata = [record for record in records if record["record"] == "metadata"]
    if len(metadata) != 1:
        raise OracleError(f"{producer} trace needs exactly one metadata record")
    declared = metadata[0]["declared_cases"]
    if declared != EXPECTED_CASES:
        raise OracleError(f"{producer} metadata declares {declared}/{EXPECTED_CASES} cases")
    cases: dict[str, dict[str, Any]] = {}
    for record in records:
        if record["record"] != "case":
            continue
        case_id = record["case_id"]
        if case_id in cases:
            raise OracleError(f"{producer} trace duplicates case {case_id}")
        cases[case_id] = record
    expected = _expected_ids(PENDING_DAMAGE_VALUES)
    if len(cases) != declared or set(cases) != expected:
        raise OracleError(
            f"{producer} trace is incomplete: {len(cases)}/{declared}; "
            f"missing={sorted(expected - set(cases))[:3]} extra={sorted(set(cases) - expected)[:3]}"
        )
    for case_id, record in cases.items():
        expected_kind = "entry" if case_id.startswith("entry-") else "tick"
        if record["kind"] != expected_kind:
            raise OracleError(f"{producer} case {case_id} has kind {record['kind']!r}, expected {expected_kind!r}")
        _validate_case_matrix(case_id, record, producer)
        expected_due = expected_kind == "tick" and record["initial"]["delay"] == 1
        if record["due"] != expected_due:
            raise OracleError(f"{producer} case {case_id} has inconsistent due flag")
    return metadata[0], cases


def compare_traces(guest_records: list[dict[str, Any]], native_records: list[dict[str, Any]]) -> None:
    guest_metadata, guest = _index(guest_records, "guest")
    native_metadata, native = _index(native_records, "native")
    for field in METADATA_FIELDS:
        if guest_metadata[field] != native_metadata[field]:
            raise OracleError(f"metadata mismatch at {field}: guest={guest_metadata[field]!r} native={native_metadata[field]!r}")
    for case_id in sorted(guest):
        difference = first_difference(guest[case_id], native[case_id])
        if difference:
            path, expected, actual = difference
            raise OracleError(f"first NPC damage-recovery divergence {case_id} {path}: guest={expected!r} native={actual!r}")


def _fixture_trace() -> list[dict[str, Any]]:
    metadata = {
        "record": "metadata", "schema": SCHEMA, "rom_sha1": "0" * 40, "declared_cases": EXPECTED_CASES,
        "entry_address": 1, "tick_address": 2, "tick_sample_address": 3, "npc_object_slot": 7,
    }
    records: list[dict[str, Any]] = [metadata]
    for case_id in sorted(_expected_ids(PENDING_DAMAGE_VALUES)):
        initial = {field: 0 for field in STATE_FIELDS}
        initial.update({"action": 1, "delay": 1, "hp": 8, "direction": 0x91})
        if case_id.startswith("entry-"):
            behavior, flags, speed, direction = _decimal_parts(case_id, "entry", 5)
            initial.update({"behavior": behavior, "collision_flags": flags, "speed": speed, "delay": 2})
            collision_direction = direction
            kind = "entry"
        elif case_id.startswith("tick-"):
            timer, speed, saved, behavior, pending = _decimal_parts(case_id, "tick", 6)
            initial.update({"timer": timer, "speed": speed, "saved_speed": saved,
                            "behavior": behavior, "pending_damage": pending})
            collision_direction = 1
            kind = "tick"
        elif case_id.startswith("waiting-"):
            delay, timer = _decimal_parts(case_id, "waiting", 3)
            initial.update({"delay": delay, "timer": timer})
            collision_direction = 1
            kind = "tick"
        elif case_id.startswith("restoration-"):
            source, live = _decimal_parts(case_id, "restoration", 3)
            initial.update({"source_collision_flags": source, "collision_flags": live, "timer": 1})
            collision_direction = 1
            kind = "tick"
        else:
            (direction,) = _decimal_parts(case_id, "reverse", 2)
            initial.update({"direction": direction, "timer": 44})
            collision_direction = 1
            kind = "tick"
        records.append({
            "record": "case", "case_id": case_id, "kind": kind,
            "collision_direction": collision_direction, "initial": initial, "sample": initial.copy(),
            "due": kind == "tick" and initial["delay"] == 1,
            "recovery_calls": 0, "damage_calls": 0, "boundary_count": 0, "sfx_calls": 0, "last_sfx": -1,
        })
    return records


def _negative_selftest() -> None:
    guest = _fixture_trace()
    native = copy.deepcopy(guest)
    native[0] = {**native[0], "producer": "godot-native-npc-damage-recovery"}
    compare_traces(guest, native)
    changed_guest = copy.deepcopy(guest)
    changed_guest[1]["initial"]["timer"] = 1
    try:
        compare_traces(changed_guest, native)
    except OracleError:
        pass
    else:
        raise OracleError("mutation selftest failed: changed guest initial state was accepted")
    changed_native = copy.deepcopy(native)
    changed_native[1]["initial"]["timer"] = 1
    try:
        compare_traces(guest, changed_native)
    except OracleError:
        pass
    else:
        raise OracleError("mutation selftest failed: changed native initial state was accepted")
    metadata = {
        "record": "metadata", "schema": SCHEMA, "rom_sha1": "0" * 40, "declared_cases": EXPECTED_CASES,
        "entry_address": 1, "tick_address": 2, "tick_sample_address": 3, "npc_object_slot": 7,
    }
    try:
        _validate_record({**metadata, "unknown": 1}, "guest")
    except OracleError:
        pass
    else:
        raise OracleError("mutation selftest failed: unknown metadata field was accepted")
    try:
        _index([metadata], "guest")
    except OracleError:
        pass
    else:
        raise OracleError("missing-case selftest failed: empty corpus was accepted")


def run_live() -> int:
    _negative_selftest()
    executable = BUILD / "ffa-npc-damage-recovery-oracle"
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    godot = find_godot()
    if godot is None:
        raise OracleError("Godot 4 executable not found; set GODOT_BIN or install the platform package")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", "ffa-npc-damage-recovery-oracle"])
    run([REPO / "scripts" / "build-rom.sh"])
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run([godot, "--headless", "--path", REPO, "--script",
         "res://godot/game/npc_damage_recovery_oracle_runner.gd", "--", "--guest", GUEST, "--out", NATIVE])
    guest = load_jsonl(GUEST)
    native = load_jsonl(NATIVE)
    compare_traces(guest, native)
    mutation = copy.deepcopy(native)
    for record in mutation:
        if record["record"] == "case":
            record["sample"]["timer"] ^= 1
            break
    try:
        compare_traces(guest, mutation)
    except OracleError:
        pass
    else:
        raise OracleError("mutation selftest failed: changed sample was accepted")
    missing = native[:-1]
    try:
        compare_traces(guest, missing)
    except OracleError:
        pass
    else:
        raise OracleError("missing-case selftest failed: truncated native corpus was accepted")
    print(f"NPC damage-recovery oracle: {EXPECTED_CASES}/{EXPECTED_CASES} cases exact; mutation and missing-case checks passed")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        _negative_selftest()
        print("NPC damage-recovery comparator selftest: 1241/1241 positive; changed-state, unknown-field, and missing-case negatives passed")
        return 0
    return run_live()


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except OracleError as exc:
        raise SystemExit(f"error: {exc}") from exc
