#!/usr/bin/env python3
"""Compare the byte-identical guest npcRunBehavior with the shipping LÖVE NPC actor.

The guest leg is the built C++ producer (src/app/npc_action_oracle_main.cpp), which forces every
public action/direction/collision class against an isolated NPC and object record. The native leg
is love/oracle/npc_action.lua, composed only of shipping owners under love/game. Every compared
field is a guest runtime byte; this tool refuses a missing or incomplete corpus and exits nonzero
on the first disagreement.
"""

from __future__ import annotations

import argparse
import copy
import json
import pathlib
import re
import shutil
import subprocess
from typing import Any


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
EXECUTABLE = BUILD / "ffa-npc-action-oracle"
SCRATCH = REPO / "scratch" / "tests" / "npc-action-oracle"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.npc-action-oracle/v1"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-actor"
EXPECTED_ACTIONS = (0x04, 0x05, 0x0E, 0x0F, *range(0x20, 0x40), *range(0x44, 0x60), *range(0x64, 0x80),
                    *range(0x90, 0xA0), *range(0xB0, 0xC0), *range(0xC4, 0xE0))
EXPECTED_DIRECTIONS = {1: "east", 2: "west", 4: "north", 8: "south", 5: "northeast",
                       6: "northwest", 9: "southeast", 10: "southwest"}
# Every guest behaviour tick: the collision checks it made, whether its preflight was live, and the
# complete guest state either side of the tick.
COMPARED_FIELDS = ("collision_calls", "preflight_present", "before", "after")
STATE_FIELDS = ("action", "phase", "behavior_delay", "movement_speed", "pending_pose_selector",
                "runtime_06", "action_counter", "direction", "collision_flags", "source_x",
                "source_y", "coordinate_high_bits_toggled")


class OracleError(RuntimeError):
    pass


def directions_for(action: int) -> tuple[int, ...]:
    if action == 0x71:  # facing north it rises further than one room is tall
        return (1, 2, 8)
    return tuple(EXPECTED_DIRECTIONS) if action in (0x04, 0x05) else (1, 2, 4, 8)


EXPECTED_CASES = sum(len(directions_for(action)) * 2 for action in EXPECTED_ACTIONS)


def case_id_for(action: int, direction: int, collision: str) -> str:
    return f"{action:02x}.{EXPECTED_DIRECTIONS[direction]}.{collision}"


def expected_matrix() -> set[tuple[int, int, str]]:
    return {
        (action, direction, collision)
        for action in EXPECTED_ACTIONS
        for direction in directions_for(action)
        for collision in ("allowed", "blocked")
    }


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


def byte(value: Any) -> bool:
    return type(value) is int and 0 <= value <= 0xFF


def validate_metadata(records: list[dict[str, Any]], producer: str) -> None:
    metadata = [record for record in records if record["record"] == "metadata"]
    if len(metadata) != 1:
        raise OracleError(f"{producer} trace has {len(metadata)} metadata records; exactly one is required")
    record = metadata[0]
    if record.get("schema") != SCHEMA or record.get("producer") != producer:
        raise OracleError(f"{producer} metadata declares schema={record.get('schema')!r} "
                          f"producer={record.get('producer')!r}")
    if record.get("declared_cases") != EXPECTED_CASES:
        raise OracleError(f"{producer} metadata declares {record.get('declared_cases')}/{EXPECTED_CASES} cases")
    if producer == GUEST_PRODUCER:
        sha1 = record.get("rom_sha1")
        if not isinstance(sha1, str) or re.fullmatch(r"[0-9a-f]{40}", sha1) is None:
            raise OracleError("guest metadata carries no base-ROM SHA-1, so the trace has no image identity")
        if not isinstance(record.get("object_speed_source"), str) or not record["object_speed_source"]:
            raise OracleError("guest metadata does not name the object-speed source")
        if not isinstance(record.get("spawn_probe_boundary"), str) or not record["spawn_probe_boundary"]:
            raise OracleError("guest metadata does not state the spawn-probe boundary")


def validate_state(label: str, state: Any) -> None:
    if not isinstance(state, dict):
        raise OracleError(f"{label} state is not a JSON object")
    for field in STATE_FIELDS:
        if field not in state:
            raise OracleError(f"{label} state is missing the compared field {field!r}")
        if field == "coordinate_high_bits_toggled":
            if type(state[field]) is not bool:
                raise OracleError(f"{label} coordinate_high_bits_toggled is not a boolean")
        elif not byte(state[field]):
            raise OracleError(f"{label} {field} is not an unsigned byte: {state[field]!r}")
    if "object_direction" in state and not byte(state["object_direction"]):
        raise OracleError(f"{label} object_direction is not an unsigned byte")


def index(records: list[dict[str, Any]], producer: str) -> tuple[dict[str, dict[str, Any]],
                                                                   dict[tuple[str, int], dict[str, Any]]]:
    validate_metadata(records, producer)
    cases: dict[str, dict[str, Any]] = {}
    ticks: dict[tuple[str, int], dict[str, Any]] = {}
    for record in records:
        kind = record["record"]
        if kind == "metadata":
            continue
        if kind == "case":
            case_id = record.get("case_id")
            if producer == NATIVE_PRODUCER:
                raise OracleError("native leg must not restate the guest case matrix")
            if not isinstance(case_id, str) or case_id in cases:
                raise OracleError(f"{producer} trace has a missing or duplicate case ID")
            cases[case_id] = record
            continue
        if kind != "tick":
            raise OracleError(f"{producer} trace has unknown record type {kind!r}")
        case_id = record.get("case_id")
        tick = record.get("tick")
        if not isinstance(case_id, str) or type(tick) is not int or tick < 0:
            raise OracleError(f"{producer} tick record needs a string case ID and non-negative integer tick")
        key = (case_id, tick)
        if key in ticks:
            raise OracleError(f"{producer} trace duplicates tick {key}")
        if not isinstance(record.get("collision_calls"), int) or record["collision_calls"] < 0:
            raise OracleError(f"{producer} {case_id} tick {tick} has no collision-call denominator")
        if type(record.get("preflight_present")) is not bool:
            raise OracleError(f"{producer} {case_id} tick {tick} has no boolean preflight_present")
        validate_state(f"{producer} {case_id} tick {tick} before", record.get("before"))
        validate_state(f"{producer} {case_id} tick {tick} after", record.get("after"))
        ticks[key] = record
    return cases, ticks


def validate_cases(cases: dict[str, dict[str, Any]]) -> None:
    expected = expected_matrix()
    actual = {(record.get("action"), record.get("direction"), record.get("collision"))
              for record in cases.values()}
    if actual != expected or len(cases) != EXPECTED_CASES:
        missing = sorted(expected - actual)
        extra = sorted(actual - expected, key=str)
        raise OracleError(f"guest case matrix is {len(cases)}/{EXPECTED_CASES}; "
                          f"missing={missing[:4]} extra={extra[:4]}")
    for case_id, record in cases.items():
        expected_id = case_id_for(record["action"], record["direction"], record["collision"])
        if case_id != expected_id:
            raise OracleError(f"guest case ID {case_id!r} disagrees with its semantic fields; "
                              f"expected {expected_id!r}")
        for field in ("npc_type", "collision_flags", "movement_speed", "object_speed",
                      "default_movement_speed", "source_x", "source_y"):
            if not byte(record.get(field)):
                raise OracleError(f"guest {case_id} has no {field} byte")
        if record["source_x"] >= 160 or record["source_y"] >= 128:
            raise OracleError(f"guest {case_id} starts outside the 160x128 authored room")
        if record["collision"] not in ("allowed", "blocked"):
            raise OracleError(f"guest {case_id} has an unknown collision class {record['collision']!r}")
        pose_bytes = record.get("pose_selector_bytes")
        if not isinstance(pose_bytes, list) or len(pose_bytes) != 6 or not all(
                byte(value) for value in pose_bytes):
            raise OracleError(f"guest {case_id} carries no six-byte NPC_DATA pose selector row")
        initial = record.get("initial")
        validate_state(f"guest {case_id} initial", initial)
        if initial.get("action") != record["action"] or initial.get("behavior_delay") != 1:
            raise OracleError(f"guest {case_id} initial state contradicts the forced action/delay record")


def validate_ticks(cases: dict[str, dict[str, Any]], ticks: dict[tuple[str, int], dict[str, Any]],
                   producer: str) -> None:
    unknown = sorted({case_id for case_id, _ in ticks} - cases.keys())
    if unknown:
        raise OracleError(f"{producer} trace has ticks for unknown cases {unknown[:4]}")
    for case_id, case in cases.items():
        indices = sorted(tick for candidate, tick in ticks if candidate == case_id)
        if not indices:
            raise OracleError(f"{producer} case {case_id} has zero ticks; VERIFIED NOTHING")
        if indices != list(range(len(indices))):
            raise OracleError(f"{producer} case {case_id} tick indices are not contiguous from zero")
        first = ticks[(case_id, 0)]["before"]
        initial = case["initial"]
        if producer == GUEST_PRODUCER and any(
                first.get(field) != initial.get(field) for field in STATE_FIELDS if field in initial):
            raise OracleError(f"guest {case_id} tick 0 does not start from its own recorded initial state")
        final = ticks[(case_id, indices[-1])]["after"]
        if final.get("action") != 0:
            raise OracleError(f"{producer} case {case_id} ended on action "
                              f"{final.get('action')!r} instead of the guest's completion")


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


def compare_ticks(guest: dict[tuple[str, int], dict[str, Any]],
                  native: dict[tuple[str, int], dict[str, Any]]) -> tuple[bool, str]:
    guest_keys = sorted(guest)
    native_keys = sorted(native)
    if guest_keys != native_keys:
        missing = sorted(set(guest_keys) - set(native_keys))
        extra = sorted(set(native_keys) - set(guest_keys))
        return False, f"tick set differs: native missing {missing[:2]}, extra {extra[:2]}"
    for key in guest_keys:
        expected = {field: guest[key].get(field) for field in COMPARED_FIELDS}
        actual = {field: native[key].get(field) for field in COMPARED_FIELDS}
        difference = first_difference(expected, actual)
        if difference:
            path, expected_value, actual_value = difference
            return False, f"{key[0]} tick {key[1]} {path}: guest={expected_value!r} native={actual_value!r}"
    return True, ""


def diverging_ticks(guest: dict[tuple[str, int], dict[str, Any]],
                     native: dict[tuple[str, int], dict[str, Any]]) -> dict[tuple[str, int], tuple[str, Any, Any]]:
    result: dict[tuple[str, int], tuple[str, Any, Any]] = {}
    for key, guest_tick in guest.items():
        native_tick = native.get(key)
        if native_tick is None:
            result[key] = ("$", "missing native tick", None)
            continue
        for field in COMPARED_FIELDS:
            difference = first_difference(guest_tick.get(field), native_tick.get(field))
            if difference:
                result[key] = difference
                break
    return result


def divergence_counts(guest: dict[tuple[str, int], dict[str, Any]],
                      native: dict[tuple[str, int], dict[str, Any]]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for key, guest_tick in guest.items():
        native_tick = native.get(key)
        if native_tick is None:
            counts["missing_tick"] = counts.get("missing_tick", 0) + 1
            continue
        for field in COMPARED_FIELDS:
            if first_difference(guest_tick.get(field), native_tick.get(field)):
                counts[field] = counts.get(field, 0) + 1
    return counts


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; run "
                          f"cmake -S . -B build -G Ninja && cmake --build build first")
    if not EXECUTABLE.is_file():
        raise OracleError(f"missing guest producer {EXECUTABLE}; run "
                          f"cmake --build {BUILD} --target ffa-npc-action-oracle first")
    lua = shutil.which("luajit")
    if lua is None:
        raise OracleError("luajit not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run([REPO / "scripts" / "build-rom.sh"])
    run([EXECUTABLE, "--project-dir", REPO, "--out", GUEST])
    run([lua, "love/oracle/npc_action.lua", "--guest", GUEST, "--out", NATIVE])
    guest_cases, guest_ticks = index(load_jsonl(GUEST), GUEST_PRODUCER)
    _, native_ticks = index(load_jsonl(NATIVE), NATIVE_PRODUCER)
    validate_cases(guest_cases)
    validate_ticks(guest_cases, guest_ticks, GUEST_PRODUCER)
    validate_ticks(guest_cases, native_ticks, NATIVE_PRODUCER)

    # The mutation selftest runs before the comparison so a run always reports that it can reject a
    # changed native stream, not only that it accepted an exact one. Every action family the corpus
    # covers is mutated at least once, so a family that stops being compared cannot pass unnoticed:
    # the step owner ($04/$05), the two speed owners ($0e/$0f) and each of the three high families
    # ($90-$9f, $b0-$bf, $c4-$df) contribute a state byte, and $0f contributes a counted field.
    mutations = [
        (("04.east.allowed", 0), "after", "object_direction"),
        (("05.west.blocked", 0), "after", "source_x"),
        (("0e.north.allowed", 0), "after", "movement_speed"),
        (("0f.east.allowed", 0), "after", "movement_speed"),
        (("0f.east.allowed", 0), "tick", "collision_calls"),
        (("90.east.allowed", 0), "after", "phase"),
        (("9f.south.allowed", 0), "after", "action_counter"),
        (("b0.north.allowed", 0), "after", "runtime_06"),
        (("bf.west.blocked", 0), "after", "pending_pose_selector"),
        (("c4.west.allowed", 0), "before", "behavior_delay"),
        (("df.north.blocked", 0), "after", "source_y"),
    ]
    for key, container, field in mutations:
        if key not in guest_ticks or key not in native_ticks:
            raise OracleError(f"mutation selftest has no shared tick {key} to mutate")
        mutated = copy.deepcopy(native_ticks[key])
        if container == "tick":
            mutated["collision_calls"] += 1
        else:
            mutated[container][field] = (mutated[container][field] + 1) % 256
        if first_difference(guest_ticks[key], mutated) is None:
            raise OracleError(f"mutation selftest failed: changed native {key[0]} tick {key[1]} "
                              f"{container}.{field} was accepted")
        stream = dict(native_ticks)
        stream[key] = mutated
        if key not in diverging_ticks(guest_ticks, stream):
            raise OracleError(f"mutation selftest failed: the comparator did not report the mutated "
                              f"{key[0]} tick {key[1]}")
        print(f"mutation selftest: rejected a changed {key[0]} tick {key[1]} {container}.{field}")

    exact, message = compare_ticks(guest_ticks, native_ticks)
    if not exact:
        counts = divergence_counts(guest_ticks, native_ticks)
        diverging = diverging_ticks(guest_ticks, native_ticks)
        cases = sorted({case_id for case_id, _ in diverging})
        raise OracleError(f"first NPC action divergence: {message}; disagreeing ticks per field: "
                          + ", ".join(f"{field}={count}" for field, count in sorted(counts.items()))
                          + f"; {len(cases)}/{len(guest_cases)} cases diverge, first {cases[:4]}")

    allowed = sum(record["collision"] == "allowed" for record in guest_cases.values())
    blocked = sum(record["collision"] == "blocked" for record in guest_cases.values())
    print(f"NPC action oracle: {len(guest_cases)}/{EXPECTED_CASES} cases and "
          f"{len(native_ticks)}/{len(guest_ticks)} behavior ticks exact")
    print(f"allowed: {allowed}/{EXPECTED_CASES // 2}; blocked: {blocked}/{EXPECTED_CASES // 2}")
    directions = {
        name: sum(record["direction"] == direction for record in guest_cases.values())
        for direction, name in EXPECTED_DIRECTIONS.items()
    }
    print("directions: " + "; ".join(f"{name}: {count}" for name, count in sorted(directions.items())))
    return 0


def fixture(producer: str, *, cases: int = EXPECTED_CASES) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [{
        "record": "metadata", "schema": SCHEMA, "producer": producer, "declared_cases": cases,
        "rom_sha1": "8b93c55ee2660c60cf86dd70058f96ace98782c8",
        "object_speed_source": "spawnNPC:createObject:A",
        "spawn_probe_boundary": "createObject allocation refused after observing input; no spawn "
                                "lifecycle claim",
    }]
    state = {
        "action": 0x90, "phase": 0, "behavior_delay": 1, "movement_speed": 9,
        "pending_pose_selector": 0xFF, "runtime_06": 0, "action_counter": 0, "direction": 1,
        "collision_flags": 0x91, "source_x": 79, "source_y": 63,
        "coordinate_high_bits_toggled": False,
    }
    finished = dict(state, action=0, phase=0, behavior_delay=1)
    count = 0
    for action in EXPECTED_ACTIONS:
        for direction in directions_for(action):
            for collision in ("allowed", "blocked"):
                if count >= cases:
                    return records
                count += 1
                case_state = dict(state, action=action, direction=direction,
                                  collision_flags=0x91 if collision == "allowed" else 0x91)
                if action in (0x04, 0x05):
                    # The guest reads the object direction byte for the two step families only, and
                    # both sides of a compared tick carry it, so the fixture has to as well.
                    case_state["object_direction"] = direction
                if producer == GUEST_PRODUCER:
                    records.append({
                        "record": "case", "case_id": case_id_for(action, direction, collision),
                        "action": action, "collision": collision, "direction": direction,
                        "npc_type": 0x14, "collision_flags": 0x91, "movement_speed": 9,
                        "object_speed": 2, "default_movement_speed": 9, "source_x": 79, "source_y": 63,
                        "pose_selector_bytes": [0, 1, 1, 0, 0, 0], "initial": case_state,
                    })
                records.append({
                    "record": "tick", "case_id": case_id_for(action, direction, collision),
                    "tick": 0, "collision_calls": 1, "preflight_present": True,
                    "before": dict(case_state),
                    "after": dict(case_state, phase=1, runtime_06=0x81),
                })
                records.append({
                    "record": "tick", "case_id": case_id_for(action, direction, collision),
                    "tick": 1, "collision_calls": 0, "preflight_present": False,
                    "before": dict(case_state, phase=1, runtime_06=0x81),
                    "after": finished,
                })
    return records


def selftest() -> int:
    guest_cases, guest_ticks = index(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
    _, native_ticks = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
    validate_cases(guest_cases)
    validate_ticks(guest_cases, guest_ticks, GUEST_PRODUCER)
    validate_ticks(guest_cases, native_ticks, NATIVE_PRODUCER)
    exact, _ = compare_ticks(guest_ticks, native_ticks)
    if len(guest_cases) != EXPECTED_CASES or not exact:
        raise OracleError("equal {EXPECTED_CASES}-case fixture was not accepted")
    # One injected mutation per compared action family, mutated the same way the live run mutates,
    # so the fixture proves the comparator can reject every family it claims to compare.
    family_mutations = [
        (("04.east.allowed", 0), "after", "object_direction", False),
        (("05.west.blocked", 0), "after", "source_x", False),
        (("0e.north.allowed", 0), "after", "movement_speed", False),
        (("0f.east.allowed", 0), "after", "movement_speed", False),
        (("0f.east.allowed", 0), None, "collision_calls", True),
        (("90.east.allowed", 0), "after", "phase", False),
        (("9f.south.allowed", 0), "after", "action_counter", False),
        (("b0.north.allowed", 0), "after", "runtime_06", False),
        (("bf.west.blocked", 0), "after", "pending_pose_selector", False),
        (("c4.west.allowed", 0), "before", "behavior_delay", False),
        (("df.north.blocked", 0), "after", "source_y", False),
    ]
    for key, container, field, counted in family_mutations:
        if key not in guest_ticks or key not in native_ticks:
            raise OracleError(f"fixture mutation {key} names a tick the {EXPECTED_CASES}-case fixture "
                              f"does not carry")
        mutated = copy.deepcopy(native_ticks)
        target = mutated[key] if counted else mutated[key][container]
        target[field] += 1
        exact, message = compare_ticks(guest_ticks, mutated)
        path = f"{container}.{field}" if container else str(field)
        if exact or field not in message:
            raise OracleError(f"changed native {key[0]} tick {key[1]} {path} was not identified")
    mutated = copy.deepcopy(native_ticks)
    mutated[("04.east.allowed", 0)]["collision_calls"] += 1
    detected, message = compare_ticks(guest_ticks, mutated)
    if detected or "collision_calls" not in message:
        raise OracleError("changed native collision-call count was not identified")
    mutated = copy.deepcopy(native_ticks)
    del mutated[("90.east.allowed", 0)]
    detected, message = compare_ticks(guest_ticks, mutated)
    if detected or "tick set" not in message:
        raise OracleError("dropped native tick was not identified")
    rejections = {
        "3/4 case matrix": (
            lambda: validate_cases({case_id: record for case_id, record in guest_cases.items()
                                    if case_id != "0f.south.blocked"}), "case matrix"),
        "missing guest SHA-1": (
            lambda: index([{**fixture(GUEST_PRODUCER)[0], "rom_sha1": "not-a-hash"}] +
                          fixture(GUEST_PRODUCER)[1:], GUEST_PRODUCER), "SHA-1"),
        "wrong declared denominator": (
            lambda: index([{**fixture(GUEST_PRODUCER)[0], "declared_cases": 4}] +
                          fixture(GUEST_PRODUCER)[1:], GUEST_PRODUCER), "declares"),
        "native producer claiming cases": (
            lambda: index(fixture(NATIVE_PRODUCER) + [fixture(GUEST_PRODUCER)[1]], NATIVE_PRODUCER),
            "must not restate"),
        "non-contiguous ticks": (
            lambda: validate_ticks(guest_cases, {key: tick for key, tick in guest_ticks.items()
                                                 if key[1] != 0}, GUEST_PRODUCER), "contiguous"),
        "unfinished case": (
            lambda: validate_ticks(*_index_truncated_tail(guest_cases, guest_ticks), GUEST_PRODUCER),
            "ended on action"),
    }
    for label, (action, needle) in rejections.items():
        try:
            action()
        except OracleError as exc:
            if needle not in str(exc):
                raise OracleError(f"{label} was rejected for the wrong reason: {exc}") from exc
        else:
            raise OracleError(f"{label} was accepted")
    print(f"NPC action oracle selftest: {EXPECTED_CASES}-case matrix accepted, "
          f"{len(family_mutations)} family mutations rejected, and six malformed traces refused")
    return 0


def _index_truncated_tail(cases: dict[str, dict[str, Any]],
                          ticks: dict[tuple[str, int], dict[str, Any]]
                          ) -> tuple[dict[str, dict[str, Any]], dict[tuple[str, int], dict[str, Any]]]:
    """A corpus whose last case never reaches the guest's completion byte."""
    case_id = "0f.south.blocked"
    truncated = dict(ticks)
    final = truncated[(case_id, 1)]
    truncated[(case_id, 1)] = {**final, "after": {**final["after"], "action": 0x0F}}
    return cases, truncated


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"NPC action oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())