#!/usr/bin/env python3
"""Compare live FFA Mute/Sleep behavior with the shipping Godot status owners."""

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
SCRATCH = REPO / "scratch" / "tests" / "npc-status-effect"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.npc-status-effect/v1"
ACTIONS = [1, 2, 3, 4, 0xFF]
IMMUNITIES = [0x10, 0xFF, 0x10, 0xFF, 0x10, 0xFF, 0x10, 0xFF]
CASE_SPECS: dict[str, dict[str, Any]] = {
    "mute_spell_empty_will": {
        "source": "spell", "kind": "mute", "id": 0x03, "mask": 0x40, "will": 0, "lookups": 26,
    },
    "mute_item_full_will": {
        "source": "item", "kind": "mute", "id": 0x13, "mask": 0x40, "will": 0x40, "lookups": 27,
    },
    "sleep_spell_partial_will": {
        "source": "spell", "kind": "sleep", "id": 0x04, "mask": 0x80, "will": 7, "lookups": 23,
    },
    "sleep_item_low_will": {
        "source": "item", "kind": "sleep", "id": 0x14, "mask": 0x80, "will": 1, "lookups": 24,
    },
}
CASE_IDS = set(CASE_SPECS)
COMPARABLE = (
    "source_kind", "effect_kind", "unified_id", "status_mask", "element_mask",
    "initial_will", "initial_subpoint", "initial_mana", "mana_cost", "duration", "affected",
    "final_will", "final_subpoint", "final_mana", "target_immunities", "target_statuses", "actions",
    "vulnerable_suppressed", "immune_suppressed", "recast_will", "recast_duration",
    "recast_target_statuses", "expired_timer_active", "expired_action_suppressed",
    "expired_target_statuses", "source_record_bytes",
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
        case_id = record.get("case_id")
        if record["record"] != "case" or not isinstance(case_id, str):
            raise OracleError(f"{producer} trace contains an unknown or malformed record")
        if case_id in cases:
            raise OracleError(f"{producer} duplicates case {case_id}")
        cases[case_id] = record
    if set(cases) != CASE_IDS:
        raise OracleError(
            f"{producer} case matrix is {len(cases)}/{len(CASE_IDS)}; "
            f"missing={sorted(CASE_IDS - cases.keys())} extra={sorted(cases.keys() - CASE_IDS)}"
        )
    return cases


def expected_statuses(mask: int) -> list[int]:
    return [0x20 | (mask if slot % 2 == 0 else 0) for slot in range(8)]


def expected_suppression(kind: str) -> list[bool]:
    return [False, True, False, False, False] if kind == "mute" else [False, False, False, True, True]


def validate_common(case_id: str, record: dict[str, Any], spec: dict[str, Any]) -> None:
    mana_cost = 1 if spec["source"] == "spell" else 0
    duration = 0x80 + 16 * spec["will"]
    statuses = expected_statuses(spec["mask"])
    if (
        record.get("source_kind"), record.get("effect_kind"), record.get("unified_id"),
        record.get("status_mask"), record.get("element_mask"), record.get("initial_will"),
        record.get("initial_subpoint"), record.get("initial_mana"), record.get("mana_cost"),
    ) != (spec["source"], spec["kind"], spec["id"], spec["mask"], 0x80, spec["will"], 23, 5, mana_cost):
        raise OracleError(f"{case_id} does not match its declared source/input matrix")
    if (
        record.get("duration"), record.get("affected"), record.get("final_will"),
        record.get("final_subpoint"), record.get("final_mana"), record.get("target_immunities"),
        record.get("target_statuses"), record.get("actions"), record.get("vulnerable_suppressed"),
        record.get("immune_suppressed"), record.get("recast_will"), record.get("recast_duration"),
        record.get("recast_target_statuses"), record.get("expired_timer_active"),
        record.get("expired_action_suppressed"), record.get("expired_target_statuses"),
    ) != (
        duration, 4, 0, 23, 5 - 2 * mana_cost, IMMUNITIES, statuses, ACTIONS,
        expected_suppression(spec["kind"]), [False] * len(ACTIONS), 2, 0xA0, statuses,
        False, False, statuses,
    ):
        raise OracleError(f"{case_id} contradicts its status, action-gate, recast, or expiry transaction")
    record_bytes = record.get("source_record_bytes")
    if not isinstance(record_bytes, list) or len(record_bytes) != 16 or not all(
            type(value) is int and 0 <= value <= 0xFF for value in record_bytes):
        raise OracleError(f"{case_id} has no 16-byte source-record denominator")
    if record_bytes[0x0B] != 0x80:
        raise OracleError(f"{case_id} source record does not carry the observed status element/duration base")
    for key in ("vulnerable_suppressed", "immune_suppressed"):
        values = record.get(key)
        if not isinstance(values, list) or not all(type(value) is bool for value in values):
            raise OracleError(f"{case_id}.{key} must contain JSON booleans")


def validate_guest(cases: dict[str, dict[str, Any]]) -> None:
    for case_id, record in cases.items():
        spec = CASE_SPECS[case_id]
        validate_common(case_id, record, spec)
        if (
            record.get("item_lookups"), record.get("guest_timer_id"), record.get("guest_timer_new_calls"),
            record.get("guest_timer_start_calls"), record.get("guest_timer_free_calls"),
            record.get("guest_status_inflict_calls"), record.get("guest_vulnerability_slots_scanned"),
            record.get("guest_action_gate_calls"),
        ) != (spec["lookups"] * 2, 1, 2, 2, 2, 2, 16, 11):
            raise OracleError(f"guest {case_id} has an incomplete list/timer/slot/action denominator")


def validate_native(cases: dict[str, dict[str, Any]]) -> None:
    for case_id, record in cases.items():
        spec = CASE_SPECS[case_id]
        validate_common(case_id, record, spec)
        expected_consumed = spec["source"] == "item"
        if record.get("native_first_item_consumed") is not expected_consumed or \
                record.get("native_recast_item_consumed") is not expected_consumed:
            raise OracleError(f"native {case_id} has the wrong item-consumption boundary")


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
    executable = BUILD / "ffa-npc-status-effect-oracle"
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
         "res://godot/game/npc_status_effect_oracle_runner.gd", "--", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-npc-status")
    validate_guest(guest)
    validate_native(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first NPC status-effect divergence: " + message)
    mutation = copy.deepcopy(native)
    mutation["sleep_item_low_will"]["vulnerable_suppressed"][4] = False
    detected, mutation_message = compare(guest, mutation)
    if detected:
        raise OracleError("mutation selftest accepted unsuppressed Sleep action $ff")
    print(f"NPC status-effect oracle: {len(native)}/{len(CASE_IDS)} effect cases exact")
    print(f"mutation selftest: rejected unsuppressed Sleep action $ff ({mutation_message})")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [
        {"record": "metadata", "schema": SCHEMA, "producer": producer, "declared_cases": len(CASE_IDS)}
    ]
    for case_id, spec in CASE_SPECS.items():
        mana_cost = 1 if spec["source"] == "spell" else 0
        statuses = expected_statuses(spec["mask"])
        record = {
            "record": "case", "case_id": case_id, "source_kind": spec["source"],
            "effect_kind": spec["kind"], "unified_id": spec["id"], "status_mask": spec["mask"],
            "element_mask": 0x80, "initial_will": spec["will"], "initial_subpoint": 23,
            "initial_mana": 5, "mana_cost": mana_cost, "duration": 0x80 + 16 * spec["will"],
            "affected": 4, "final_will": 0, "final_subpoint": 23,
            "final_mana": 5 - 2 * mana_cost, "target_immunities": IMMUNITIES,
            "target_statuses": statuses, "actions": ACTIONS,
            "vulnerable_suppressed": expected_suppression(spec["kind"]),
            "immune_suppressed": [False] * len(ACTIONS), "recast_will": 2, "recast_duration": 0xA0,
            "recast_target_statuses": statuses, "expired_timer_active": False,
            "expired_action_suppressed": False, "expired_target_statuses": statuses,
            "source_record_bytes": [0] * 11 + [0x80] + [0] * 4,
            "native_first_item_consumed": spec["source"] == "item",
            "native_recast_item_consumed": spec["source"] == "item",
        }
        if producer == "sameboy-byte-identical-guest":
            record.update({
                "item_lookups": spec["lookups"] * 2, "guest_timer_id": 1,
                "guest_timer_new_calls": 2, "guest_timer_start_calls": 2, "guest_timer_free_calls": 2,
                "guest_status_inflict_calls": 2, "guest_vulnerability_slots_scanned": 16,
                "guest_action_gate_calls": 11,
            })
        records.append(record)
    return records


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-npc-status"), "godot-native-npc-status")
    validate_guest(guest)
    validate_native(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal NPC status fixture was rejected: " + message)
    mutation = copy.deepcopy(native)
    mutation["mute_item_full_will"]["target_statuses"][1] |= 0x40
    detected, message = compare(guest, mutation)
    if detected or "target_statuses" not in message:
        raise OracleError("immunity-filter mutation was not identified")
    incomplete = fixture("godot-native-npc-status")[:-1]
    try:
        index(incomplete, "godot-native-npc-status")
    except OracleError:
        pass
    else:
        raise OracleError("incomplete 3/4 native matrix was accepted")
    print("NPC status-effect comparator selftest: equal matrix accepted; immunity mutation and 3/4 rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    try:
        return selftest() if args.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError) as exc:
        print(f"NPC status-effect oracle FAILED: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
