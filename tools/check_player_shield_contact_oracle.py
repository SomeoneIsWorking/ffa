#!/usr/bin/env python3
"""Compare FFA's live player shield-contact reaction with the shipping LÖVE reaction owner."""

from __future__ import annotations

import argparse
import copy
import json
import pathlib
import shutil
import subprocess
from typing import Any


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
SCRATCH = REPO / "scratch" / "tests" / "shield-contact"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.player-shield-contact/v1"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-shield-contact"
DIRECTIONS = {"east": 1, "west": 2, "north": 4, "south": 8}
OUTCOMES = {"blocked": False, "success": True}
CASE_IDS = tuple(f"{name}.{outcome}" for name in DIRECTIONS for outcome in OUTCOMES)
PUSH_VECTORS = {1: (1, 0), 2: (-1, 0), 4: (0, -1), 8: (0, 1)}
REVERSED = {1: 2, 2: 1, 4: 8, 8: 4}
# The reaction, not the fixture: the guest's blocked cases are a stub-forced playfield block, so the
# compared fields are the transition the reaction owns. Fixture coordinates and the guest's own call
# counts are checked by validate_guest instead.
COMPARABLE = (
    "direction", "push_object", "push_direction", "push_succeeds", "player_direction",
    "npc_direction", "npc_collision", "npc_delay", "npc_damage_timer", "npc_object_speed",
    "npc_displacement",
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
    if set(cases) != set(CASE_IDS):
        raise OracleError(
            f"{producer} case matrix is {len(cases)}/{len(CASE_IDS)}; "
            f"missing={sorted(set(CASE_IDS) - cases.keys())} extra={sorted(cases.keys() - set(CASE_IDS))}"
        )
    return cases


def validate_guest(cases: dict[str, dict[str, Any]]) -> None:
    """Refuse a guest trace whose own evidence contradicts the reaction it claims to have made."""
    for case_id in sorted(cases):
        record = cases[case_id]
        direction_name, outcome = case_id.split(".")
        direction = DIRECTIONS[direction_name]
        moved = OUTCOMES[outcome]
        if record.get("direction") != direction or record.get("push_succeeds") is not moved:
            raise OracleError(f"guest {case_id} disagrees with its own case ID")
        if record.get("push_direction") != 0x80 | direction:
            raise OracleError(f"guest {case_id} pushed with ${record.get('push_direction'):02x}, "
                              f"not $80 OR the player direction ${direction:02x}")
        # The blocked case stops inside pushObject's boundary gate; the success case clears the
        # boundary and then asks the source-tile and object gates. Those counts are the denominator
        # that says which gate produced the verdict.
        calls = (record.get("push_calls"), record.get("boundary_calls"),
                 record.get("tile_collision_calls"), record.get("object_collision_calls"))
        expected = (1, 1, 0, 0) if not moved else (1, 2, 1, 1)
        if calls != expected:
            raise OracleError(f"guest {case_id} call counts push/boundary/tile/object are {calls}, "
                              f"expected {expected}")
        if record.get("npc_delay") != 1 or record.get("npc_damage_timer") != 1:
            raise OracleError(f"guest {case_id} did not set both reaction timers to 1")
        if record.get("npc_collision") != 0xB1:
            raise OracleError(f"guest {case_id} collision class is ${record.get('npc_collision'):02x}, "
                              "not the low nibble under $b0")
        if record.get("player_collision") != 0xC9 or record.get("return_a") != 0xC9:
            raise OracleError(f"guest {case_id} changed the player's collision byte or the routine's "
                              "return value")
        if record.get("npc_direction") != (0x90 | direction if moved else REVERSED[direction]):
            raise OracleError(f"guest {case_id} target direction byte is ${record.get('npc_direction'):02x}")
        if record.get("player_direction") != (direction | 0x40 if moved else direction):
            raise OracleError(f"guest {case_id} player direction byte is ${record.get('player_direction'):02x}, "
                              "so the pushed bit does not follow the push verdict")
        step_x, step_z = PUSH_VECTORS[direction]
        speed = record.get("npc_object_speed")
        if not isinstance(speed, int) or speed <= 0:
            raise OracleError(f"guest {case_id} has no positive target object speed")
        expected_step = (step_x * speed, step_z * speed) if moved else (0, 0)
        observed = (record["npc_x"] - record["initial_npc_x"], record["npc_y"] - record["initial_npc_y"])
        if observed != expected_step:
            raise OracleError(f"guest {case_id} displaced the target by {observed}, expected {expected_step} "
                              f"at object speed {speed}")


def compare(guest: dict[str, dict[str, Any]], native: dict[str, dict[str, Any]]) -> tuple[bool, str]:
    for case_id in sorted(guest):
        for key in COMPARABLE:
            expected = guest[case_id].get(key)
            actual = native[case_id].get(key)
            if key == "npc_displacement":
                expected = abs(guest[case_id]["npc_x"] - guest[case_id]["initial_npc_x"]) \
                    + abs(guest[case_id]["npc_y"] - guest[case_id]["initial_npc_y"])
            if type(expected) is not type(actual) or expected != actual:
                return False, f"{case_id}.{key}: guest={expected!r} native={actual!r}"
    return True, ""


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / "ffa-player-shield-contact-oracle"
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    lua = shutil.which("luajit") or shutil.which("lua")
    if lua is None:
        raise OracleError("luajit or lua executable not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", executable.name])
    run([REPO / "scripts" / "build-rom.sh"])
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run([lua, "love/oracle/player_shield_contact.lua", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), GUEST_PRODUCER)
    native = index(load_jsonl(NATIVE), NATIVE_PRODUCER)
    validate_guest(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first shield-contact divergence: " + message)
    mutation = copy.deepcopy(native)
    mutation["east.success"]["npc_direction"] = 0x11
    mutation_accepted, mutation_message = compare(guest, mutation)
    if mutation_accepted:
        raise OracleError("mutation selftest accepted a changed target direction byte")
    print(f"Player shield contact oracle: {len(native)}/{len(CASE_IDS)} direction/outcome cases exact")
    print(f"mutation selftest: rejected a changed target direction byte ({mutation_message})")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    """The eight cases both legs must agree on, used by --selftest without a build or a ROM."""
    records: list[dict[str, Any]] = [{"record": "metadata", "schema": SCHEMA,
                                      "producer": producer, "declared_cases": len(CASE_IDS)}]
    for direction_name, outcome_name in ((name, result) for name in DIRECTIONS for result in OUTCOMES):
        direction = DIRECTIONS[direction_name]
        moved = OUTCOMES[outcome_name]
        step_x, step_z = PUSH_VECTORS[direction]
        speed = 6
        initial_x, initial_y = 64 + step_x * 8, 64 + step_z * 8
        record = {
            "record": "case", "case_id": f"{direction_name}.{outcome_name}", "direction": direction,
            "push_succeeds": moved, "push_calls": 1,
            "boundary_calls": 2 if moved else 1, "tile_collision_calls": 1 if moved else 0,
            "object_collision_calls": 1 if moved else 0, "push_object": 7,
            "push_direction": 0x80 | direction,
            "player_direction": direction | 0x40 if moved else direction, "player_collision": 0xC9,
            "npc_direction": 0x90 | direction if moved else REVERSED[direction], "npc_collision": 0xB1,
            "initial_npc_y": initial_y, "initial_npc_x": initial_x,
            "npc_y": initial_y + (step_z * speed if moved else 0),
            "npc_x": initial_x + (step_x * speed if moved else 0),
            "npc_delay": 1, "npc_damage_timer": 1, "npc_object_speed": speed, "return_a": 0xC9,
        }
        if producer == NATIVE_PRODUCER:
            record["push_movement"] = "forward" if moved else "playfield_boundary"
            record["npc_displacement"] = speed if moved else 0
            record["npc_source_x"] = record["npc_x"]
            record["npc_source_y"] = record["npc_y"]
            record["player_source_x"] = 64
            record["player_source_y"] = 64
            record["positions_scanned"] = 2961
        records.append(record)
    return records


def selftest() -> int:
    guest = index(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
    native = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
    validate_guest(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal shield-contact fixture was rejected: " + message)
    native["south.success"]["npc_displacement"] = 2
    exact, message = compare(guest, native)
    if exact or "npc_displacement" not in message:
        raise OracleError("a changed displacement was not identified")
    for mutation in ("player_direction", "npc_collision", "npc_delay", "npc_damage_timer", "push_direction"):
        mutated = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
        mutated["west.blocked"][mutation] = 0x00
        if mutation == "npc_collision":
            mutated["west.blocked"][mutation] = 0xB0
        exact, _ = compare(guest, mutated)
        if exact:
            raise OracleError(f"a changed {mutation} was accepted")
    broken = copy.deepcopy(guest)
    broken["north.blocked"]["boundary_calls"] = 2
    try:
        validate_guest(broken)
    except OracleError:
        pass
    else:
        raise OracleError("a guest case with the wrong gate denominator was accepted")
    truncated = fixture(GUEST_PRODUCER)[:-1]
    try:
        index(truncated, GUEST_PRODUCER)
    except OracleError:
        pass
    else:
        raise OracleError("7/8 case denominator was accepted")
    print("Player shield contact oracle selftest: exact matrix accepted; changed reaction fields, a wrong "
          "gate denominator and 7/8 cases rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, IndexError, TypeError, ValueError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"Player shield contact oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
