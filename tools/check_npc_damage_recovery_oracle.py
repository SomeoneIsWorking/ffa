#!/usr/bin/env python3
"""Compare the byte-identical guest damageNpc recovery with the shipping LÖVE NPC target owners.

The guest leg is the built C++ producer (src/app/npc_damage_recovery_oracle_main.cpp), which drives
processHitNpc and npcRunBehavior over one isolated NPC runtime record and object record, stubs the
out-of-scope action families, and reads the record back at the recovery boundary or at the end of the
call. The native leg is love/oracle/npc_damage_recovery.lua, composed only of shipping owners under
love/game (Target, DamageReaction, CollisionDirection, RoomObjectCollision, NpcMotion). Every compared
field is a guest runtime byte, the guest's own fixture, or a guest call counter. This tool re-derives
the case matrix the producer enumerates, refuses a missing, incomplete or reordered corpus, and exits
nonzero on the first disagreement.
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
EXECUTABLE = BUILD / "ffa-npc-damage-recovery-oracle"
SCRATCH = REPO / "scratch" / "tests" / "npc-damage-recovery-oracle"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.npc-damage-recovery/v1"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-npc-damage-recovery"

# The producer observes the recovery boundary at the `ld HL,$0004` immediately after
# `CALL NZ,npcDamageKnockback`: 03:405e, which is 0x14 bytes past npcRunBehavior at 03:404a. Both
# addresses are declared in the trace, and this tool refuses a trace whose pair does not carry that
# documented seam, so a moved observation point cannot silently change what is compared.
RECOVERY_BOUNDARY_OFFSET = 0x14
# The recovery's reversal threshold: the guest's DamageReaction.REVERSE_THRESHOLD, read here only to
# give the --selftest fixture a plausible damage counter. The live run compares the guest's own count.
REVERSAL_THRESHOLD = 0x2C
# The guest fixture's single synthetic record is object slot 7 (attack object5 collides with NPC
# object7); the native leg must read the same declared slot out of the metadata it forwards.
EXPECTED_OBJECT_SLOT = 7

METADATA_FIELDS = ("record", "schema", "rom_sha1", "declared_cases", "entry_address", "tick_address",
                   "tick_sample_address", "npc_object_slot")
CASE_FIELDS = ("record", "case_id", "kind", "collision_direction", "initial", "sample", "due",
               "recovery_calls", "damage_calls", "boundary_count", "sfx_calls", "last_sfx")
# Everything a case record carries. The guest owns the fixture, so the native leg restating it
# verbatim is itself compared: a leg that adjusted its own input to agree would be caught here.
COMPARED_FIELDS = ("kind", "collision_direction", "initial", "sample", "due", "recovery_calls",
                   "damage_calls", "boundary_count", "sfx_calls", "last_sfx")

STATE_FIELDS = ("behavior", "action", "speed", "saved_speed", "delay", "timer", "pending_damage", "hp",
                "direction", "collision_flags", "source_collision_flags", "x", "y")
# wNpcRuntimeData+0..+9, the object's direction and collision bytes and the object position bytes.
STATE_BYTE_FIELDS = ("behavior", "action", "speed", "saved_speed", "delay", "timer", "direction",
                     "collision_flags", "source_collision_flags", "x", "y")
# wNpcRuntimeData+$0c (HP) and +$0e (pending damage) are the two words damageNpc reads and writes.
STATE_WORD_FIELDS = ("pending_damage", "hp")
COUNTER_FIELDS = ("recovery_calls", "damage_calls", "boundary_count", "sfx_calls")
# One case is one guest call, so no counter can exceed a single call; the ceiling only refuses a
# trace that is not counting calls at all.
COUNTER_CEILING = 1 << 20

# The producer's State defaults, and the five enumerations its cases() walks. This is the corpus
# structure re-derived from src/app/npc_damage_recovery_oracle_main.cpp, not a trace transcript: a
# producer whose enumeration moved is refused here instead of compared against a stale denominator.
DEFAULT_STATE = {"behavior": 5, "action": 1, "speed": 1, "saved_speed": 5, "delay": 1, "timer": 45,
                 "pending_damage": 0x8003, "hp": 8, "direction": 0x91, "collision_flags": 0x19,
                 "source_collision_flags": 0x91, "x": 65, "y": 67}


class OracleError(RuntimeError):
    pass


def corpus() -> list[tuple[str, str, str, int, dict[str, int]]]:
    """The producer's case enumeration: case ID, class, kind, collision direction, state overrides."""
    cases: list[tuple[str, str, str, int, dict[str, int]]] = []

    def add(case_class: str, case_id: str, kind: str, collision_direction: int,
            overrides: dict[str, int]) -> None:
        cases.append((case_id, case_class, kind, collision_direction, overrides))

    # processHitNpc entries: behaviour x live collision flags x movement speed x collision direction.
    for behavior in (0, 5, 31, 32):
        for flags in (0x91, 0xA9, 0xA8):
            for speed in (0, 3, 7):
                for direction in (1, 2, 4, 8):
                    add("entry-matrix", f"entry-{behavior}-{flags}-{speed}-{direction}", "entry",
                        direction, {"behavior": behavior, "collision_flags": flags, "speed": speed,
                                    "saved_speed": 9, "delay": 2, "timer": 0})
    # npcRunBehavior recovery ticks: the timer/speed/saved-speed/behaviour/pending-damage grid.
    for timer in (60, 45, 44, 43, 1, 0):
        for speed in (0, 1, 2, 7, 64):
            for saved in (0, 5):
                for behavior in (0, 5, 32):
                    for pending in (0, 3, 0x8000, 0x8003, 0x8008, 0x8010):
                        add("tick-matrix", f"tick-{timer}-{speed}-{saved}-{behavior}-{pending}", "tick",
                            1, {"timer": timer, "speed": speed, "saved_speed": saved,
                                "behavior": behavior, "pending_damage": pending})
    # The gate itself: a behaviour delay that is not one never reloads from the movement speed.
    for delay in (0, 2):
        for timer in (44, 1):
            add("waiting", f"waiting-{delay}-{timer}", "tick", 1, {"delay": delay, "timer": timer})
    # The temporary collision-low-nibble clear and its terminal restoration.
    for source in (0x91, 0xA9, 0xB5):
        for live in (0x19, 0x1A, 0x15):
            add("restoration", f"restoration-{source}-{live}", "tick", 1,
                {"timer": 1, "source_collision_flags": source, "collision_flags": live})
    # The recovery's own direction reversal at the $2c threshold.
    for direction in (1, 2, 4, 8):
        add("reverse", f"reverse-{direction}", "tick", 1, {"timer": 44, "direction": direction})
    return cases


def matrix() -> dict[str, dict[str, Any]]:
    """case ID -> the fixture the producer must publish for it, plus its class."""
    cases: dict[str, dict[str, Any]] = {}
    for case_id, case_class, kind, collision_direction, overrides in corpus():
        if case_id in cases:
            raise OracleError(f"the re-derived corpus enumerates {case_id} twice")
        state = dict(DEFAULT_STATE)
        state.update(overrides)
        cases[case_id] = {"class": case_class, "kind": kind,
                          "collision_direction": collision_direction, "initial": state}
    return cases


MATRIX = matrix()
MATRIX_SIZE = len(MATRIX)


def is_due(kind: str, initial: dict[str, Any]) -> bool:
    """The producer's own due rule: `const bool due = !scenario.entry && scenario.initial.delay == 1`."""
    return kind == "tick" and initial["delay"] == 1


def recovers(initial: dict[str, Any], due: bool) -> int:
    """npcRunBehavior's `cp A,$00 / call NZ,npcDamageKnockback`: a zero damage timer never enters it."""
    return 1 if due and initial["timer"] != 0 else 0


def class_of(case_id: str) -> str:
    return MATRIX[case_id]["class"]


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


def unsigned(value: Any, ceiling: int) -> bool:
    return type(value) is int and 0 <= value <= ceiling


def address(value: Any) -> bool:
    return unsigned(value, 0xFFFF)


def validate_state(label: str, state: Any) -> None:
    if not isinstance(state, dict):
        raise OracleError(f"{label} state is not a JSON object")
    if set(state) != set(STATE_FIELDS):
        raise OracleError(f"{label} state carries {sorted(state)}, not the guest record's "
                          f"{sorted(STATE_FIELDS)}")
    for field in STATE_BYTE_FIELDS:
        if not unsigned(state[field], 0xFF):
            raise OracleError(f"{label} {field} is not an unsigned byte: {state[field]!r}")
    for field in STATE_WORD_FIELDS:
        if not unsigned(state[field], 0xFFFF):
            raise OracleError(f"{label} {field} is not an unsigned word: {state[field]!r}")


def validate_metadata(records: list[dict[str, Any]], producer: str) -> dict[str, Any]:
    metadata = [record for record in records if record["record"] == "metadata"]
    if len(metadata) != 1:
        raise OracleError(f"{producer} trace has {len(metadata)} metadata records; exactly one is required")
    record = metadata[0]
    expected = set(METADATA_FIELDS) | ({"producer"} if producer == NATIVE_PRODUCER else set())
    if set(record) != expected:
        raise OracleError(f"{producer} metadata carries {sorted(record)}, not {sorted(expected)}")
    if record["schema"] != SCHEMA:
        raise OracleError(f"{producer} metadata declares schema {record['schema']!r}")
    if producer == NATIVE_PRODUCER and record["producer"] != NATIVE_PRODUCER:
        raise OracleError(f"{producer} metadata declares producer {record['producer']!r}")
    sha1 = record["rom_sha1"]
    if not isinstance(sha1, str) or re.fullmatch(r"[0-9a-f]{40}", sha1) is None:
        raise OracleError(f"{producer} metadata carries no base-ROM SHA-1, so the trace has no image "
                          "identity")
    if record["declared_cases"] != MATRIX_SIZE:
        raise OracleError(f"{producer} metadata declares {record['declared_cases']}/{MATRIX_SIZE} cases")
    for field in ("entry_address", "tick_address", "tick_sample_address"):
        if not address(record[field]):
            raise OracleError(f"{producer} metadata has a malformed {field}: {record[field]!r}")
    if record["tick_sample_address"] != record["tick_address"] + RECOVERY_BOUNDARY_OFFSET:
        raise OracleError(f"{producer} metadata moves the recovery observation point: tick address "
                          f"{record['tick_address']:#06x} with sample address "
                          f"{record['tick_sample_address']:#06x}, expected the $04 load "
                          f"{RECOVERY_BOUNDARY_OFFSET:#04x} bytes past it")
    if record["npc_object_slot"] != EXPECTED_OBJECT_SLOT:
        raise OracleError(f"{producer} metadata names object slot {record['npc_object_slot']!r}, "
                          f"not the fixture's colliding slot {EXPECTED_OBJECT_SLOT}")
    return record


def validate_case(producer: str, record: dict[str, Any]) -> None:
    case_id = record["case_id"]
    expected = MATRIX[case_id]
    label = f"{producer} {case_id}"
    if record["kind"] != expected["kind"]:
        raise OracleError(f"{label} claims kind {record['kind']!r}, not {expected['kind']!r}")
    if record["collision_direction"] != expected["collision_direction"]:
        raise OracleError(f"{label} claims collision direction {record['collision_direction']!r}, "
                          f"not {expected['collision_direction']!r}")
    validate_state(f"{label} initial", record["initial"])
    validate_state(f"{label} sample", record["sample"])
    difference = first_difference(record["initial"], expected["initial"])
    if difference is not None:
        path, published, enumerated = difference
        raise OracleError(f"{label} initial {path} is {published!r}, not the enumerated fixture's "
                          f"{enumerated!r}")
    if type(record["due"]) is not bool:
        raise OracleError(f"{label} has no boolean due")
    due = is_due(record["kind"], record["initial"])
    if record["due"] != due:
        raise OracleError(f"{label} reports due={record['due']}, not the delay gate's {due}")
    for field in COUNTER_FIELDS:
        if not unsigned(record[field], COUNTER_CEILING):
            raise OracleError(f"{label} has no {field} denominator: {record[field]!r}")
    if record["boundary_count"] != (1 if due else 0):
        raise OracleError(f"{label} observed {record['boundary_count']} recovery boundaries, not the "
                          f"single one the due tick has")
    if record["recovery_calls"] != recovers(record["initial"], due):
        raise OracleError(f"{label} counted {record['recovery_calls']} knockback calls, not the "
                          f"{recovers(record['initial'], due)} the damage timer allows")
    if record["damage_calls"] > record["boundary_count"]:
        raise OracleError(f"{label} applied damage {record['damage_calls']} times across "
                          f"{record['boundary_count']} recovery boundaries")
    if type(record["last_sfx"]) is not int or not -1 <= record["last_sfx"] <= 0xFF:
        raise OracleError(f"{label} has a malformed last_sfx: {record['last_sfx']!r}")
    if record["last_sfx"] >= 0 and not record["sfx_calls"]:
        raise OracleError(f"{label} observed SFX ${record['last_sfx']:02x} with no sound call")


def index(records: list[dict[str, Any]], producer: str) -> tuple[dict[str, Any], dict[str, dict[str, Any]]]:
    metadata = validate_metadata(records, producer)
    cases: dict[str, dict[str, Any]] = {}
    for record in records:
        kind = record["record"]
        if kind == "metadata":
            continue
        if kind != "case":
            raise OracleError(f"{producer} trace has unknown record type {kind!r}")
        if set(record) != set(CASE_FIELDS):
            raise OracleError(f"{producer} trace has a case carrying {sorted(record)}, not "
                              f"{sorted(CASE_FIELDS)}")
        case_id = record.get("case_id")
        if not isinstance(case_id, str) or case_id not in MATRIX:
            raise OracleError(f"{producer} trace has case {case_id!r} outside the re-derived matrix")
        if case_id in cases:
            raise OracleError(f"{producer} trace has a duplicate case {case_id}")
        validate_case(producer, record)
        cases[case_id] = record
    if len(cases) != MATRIX_SIZE:
        raise OracleError(f"{producer} trace carries {len(cases)}/{MATRIX_SIZE} cases; "
                          "the corpus is incomplete")
    return metadata, cases


def fatal_cases(cases: dict[str, dict[str, Any]]) -> list[str]:
    """The cases whose applied damage emptied the HP word, in a stable order."""
    return sorted(case_id for case_id, record in cases.items()
                  if record["damage_calls"] and record["sample"]["hp"] == 0)


def validate_guest_kill_rule(cases: dict[str, dict[str, Any]]) -> list[str]:
    """damageNpc's .killed branch (bank03 03:48fb) zeroes wNpcRuntimeData+4 and +5 once subHPNpc
    leaves Z set, so every guest sample whose HP reached zero must carry both action bytes cleared.
    This is the guest's own ground truth, checked before anything is compared against LÖVE."""
    fatal = fatal_cases(cases)
    if not fatal:
        raise OracleError("guest corpus applies damage but never reaches zero HP; the kill transition "
                          "was never observed")
    for case_id in fatal:
        sample = cases[case_id]["sample"]
        if sample["behavior"] or sample["action"]:
            raise OracleError(f"guest {case_id} reached zero HP with behaviour/action "
                              f"{sample['behavior']}/{sample['action']}; the .killed branch clears both")
    return fatal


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


def compare_cases(guest: dict[str, dict[str, Any]],
                  native: dict[str, dict[str, Any]]) -> tuple[bool, str]:
    guest_ids = sorted(guest)
    native_ids = sorted(native)
    if guest_ids != native_ids:
        missing = sorted(set(guest_ids) - set(native_ids))
        extra = sorted(set(native_ids) - set(guest_ids))
        return False, f"case set differs: native missing {missing[:2]}, extra {extra[:2]}"
    for case_id in guest_ids:
        expected = {field: guest[case_id].get(field) for field in COMPARED_FIELDS}
        actual = {field: native[case_id].get(field) for field in COMPARED_FIELDS}
        difference = first_difference(expected, actual)
        if difference:
            path, expected_value, actual_value = difference
            return False, f"{case_id} {path}: guest={expected_value!r} native={actual_value!r}"
    return True, ""


def diverging_cases(guest: dict[str, dict[str, Any]],
                    native: dict[str, dict[str, Any]]) -> dict[str, tuple[str, Any, Any]]:
    result: dict[str, tuple[str, Any, Any]] = {}
    for case_id, guest_case in guest.items():
        native_case = native.get(case_id)
        if native_case is None:
            result[case_id] = ("$", "missing native case", None)
            continue
        for field in COMPARED_FIELDS:
            difference = first_difference(guest_case.get(field), native_case.get(field))
            if difference:
                result[case_id] = difference
                break
    return result


def divergence_counts(guest: dict[str, dict[str, Any]],
                      native: dict[str, dict[str, Any]]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for case_id, difference in diverging_cases(guest, native).items():
        path = difference[0]
        counts[path] = counts.get(path, 0) + 1
    return counts


def denominators(cases: dict[str, dict[str, Any]]) -> dict[str, Any]:
    classes: dict[str, int] = {}
    for case_id in cases:
        name = class_of(case_id)
        classes[name] = classes.get(name, 0) + 1
    applied = [case_id for case_id, record in cases.items() if record["damage_calls"]]
    return {
        "classes": classes,
        "entries": sum(record["kind"] == "entry" for record in cases.values()),
        "ticks": sum(record["kind"] == "tick" for record in cases.values()),
        "due": sum(record["due"] for record in cases.values()),
        "boundaries": sum(record["boundary_count"] for record in cases.values()),
        "recovery_calls": sum(record["recovery_calls"] for record in cases.values()),
        "damage_applications": len(applied),
        "fatal": len(fatal_cases(cases)),
        "survived": len(applied) - len(fatal_cases(cases)),
        "sfx": sum(record["sfx_calls"] for record in cases.values()),
    }


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def mutation_selftest(guest: dict[str, dict[str, Any]],
                      native: dict[str, dict[str, Any]]) -> None:
    """Prove the comparator can fail before reporting that it accepted an exact stream."""
    fatal = fatal_cases(guest)
    survived = [case_id for case_id, record in guest.items()
                if record["damage_calls"] and record["sample"]["hp"] > 0]
    waiting = [case_id for case_id, record in guest.items() if not record["due"]]
    entries = [case_id for case_id, record in guest.items() if record["kind"] == "entry"]
    for label, candidates in (("fatal", fatal), ("survived", survived), ("gated", waiting),
                              ("entry", entries)):
        if not candidates:
            raise OracleError(f"mutation selftest has no {label} case in the guest corpus")
    mutations = [
        (fatal[0], "sample", "behavior"),
        (fatal[-1], "sample", "action"),
        (survived[0], "sample", "hp"),
        (survived[-1], "sample", "pending_damage"),
        (survived[1], "sample", "timer"),
        (waiting[0], "due", None),
        (waiting[-1], "boundary_count", None),
        (entries[0], "sample", "speed"),
        (entries[-1], "last_sfx", None),
        (entries[1], "initial", "behavior"),
    ]
    for case_id, container, field in mutations:
        mutated = copy.deepcopy(native[case_id])
        if field is None:
            mutated[container] = guest[case_id][container] ^ 1
        else:
            mutated[container][field] = (mutated[container][field] + 1) % 256
        if first_difference({key: guest[case_id][key] for key in COMPARED_FIELDS},
                            {key: mutated[key] for key in COMPARED_FIELDS}) is None:
            raise OracleError(f"mutation selftest failed: changed native {case_id} "
                              f"{container}.{field or container} was accepted")
        stream = dict(native)
        stream[case_id] = mutated
        if case_id not in diverging_cases(guest, stream):
            raise OracleError(f"mutation selftest failed: the comparator did not report the mutated "
                              f"{case_id}")
        print(f"mutation selftest: rejected a changed {case_id} {container}.{field or container}")
    dropped = {case_id: record for case_id, record in native.items() if case_id != entries[0]}
    detected, message = compare_cases(guest, dropped)
    if detected or "case set" not in message:
        raise OracleError("mutation selftest failed: a dropped native case was not identified")
    print(f"mutation selftest: rejected a dropped native case {entries[0]}")


def run_live() -> int:
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; run "
                          "cmake -S . -B build -G Ninja && cmake --build build first")
    if not EXECUTABLE.is_file():
        raise OracleError(f"missing guest producer {EXECUTABLE}; run "
                          f"cmake --build {BUILD} --target ffa-npc-damage-recovery-oracle first")
    lua = shutil.which("luajit")
    if lua is None:
        raise OracleError("luajit not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run([REPO / "scripts" / "build-rom.sh"])
    run([EXECUTABLE, "--project-dir", REPO, "--out", GUEST])
    run([lua, "love/oracle/npc_damage_recovery.lua", "--guest", GUEST, "--out", NATIVE])
    guest_metadata, guest = index(load_jsonl(GUEST), GUEST_PRODUCER)
    native_metadata, native = index(load_jsonl(NATIVE), NATIVE_PRODUCER)
    for field in ("rom_sha1", "declared_cases", "entry_address", "tick_address",
                  "tick_sample_address", "npc_object_slot"):
        if native_metadata[field] != guest_metadata[field]:
            raise OracleError(f"native metadata {field} is {native_metadata[field]!r}, not the guest's "
                              f"{guest_metadata[field]!r}; the legs ran against different fixtures")
    fatal = validate_guest_kill_rule(guest)

    mutation_selftest(guest, native)
    exact, message = compare_cases(guest, native)
    if not exact:
        counts = divergence_counts(guest, native)
        diverging = sorted(diverging_cases(guest, native))
        classes: dict[str, int] = {}
        for case_id in diverging:
            name = class_of(case_id)
            classes[name] = classes.get(name, 0) + 1
        raise OracleError(f"first NPC damage recovery divergence: {message}; first differing field "
                          "per case: "
                          + ", ".join(f"{field}={count}" for field, count in sorted(counts.items()))
                          + f"; {len(diverging)}/{len(guest)} cases diverge, by class "
                          + ", ".join(f"{name}={count}" for name, count in sorted(classes.items()))
                          + f", fatal {sum(case_id in fatal for case_id in diverging)}"
                          + f"/{len(fatal)}, first {diverging[:4]}")

    counts = denominators(guest)
    print(f"NPC damage recovery oracle: {len(guest)}/{MATRIX_SIZE} cases exact "
          f"({counts['entries']} processHitNpc entries, {counts['ticks']} npcRunBehavior ticks)")
    print("classes: " + "; ".join(f"{name} {counts['classes'].get(name, 0)}"
                                   for name in sorted(counts["classes"])))
    print(f"due recoveries {counts['due']}/{counts['ticks']} ticks; recovery boundaries "
          f"{counts['boundaries']}; knockback calls {counts['recovery_calls']}")
    print(f"damage applications {counts['damage_applications']}: {counts['fatal']} fatal with both "
          f"action bytes cleared, {counts['survived']} survived with the pre-hit pair")
    print(f"SFX plays {counts['sfx']}/{counts['entries']} entries, none on a recovery tick")
    return 0


def applies_damage(initial: dict[str, Any], due: bool) -> bool:
    """The recovery reaches damageNpc on its reversal threshold or when the speed retires the timer.

    Used only to build the --selftest fixture's counters; the live run compares the guest's own.
    """
    if not due or initial["timer"] == 0 or initial["pending_damage"] < 0x8000:
        return False
    return initial["timer"] == REVERSAL_THRESHOLD or initial["timer"] <= initial["speed"]


def fixture(producer: str) -> list[dict[str, Any]]:
    """A synthetic full-corpus trace in the published schema, for --selftest only."""
    records: list[dict[str, Any]] = [{
        "record": "metadata", "schema": SCHEMA, "rom_sha1": "8b93c55ee2660c60cf86dd70058f96ace98782c8",
        "declared_cases": MATRIX_SIZE, "entry_address": 0x4A26, "tick_address": 0x404A,
        "tick_sample_address": 0x404A + RECOVERY_BOUNDARY_OFFSET, "npc_object_slot": EXPECTED_OBJECT_SLOT,
    }]
    if producer == NATIVE_PRODUCER:
        records[0]["producer"] = NATIVE_PRODUCER
    for case_id, _, kind, collision_direction, _ in corpus():
        initial = MATRIX[case_id]["initial"]
        due = is_due(kind, initial)
        applied = applies_damage(initial, due)
        damage = initial["pending_damage"] - 0x8000
        sample = dict(initial, hp=max(initial["hp"] - damage, 0) if applied else initial["hp"],
                      pending_damage=0 if applied else initial["pending_damage"])
        if applied and sample["hp"] == 0:
            sample["behavior"], sample["action"] = 0, 0
        records.append({
            "record": "case", "case_id": case_id, "kind": kind,
            "collision_direction": collision_direction, "initial": dict(initial),
            "sample": sample, "due": due, "recovery_calls": recovers(initial, due),
            "damage_calls": 1 if applied else 0, "boundary_count": 1 if due else 0,
            "sfx_calls": 1 if kind == "entry" else 0, "last_sfx": 0x0D if kind == "entry" else -1,
        })
    return records


def selftest() -> int:
    guest_metadata, guest = index(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
    native_metadata, native = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
    fatal = validate_guest_kill_rule(guest)
    exact, message = compare_cases(guest, native)
    counts = denominators(guest)
    if len(guest) != MATRIX_SIZE or not exact:
        raise OracleError(f"equal {MATRIX_SIZE}-case fixture was not accepted: {message}")
    if counts["entries"] != 144 or counts["ticks"] != 1097:
        raise OracleError(f"the re-derived corpus is {counts['entries']} entries and {counts['ticks']} "
                          "ticks, not the 144 and 1097 the producer's own --selftest counts")
    if counts["fatal"] != len(fatal) or not fatal:
        raise OracleError("the equal fixture did not carry a fatal sample to compare")
    mutation_selftest(guest, native)
    knocked = sorted(case_id for case_id in fatal if guest[case_id]["recovery_calls"])
    if not knocked:
        raise OracleError("the equal fixture carries a fatal sample the guest never recovered into")

    # The live run compares these two fields across the whole corpus; the comparator must name each.
    detected, message = compare_cases(guest, {**native, **{
        case_id: {**native[case_id], "sample": {**native[case_id]["sample"], "behavior": 5}}
        for case_id in fatal}})
    if detected or "behavior" not in message:
        raise OracleError("a native behaviour byte that survived a kill was not identified")
    detected, message = compare_cases(guest, {**native, **{
        case_id: {**native[case_id], "sample": {**native[case_id]["sample"], "action": 1}}
        for case_id in fatal}})
    if detected or "action" not in message:
        raise OracleError("a native action phase that survived a kill was not identified")

    rejections = {
        "3/4 case matrix": (
            lambda: index([record for record in fixture(GUEST_PRODUCER)
                           if record.get("case_id") != "reverse-8"], GUEST_PRODUCER), "incomplete"),
        "missing guest SHA-1": (
            lambda: index(patched(fixture(GUEST_PRODUCER), None, rom_sha1="not-a-hash"),
                          GUEST_PRODUCER), "SHA-1"),
        "wrong declared denominator": (
            lambda: index(patched(fixture(GUEST_PRODUCER), None, declared_cases=4), GUEST_PRODUCER),
            "declares"),
        "foreign native producer": (
            lambda: index(patched(fixture(NATIVE_PRODUCER), None, producer="love-native-actor"),
                          NATIVE_PRODUCER), "producer"),
        "moved recovery observation point": (
            lambda: index(patched(fixture(GUEST_PRODUCER), None, tick_sample_address=0x4100),
                          GUEST_PRODUCER), "observation point"),
        "foreign object slot": (
            lambda: index(patched(fixture(GUEST_PRODUCER), None, npc_object_slot=5), GUEST_PRODUCER),
            "object slot"),
        "unknown record type": (
            lambda: index(fixture(GUEST_PRODUCER) + [{"record": "tick", "case_id": "reverse-8"}],
                          GUEST_PRODUCER), "unknown record type"),
        "duplicate case": (
            lambda: index(fixture(GUEST_PRODUCER) + [fixture(GUEST_PRODUCER)[-1]], GUEST_PRODUCER),
            "duplicate case"),
        "case outside the matrix": (
            lambda: index(patched(fixture(GUEST_PRODUCER), "entry-0-145-0-1",
                                  case_id="entry-1-2-3-4"), GUEST_PRODUCER),
            "outside the re-derived matrix"),
        "edited guest fixture": (
            lambda: index(patched(fixture(GUEST_PRODUCER), "entry-0-145-0-1",
                                  initial={**MATRIX["entry-0-145-0-1"]["initial"], "speed": 9}),
                          GUEST_PRODUCER), "enumerated fixture"),
        "unknown state field": (
            lambda: index(patched(fixture(GUEST_PRODUCER), "entry-0-145-0-1",
                                  sample={**MATRIX["entry-0-145-0-1"]["initial"], "runtime_06": 0}),
                          GUEST_PRODUCER), "not the guest record's"),
        "malformed state byte": (
            lambda: index(patched(fixture(GUEST_PRODUCER), "entry-0-145-0-1",
                                  sample={**MATRIX["entry-0-145-0-1"]["initial"], "timer": 300}),
                          GUEST_PRODUCER), "not an unsigned byte"),
        "missed due gate": (
            lambda: index(patched(fixture(GUEST_PRODUCER), "entry-0-145-0-1", due=True),
                          GUEST_PRODUCER), "delay gate"),
        "missed knockback call": (
            lambda: index(patched(fixture(GUEST_PRODUCER), knocked[0], recovery_calls=0),
                          GUEST_PRODUCER), "knockback calls"),
        "surviving kill in the guest": (
            lambda: validate_guest_kill_rule({case_id: {**record, "sample": {**record["sample"],
                                                                             "action": 1}}
                                             if case_id in fatal else record
                                             for case_id, record in guest.items()}),
            ".killed branch clears both"),
        "duplicate JSON key": (
            lambda: loaded_duplicate_key(), "duplicate JSON key"),
        "truncated native corpus": (
            lambda: index(fixture(NATIVE_PRODUCER)[:-1], NATIVE_PRODUCER), "incomplete"),
    }
    for label, (action, needle) in rejections.items():
        try:
            action()
        except OracleError as exc:
            if needle not in str(exc):
                raise OracleError(f"{label} was rejected for the wrong reason: {exc}") from exc
        else:
            raise OracleError(f"{label} was accepted")
    if native_metadata["producer"] != NATIVE_PRODUCER or guest_metadata["declared_cases"] != MATRIX_SIZE:
        raise OracleError("the synthetic metadata lost its published identity")
    print(f"NPC damage recovery oracle selftest: {MATRIX_SIZE}-case matrix accepted and {len(fatal)} "
          "fatal samples compared, nine injected mutations and sixteen malformed traces rejected")
    return 0


def patched(records: list[dict[str, Any]], target_id: str | None, **changes: Any) -> list[dict[str, Any]]:
    """A copy of a synthetic trace with one case patched, so a rejection keeps the rest of the corpus.

    A `target_id` of None selects the metadata record.
    """
    edited = copy.deepcopy(records)
    positions = [index for index, record in enumerate(edited)
                 if (record["record"] == "metadata" if target_id is None
                     else record.get("case_id") == target_id)]
    if len(positions) != 1:
        raise OracleError(f"the fixture does not hold exactly one record for {target_id!r}")
    edited[positions[0]] = {**edited[positions[0]], **changes}
    return edited


def loaded_duplicate_key() -> None:
    """A trace whose metadata restates declared_cases: json.loads must refuse the record."""
    records = fixture(GUEST_PRODUCER)
    text = json.dumps(records[0])[:-1] + ',"declared_cases":1241}'
    path = SCRATCH / "duplicate-key.jsonl"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text + "\n", encoding="utf-8")
    try:
        load_jsonl(path)
    finally:
        path.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"NPC damage recovery oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())