#!/usr/bin/env python3
"""Compare FFA's live NPC death transaction with the shipping Godot roster."""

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
SCRATCH = REPO / "scratch" / "tests" / "npc-death-reward"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.npc-death-reward/v1"
CASE_IDS = {"drop_miss", "drop_match_slot_1", "drop_default_slot_0", "saturated_miss"}
COMPARABLE = (
    "actor_id", "collision_flags", "base_xp", "base_gold", "chest_script_index",
    "initial_state0", "initial_state1", "initial_xp", "initial_money", "spawn_types",
    "reward_random", "xp_award", "gold_award", "xp_gained", "gold_gained",
    "final_xp", "final_money", "drop_hit", "final_state0", "final_state1",
    "actor_removed", "chest_present", "chest_actor_id", "chest_object_id",
    "chest_runtime_slot", "chest_collision_flags", "chest_behavior_delay", "chest_hp",
    "chest_timer_random", "chest_hp_random", "open_script_slot", "open_script_index",
    "spawn_y", "spawn_x",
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
        random_values = record.get("reward_random")
        if not isinstance(random_values, list) or len(random_values) != 3 or not all(
                type(value) is int and 0 <= value <= 0xFF for value in random_values):
            raise OracleError(f"guest {case_id} has no three-byte reward RNG denominator")
        xp_award = record["base_xp"] + ((record["base_xp"] * random_values[0]) >> 11)
        gold_award = record["base_gold"] + ((record["base_gold"] * random_values[1]) >> 11)
        expected_xp = min(record["initial_xp"] + xp_award, 999_999)
        expected_money = min(record["initial_money"] + gold_award, 0xFFFF)
        expected_drop = (random_values[2] & 7) == 0
        if (record.get("xp_award"), record.get("gold_award"), record.get("final_xp"),
                record.get("final_money"), record.get("drop_hit")) != (
                xp_award, gold_award, expected_xp, expected_money, expected_drop):
            raise OracleError(f"guest {case_id} reward arithmetic or drop result contradicts its observed RNG")
        expected_calls = 5 if record["chest_present"] else 3
        if (record.get("random_calls"), record.get("destroy_calls"), record.get("spawn_calls")) != (
                expected_calls, 2, 1 if record["chest_present"] else 0):
            raise OracleError(
                f"guest {case_id} call denominator is random={record.get('random_calls')}, "
                f"destroy={record.get('destroy_calls')}, spawn={record.get('spawn_calls')}"
            )
        if not record.get("actor_removed"):
            raise OracleError(f"guest {case_id} retained the killed actor")
    if cases["drop_miss"]["drop_hit"] or cases["saturated_miss"]["drop_hit"]:
        raise OracleError("guest miss cases did not exercise the no-chest branch")
    if cases["saturated_miss"]["final_xp"] != 999_999 or cases["saturated_miss"]["final_money"] != 0xFFFF:
        raise OracleError("guest saturation case did not reach both progression caps")
    for case_id, actor, slot in (("drop_match_slot_1", 0x0D, 1), ("drop_default_slot_0", 0x0C, 0)):
        record = cases[case_id]
        script = record.get("open_script_bytes")
        if not record["drop_hit"] or not record["chest_present"] or \
                (record["chest_actor_id"], record["open_script_slot"]) != (actor, slot) or \
                not isinstance(script, list) or len(script) != 4 or script[0] != 2 or \
                (script[1] | script[2]) == 0 or script[3] != 0:
            raise OracleError(f"guest {case_id} did not create its selected callable chest script")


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
    executable = BUILD / "ffa-npc-death-reward-oracle"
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
         "res://godot/game/npc_death_reward_oracle_runner.gd", "--", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-death-reward")
    validate_guest(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first death-reward divergence: " + message)
    mutation = copy.deepcopy(native)
    mutation["drop_match_slot_1"]["chest_actor_id"] = 0x0C
    detected, mutation_message = compare(guest, mutation)
    if detected:
        raise OracleError("mutation selftest accepted a changed chest selection")
    print(f"NPC death reward oracle: {len(native)}/{len(CASE_IDS)} reward/drop cases exact")
    print(f"mutation selftest: rejected changed chest selection ({mutation_message})")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [{"record": "metadata", "schema": SCHEMA,
                                      "producer": producer, "declared_cases": len(CASE_IDS)}]
    for case_id in sorted(CASE_IDS):
        hit = case_id.startswith("drop_") and case_id != "drop_miss"
        saturated = case_id == "saturated_miss"
        slot = 1 if case_id == "drop_match_slot_1" else 0 if hit else -1
        base_xp, base_gold = 80, 40
        reward_random = [255, 128, 0 if hit else 7]
        xp_award = base_xp + ((base_xp * reward_random[0]) >> 11)
        gold_award = base_gold + ((base_gold * reward_random[1]) >> 11)
        initial_xp, initial_money = (999_998, 0xFFFE) if saturated else (100, 200)
        final_xp, final_money = min(initial_xp + xp_award, 999_999), min(initial_money + gold_award, 0xFFFF)
        record = {
            "record": "case", "case_id": case_id, "actor_id": 0x10, "collision_flags": 0x91,
            "base_xp": base_xp, "base_gold": base_gold, "chest_script_index": 42,
            "initial_state0": 1, "initial_state1": 2, "initial_xp": initial_xp,
            "initial_money": initial_money, "spawn_types": [0x11, 0x10, 0x12],
            "reward_random": reward_random, "xp_award": xp_award, "gold_award": gold_award,
            "xp_gained": final_xp - initial_xp, "gold_gained": final_money - initial_money,
            "final_xp": final_xp, "final_money": final_money, "drop_hit": hit,
            "random_calls": 5 if hit else 3, "destroy_calls": 2, "spawn_calls": 1 if hit else 0,
            "final_state0": 6 if hit else 4, "final_state1": 2, "actor_removed": True,
            "chest_present": hit, "chest_actor_id": 0x0C + slot if hit else -1,
            "chest_object_id": 7 if hit else -1, "chest_runtime_slot": 0 if hit else -1,
            "chest_collision_flags": 0x80 if hit else -1, "chest_behavior_delay": 1 if hit else -1,
            "chest_hp": 4 if hit else -1, "chest_timer_random": 8 if hit else -1,
            "chest_hp_random": 9 if hit else -1, "open_script_slot": slot,
            "open_script_index": 42 if hit else -1,
            "open_script_bytes": [2, 0x40, 0x00, 0] if hit else [0, 0, 0, 0],
            "spawn_y": 8 if hit else -1, "spawn_x": 8 if hit else -1,
        }
        if case_id == "drop_default_slot_0":
            record["spawn_types"] = [0x11, 0x12, 0x13]
        records.append(record)
    return records


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-death-reward"), "godot-native-death-reward")
    validate_guest(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal death-reward fixture was rejected: " + message)
    native["drop_match_slot_1"]["reward_random"][1] ^= 1
    detected, message = compare(guest, native)
    if detected or "reward_random" not in message:
        raise OracleError("changed reward RNG was not identified")
    truncated = fixture("sameboy-byte-identical-guest")[:-1]
    try:
        index(truncated, "sameboy-byte-identical-guest")
    except OracleError:
        pass
    else:
        raise OracleError("3/4 case denominator was accepted")
    print("NPC death reward oracle selftest: exact matrix accepted; changed RNG and 3/4 cases rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"NPC death reward oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
