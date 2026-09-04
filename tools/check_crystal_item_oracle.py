#!/usr/bin/env python3
"""Compare FFA's live Crystal effect with the shipping Godot effect controller."""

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
SCRATCH = REPO / "scratch" / "tests" / "crystal-item"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.crystal-item-effect/v1"
CASE_SPECS = {
    "empty": (0x32, 0, 0, True, 21),
    "partial": (0x32, 7, 23, True, 21),
    "full_extreme_subpoint": (0x32, 0x40, 0xFF, True, 21),
    "non_crystal_control": (0x33, 7, 23, False, 37),
}
CASE_IDS = set(CASE_SPECS)
COMPARABLE = (
    "item_id", "initial_charge", "initial_subpoint", "effect_ok", "will_filled",
    "final_charge", "final_subpoint", "item_record_bytes",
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


def validate_guest(cases: dict[str, dict[str, Any]]) -> None:
    for case_id, record in cases.items():
        item_id, initial_charge, initial_subpoint, positive, expected_entries = CASE_SPECS[case_id]
        if (record.get("item_id"), record.get("initial_charge"), record.get("initial_subpoint")) != (
                item_id, initial_charge, initial_subpoint):
            raise OracleError(f"guest {case_id} does not match the declared input matrix")
        record_bytes = record.get("item_record_bytes")
        if not isinstance(record_bytes, list) or len(record_bytes) != 16 or not all(
                type(value) is int and 0 <= value <= 0xFF for value in record_bytes):
            raise OracleError(f"guest {case_id} has no 16-byte decoded item-record denominator")
        if (record.get("effect_ok"), record.get("will_filled"), record.get("list_entries_scanned"),
                record.get("set_will_calls"), record.get("empty_draw_calls"),
                record.get("charge_draw_calls")) != (
                positive, positive, expected_entries, 1 if positive else 0,
                1 if positive else 0, 1 if positive else 0):
            raise OracleError(f"guest {case_id} has the wrong route/call denominator")
        expected_charge = 0x40 if positive else record["initial_charge"]
        if record.get("final_charge") != expected_charge or \
                record.get("final_subpoint") != record.get("initial_subpoint"):
            raise OracleError(f"guest {case_id} contradicts its observed Will transaction")


def validate_native(cases: dict[str, dict[str, Any]]) -> None:
    for case_id, record in cases.items():
        consumed = record.get("native_item_consumed")
        if case_id == "non_crystal_control":
            if consumed:
                raise OracleError("native negative control consumed an unsupported item")
        elif consumed is not True:
            raise OracleError(f"native {case_id} did not consume the Crystal item")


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
    executable = BUILD / "ffa-crystal-item-oracle"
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
         "res://godot/game/crystal_item_oracle_runner.gd", "--", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-crystal-item")
    validate_guest(guest)
    validate_native(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first Crystal-effect divergence: " + message)
    mutation = copy.deepcopy(native)
    mutation["partial"]["final_subpoint"] = 0
    detected, mutation_message = compare(guest, mutation)
    if detected:
        raise OracleError("mutation selftest accepted a reset Will subpoint")
    print(f"Crystal item oracle: {len(native)}/{len(CASE_IDS)} effect cases exact")
    print(f"mutation selftest: rejected reset Will subpoint ({mutation_message})")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [{"record": "metadata", "schema": SCHEMA,
                                      "producer": producer, "declared_cases": len(CASE_IDS)}]
    for case_id, (item_id, charge, subpoint, positive, lookups) in CASE_SPECS.items():
        records.append({
            "record": "case", "case_id": case_id, "item_id": item_id,
            "initial_charge": charge, "initial_subpoint": subpoint,
            "effect_ok": positive, "will_filled": positive,
            "final_charge": 0x40 if positive else charge, "final_subpoint": subpoint,
            "list_entries_scanned": lookups, "set_will_calls": 1 if positive else 0,
            "empty_draw_calls": 1 if positive else 0,
            "charge_draw_calls": 1 if positive else 0,
            "item_record_bytes": list(range(16)),
            "native_item_consumed": positive,
        })
    return records


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-crystal-item"), "godot-native-crystal-item")
    validate_guest(guest)
    validate_native(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal Crystal fixture was rejected: " + message)
    native["partial"]["final_charge"] = 0x3F
    detected, message = compare(guest, native)
    if detected or "final_charge" not in message:
        raise OracleError("changed Crystal charge was not identified")
    truncated = fixture("sameboy-byte-identical-guest")[:-1]
    try:
        index(truncated, "sameboy-byte-identical-guest")
    except OracleError:
        pass
    else:
        raise OracleError("3/4 case denominator was accepted")
    print("Crystal item oracle selftest: exact matrix accepted; changed charge and 3/4 cases rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"Crystal item oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
