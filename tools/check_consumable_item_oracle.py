#!/usr/bin/env python3
"""Compare live FFA consumable effects with the shipping Godot effect controller."""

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
SCRATCH = REPO / "scratch" / "tests" / "consumable-item"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.consumable-item-effect/v1"
CASE_SPECS: dict[str, dict[str, Any]] = {
    "crystal_empty": {"kind": "crystal", "item": 0x32, "charge": 0, "subpoint": 0, "scans": 21},
    "crystal_partial": {"kind": "crystal", "item": 0x32, "charge": 7, "subpoint": 23, "scans": 21},
    "crystal_full_extreme_subpoint": {
        "kind": "crystal", "item": 0x32, "charge": 0x40, "subpoint": 0xFF, "scans": 21,
    },
    "unsupported_control": {
        "kind": "unsupported", "item": 0x33, "charge": 7, "subpoint": 23, "scans": 37,
    },
    "nectar_power": {
        "kind": "stat_buff", "item": 0x34, "charge": 0, "stats": [2, 2, 2, 2],
        "scans": 16, "replacement": 0x35,
    },
    "stamina_cap": {
        "kind": "stat_buff", "item": 0x35, "charge": 0x40, "stats": [90, 2, 3, 4],
        "scans": 17, "replacement": 0x36,
    },
    "wisdom": {
        "kind": "stat_buff", "item": 0x36, "charge": 7, "stats": [5, 6, 7, 8],
        "scans": 18, "replacement": 0x37,
    },
    "will_cap": {
        "kind": "stat_buff", "item": 0x37, "charge": 1, "stats": [1, 2, 3, 90],
        "scans": 19, "replacement": 0x34,
    },
}
CASE_IDS = set(CASE_SPECS)
COMMON_COMPARABLE = ("effect_kind", "item_id", "effect_ok", "item_record_bytes")
WILL_COMPARABLE = (
    "initial_charge", "initial_subpoint", "will_filled", "final_charge", "final_subpoint",
)
BUFF_COMPARABLE = (
    "initial_charge", "initial_stats", "buff_applied", "boosted_stats", "remaining_ticks",
    "timer_active", "saved_stats", "replacement_item_id", "replacement_buff_applied",
    "replacement_state_unchanged", "cleared_stats", "cleared_timer_active",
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
        raise OracleError(f"{producer} needs exactly one {SCHEMA} metadata record")
    if metadata[0].get("declared_cases") != len(CASE_IDS):
        raise OracleError(f"{producer} declares {metadata[0].get('declared_cases')}/{len(CASE_IDS)} cases")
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
    if set(cases) != CASE_IDS:
        raise OracleError(
            f"{producer} case matrix is {len(cases)}/{len(CASE_IDS)}; "
            f"missing={sorted(CASE_IDS - cases.keys())} extra={sorted(cases.keys() - CASE_IDS)}"
        )
    return cases


def require_item_record(case_id: str, record: dict[str, Any]) -> list[int]:
    record_bytes = record.get("item_record_bytes")
    if not isinstance(record_bytes, list) or len(record_bytes) != 16 or not all(
            type(value) is int and 0 <= value <= 0xFF for value in record_bytes):
        raise OracleError(f"{case_id} has no 16-byte decoded item-record denominator")
    return record_bytes


def validate_matrix(case_id: str, record: dict[str, Any], spec: dict[str, Any]) -> None:
    if record.get("effect_kind") != spec["kind"] or record.get("item_id") != spec["item"] or \
            record.get("initial_charge") != spec["charge"]:
        raise OracleError(f"{case_id} does not match the declared input matrix")
    if spec["kind"] == "stat_buff":
        if record.get("initial_stats") != spec["stats"] or \
                record.get("replacement_item_id") != spec["replacement"]:
            raise OracleError(f"{case_id} does not match the declared buff-state matrix")
    elif record.get("initial_subpoint") != spec["subpoint"]:
        raise OracleError(f"{case_id} does not match the declared Will-state matrix")


def expected_buffed_stats(stats: list[int], record_bytes: list[int]) -> list[int]:
    bonuses = [record_bytes[0x0B] >> 4, record_bytes[0x0B] & 0x0F,
               record_bytes[0x0C] >> 4, record_bytes[0x0C] & 0x0F]
    return [min(value + bonus, 0x63) for value, bonus in zip(stats, bonuses, strict=True)]


def validate_guest(cases: dict[str, dict[str, Any]]) -> None:
    for case_id, record in cases.items():
        spec = CASE_SPECS[case_id]
        validate_matrix(case_id, record, spec)
        record_bytes = require_item_record(case_id, record)
        if spec["kind"] != "stat_buff":
            positive = spec["kind"] == "crystal"
            expected_charge = 0x40 if positive else spec["charge"]
            if (record.get("effect_ok"), record.get("will_filled"), record.get("final_charge"),
                    record.get("final_subpoint"), record.get("list_entries_scanned"),
                    record.get("set_will_calls"), record.get("empty_draw_calls"),
                    record.get("charge_draw_calls")) != (
                    positive, positive, expected_charge, spec["subpoint"], spec["scans"],
                    1 if positive else 0, 1 if positive else 0, 1 if positive else 0):
                raise OracleError(f"guest {case_id} contradicts its observed Will route")
            continue

        expected_ticks = 0x258 + spec["charge"] * 10
        expected_stats = expected_buffed_stats(spec["stats"], record_bytes)
        expected_timer = [0x83, expected_ticks & 0xFF, expected_ticks >> 8,
                          expected_ticks & 0xFF, expected_ticks >> 8]
        if (record.get("effect_ok"), record.get("buff_applied"), record.get("boosted_stats"),
                record.get("remaining_ticks"), record.get("timer_active"), record.get("saved_stats"),
                record.get("replacement_buff_applied"), record.get("replacement_state_unchanged"),
                record.get("cleared_stats"), record.get("cleared_timer_active")) != (
                True, True, expected_stats, expected_ticks, True, spec["stats"], False, True,
                spec["stats"], False):
            raise OracleError(f"guest {case_id} contradicts its buff/restore transaction")
        if (record.get("list_entries_scanned"), record.get("timer_new_calls"),
                record.get("timer_start_calls"), record.get("timer_free_calls"),
                record.get("guest_save_bytes_written"),
                record.get("guest_backup_stats"), record.get("guest_timer_id"),
                record.get("guest_timer_bytes")) != (
                spec["scans"], 1, 1, 1, 123, spec["stats"], 0, expected_timer):
            raise OracleError(f"guest {case_id} has the wrong timer/call denominator")


def validate_native(cases: dict[str, dict[str, Any]]) -> None:
    for case_id, record in cases.items():
        spec = CASE_SPECS[case_id]
        validate_matrix(case_id, record, spec)
        require_item_record(case_id, record)
        consumed = record.get("native_item_consumed")
        if spec["kind"] == "unsupported":
            if consumed:
                raise OracleError("native negative control consumed an unsupported item")
        elif consumed is not True:
            raise OracleError(f"native {case_id} did not consume its supported item")
        if spec["kind"] == "stat_buff" and record.get("native_replacement_consumed") is not True:
            raise OracleError(f"native {case_id} did not preserve source-ordered replacement consumption")


def compare(guest: dict[str, dict[str, Any]], native: dict[str, dict[str, Any]]) -> tuple[bool, str]:
    for case_id in sorted(guest):
        keys = COMMON_COMPARABLE + (BUFF_COMPARABLE if CASE_SPECS[case_id]["kind"] == "stat_buff"
                                    else WILL_COMPARABLE)
        for key in keys:
            expected = guest[case_id].get(key)
            actual = native[case_id].get(key)
            if type(expected) is not type(actual) or expected != actual:
                return False, f"{case_id}.{key}: guest={expected!r} native={actual!r}"
    return True, ""


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / "ffa-consumable-item-oracle"
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    godot = find_godot()
    if godot is None:
        raise OracleError("Godot 4 executable not found; set GODOT_BIN or install the platform package")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", executable.name])
    run([REPO / "scripts" / "build-rom.sh"])
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run([godot, "--headless", "--path", REPO, "--script",
         "res://godot/game/consumable_item_oracle_runner.gd", "--", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-consumable-item")
    validate_guest(guest)
    validate_native(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first consumable-effect divergence: " + message)
    crystal_mutation = copy.deepcopy(native)
    crystal_mutation["crystal_partial"]["final_subpoint"] = 0
    detected, crystal_mutation_message = compare(guest, crystal_mutation)
    if detected:
        raise OracleError("mutation selftest accepted a reset Crystal subpoint")
    buff_mutation = copy.deepcopy(native)
    buff_mutation["wisdom"]["remaining_ticks"] -= 1
    detected, buff_mutation_message = compare(guest, buff_mutation)
    if detected:
        raise OracleError("mutation selftest accepted a shortened buff timer")
    print(f"Consumable item oracle: {len(native)}/{len(CASE_IDS)} effect cases exact")
    print("mutation selftest: rejected reset Crystal subpoint "
          f"({crystal_mutation_message}) and shortened buff timer ({buff_mutation_message})")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [{"record": "metadata", "schema": SCHEMA,
                                      "producer": producer, "declared_cases": len(CASE_IDS)}]
    for case_id, spec in CASE_SPECS.items():
        record_bytes = list(range(16))
        if spec["kind"] == "stat_buff":
            record_bytes[0x0B] = {0x34: 0x0F, 0x35: 0xF0, 0x36: 0, 0x37: 0}[spec["item"]]
            record_bytes[0x0C] = {0x34: 0, 0x35: 0, 0x36: 0xF0, 0x37: 0x0F}[spec["item"]]
            ticks = 0x258 + spec["charge"] * 10
            record = {
                "record": "case", "case_id": case_id, "effect_kind": "stat_buff",
                "item_id": spec["item"], "initial_charge": spec["charge"],
                "initial_stats": spec["stats"], "effect_ok": True, "buff_applied": True,
                "boosted_stats": expected_buffed_stats(spec["stats"], record_bytes),
                "remaining_ticks": ticks, "timer_active": True, "saved_stats": spec["stats"],
                "replacement_item_id": spec["replacement"], "replacement_buff_applied": False,
                "replacement_state_unchanged": True, "cleared_stats": spec["stats"],
                "cleared_timer_active": False, "list_entries_scanned": spec["scans"],
                "timer_new_calls": 1, "timer_start_calls": 1, "timer_free_calls": 1,
                "guest_save_bytes_written": 123,
                "guest_backup_stats": spec["stats"], "guest_timer_id": 0,
                "guest_timer_bytes": [0x83, ticks & 0xFF, ticks >> 8, ticks & 0xFF, ticks >> 8],
                "item_record_bytes": record_bytes, "native_item_consumed": True,
                "native_replacement_consumed": True,
            }
        else:
            positive = spec["kind"] == "crystal"
            record = {
                "record": "case", "case_id": case_id, "effect_kind": spec["kind"],
                "item_id": spec["item"], "initial_charge": spec["charge"],
                "initial_subpoint": spec["subpoint"], "effect_ok": positive,
                "will_filled": positive, "final_charge": 0x40 if positive else spec["charge"],
                "final_subpoint": spec["subpoint"], "list_entries_scanned": spec["scans"],
                "set_will_calls": 1 if positive else 0, "empty_draw_calls": 1 if positive else 0,
                "charge_draw_calls": 1 if positive else 0, "item_record_bytes": record_bytes,
                "native_item_consumed": positive,
            }
        records.append(record)
    return records


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-consumable-item"), "godot-native-consumable-item")
    validate_guest(guest)
    validate_native(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal consumable fixture was rejected: " + message)
    crystal_mutation = copy.deepcopy(native)
    crystal_mutation["crystal_partial"]["final_charge"] = 0x3F
    detected, message = compare(guest, crystal_mutation)
    if detected or "final_charge" not in message:
        raise OracleError("changed Crystal charge was not identified")
    buff_mutation = copy.deepcopy(native)
    buff_mutation["wisdom"]["boosted_stats"][2] -= 1
    detected, message = compare(guest, buff_mutation)
    if detected or "boosted_stats" not in message:
        raise OracleError("changed buff stat was not identified")
    truncated = fixture("sameboy-byte-identical-guest")[:-1]
    try:
        index(truncated, "sameboy-byte-identical-guest")
    except OracleError:
        pass
    else:
        raise OracleError("7/8 case denominator was accepted")
    print("Consumable item oracle selftest: exact matrix accepted; changed Crystal charge, buff stat, "
          "and 7/8 cases rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"Consumable item oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
