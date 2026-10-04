#!/usr/bin/env python3
"""Compare the byte-identical guest player-status consequences with the shipping LÖVE owners.

The guest leg is the built C++ producer (src/app/player_status_consequence_oracle_main.cpp), which
runs the real setupMoogStatusEffect/moogleTempZeroDP/endMoogStatusEffect transaction, the real
gameStateNormal input frame, and the real playerSpritesLoadPlayerSpriteTiles selection over the
whole normal/Moogle/Stone direction-phase matrix. The native leg is love/oracle/player_status_consequence.lua,
composed only of shipping owners under love/game, love/render and love/assets. Every compared field
is a value both legs derive from the guest's own bytes; this tool refuses a missing or incomplete
corpus and exits nonzero on the first disagreement.

The `guest_`-prefixed fields the producer writes are its own observations of guest-internal
routine calls (updateNPCsAndBoss, getObjectSliding, checkStepAnimation, processPhysicsForObject).
FFA calls them; the product has no such call graph, so they are guest-only by construction rather
than a compared field with a missing LÖVE owner. Everything else in a case row is compared exactly.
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
EXECUTABLE = BUILD / "ffa-player-status-consequence-oracle"
TARGET = "ffa-player-status-consequence-oracle"
SCRATCH = REPO / "scratch" / "tests" / "player-status-oracle"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.player-status-consequence/v1"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-player-status-consequence"

DEFENSE_CASE = "defense_transaction"
ROUTE_CASES = ("normal_attack", "moogle_attack", "moogle_right", "stone_right")
POSE_CASES = tuple(
    f"{form}_{direction}_{'walk' if walking else 'stand'}"
    for form in ("normal", "moogle", "stone")
    for walking in (False, True)
    for direction in range(4)
)
EXPECTED_CASES = 1 + len(ROUTE_CASES) + len(POSE_CASES)

# Every field both legs produce, per case kind. The guest-only observations are excluded here rather
# than compared with a placeholder.
DEFENSE_FIELDS = ("initial_base", "updated_base", "active_effective", "updated_effective",
                  "cleared_effective")
ROUTE_FIELDS = ("held", "pressed", "special_flags", "action_dispatched", "movement_routed",
                "direction", "final_main_state")
POSE_FIELDS = ("form", "direction", "requested_walking", "animation")
COMPARED_FIELDS = {"defense": DEFENSE_FIELDS, "route": ROUTE_FIELDS, "pose": POSE_FIELDS}

GUEST_ONLY_PREFIX = "guest_"


class OracleError(RuntimeError):
    pass


def reject_duplicate_keys(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise OracleError(f"duplicate JSON key {key!r}")
        result[key] = value
    return result


def parse_records(text: str, label: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    for line_number, raw in enumerate(text.splitlines(), 1):
        if not raw.strip():
            continue
        try:
            record = json.loads(raw, object_pairs_hook=reject_duplicate_keys)
        except json.JSONDecodeError as exc:
            raise OracleError(f"{label}:{line_number}: malformed JSON record ({exc})") from exc
        except OracleError as exc:
            raise OracleError(f"{label}:{line_number}: {exc}") from exc
        if not isinstance(record, dict) or not isinstance(record.get("record"), str):
            raise OracleError(f"{label}:{line_number}: record must be a JSON object with a string type")
        records.append(record)
    if not records:
        raise OracleError(f"{label}: zero records; VERIFIED NOTHING")
    return records


def load_jsonl(path: pathlib.Path) -> list[dict[str, Any]]:
    if not path.is_file():
        raise OracleError(f"missing trace {path}")
    return parse_records(path.read_text(encoding="utf-8"), str(path))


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


def index(records: list[dict[str, Any]], producer: str) -> dict[str, dict[str, Any]]:
    validate_metadata(records, producer)
    cases: dict[str, dict[str, Any]] = {}
    for record in records:
        if record["record"] == "metadata":
            continue
        if record["record"] != "case":
            raise OracleError(f"{producer} trace has unknown record type {record['record']!r}")
        case_id = record.get("case_id")
        if not isinstance(case_id, str):
            raise OracleError(f"{producer} trace has a case record without a case_id")
        if case_id in cases:
            raise OracleError(f"{producer} trace has a duplicate case ID {case_id!r}")
        kind = record.get("kind")
        if kind not in COMPARED_FIELDS:
            raise OracleError(f"{producer} {case_id} has an unknown case kind {kind!r}")
        if kind == "defense" and case_id != DEFENSE_CASE:
            raise OracleError(f"{producer} defense case is named {case_id!r}, not {DEFENSE_CASE!r}")
        cases[case_id] = record
    return cases


def validate_cases(cases: dict[str, dict[str, Any]], producer: str) -> None:
    expected = {DEFENSE_CASE, *ROUTE_CASES, *POSE_CASES}
    actual = set(cases)
    if actual != expected or len(cases) != EXPECTED_CASES:
        missing = sorted(expected - actual)
        extra = sorted(actual - expected)
        raise OracleError(f"{producer} case matrix is {len(cases)}/{EXPECTED_CASES}; "
                          f"missing={missing[:4]} extra={extra[:4]}")
    for case_id, record in cases.items():
        fields = COMPARED_FIELDS[record["kind"]]
        for field in fields:
            if field not in record:
                raise OracleError(f"{producer} {case_id} is missing the compared field {field!r}")
            value = record[field]
            if field in ("action_dispatched", "movement_routed", "requested_walking"):
                if type(value) is not bool:
                    raise OracleError(f"{producer} {case_id} {field} is not a boolean")
            elif field == "form":
                if value not in ("normal", "moogle", "stone"):
                    raise OracleError(f"{producer} {case_id} has an unknown form {value!r}")
            elif not byte(value):
                raise OracleError(f"{producer} {case_id} {field} is not an unsigned byte: {value!r}")
        if record["kind"] == "pose" and record["animation"] > 0xFF:
            raise OracleError(f"{producer} {case_id} animation is not an unsigned byte")
        # The pose case ID carries the form, direction and phase the guest producer recorded; a
        # relabelled row would compare cleanly against the wrong matrix entry, so refuse it.
        if record["kind"] == "pose":
            expected_id = (f"{record['form']}_{record['direction']}_"
                           f"{'walk' if record['requested_walking'] else 'stand'}")
            if case_id != expected_id:
                raise OracleError(f"{producer} pose case ID {case_id!r} disagrees with its semantic "
                                  f"fields; expected {expected_id!r}")
    defense = cases[DEFENSE_CASE]
    if defense["initial_base"] == 0 and defense["updated_base"] == 0:
        raise OracleError(f"{producer} defense case has two zero bases, so the recompute it names "
                          "cannot be observed")
    if defense["active_effective"] == defense["initial_base"]:
        raise OracleError(f"{producer} defense case does not zero defense while Moogle is active")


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


def expected_case(case: dict[str, Any]) -> dict[str, Any]:
    return {field: case.get(field) for field in COMPARED_FIELDS[case["kind"]]}


def compare(guest: dict[str, dict[str, Any]], native: dict[str, dict[str, Any]]) -> tuple[bool, str]:
    guest_keys = sorted(guest)
    native_keys = sorted(native)
    if guest_keys != native_keys:
        missing = sorted(set(guest_keys) - set(native_keys))
        extra = sorted(set(native_keys) - set(guest_keys))
        return False, f"case set differs: native missing {missing[:2]}, extra {extra[:2]}"
    for key in guest_keys:
        difference = first_difference(expected_case(guest[key]), expected_case(native[key]))
        if difference:
            path, expected_value, actual_value = difference
            return False, f"{key} {path}: guest={expected_value!r} native={actual_value!r}"
    return True, ""


def diverging_cases(guest: dict[str, dict[str, Any]],
                    native: dict[str, dict[str, Any]]) -> dict[str, tuple[str, Any, Any]]:
    result: dict[str, tuple[str, Any, Any]] = {}
    for key, guest_case in guest.items():
        native_case = native.get(key)
        if native_case is None:
            result[key] = ("$", "missing native case", None)
            continue
        difference = first_difference(expected_case(guest_case), expected_case(native_case))
        if difference:
            result[key] = difference
    return result


def divergence_counts(guest: dict[str, dict[str, Any]],
                      native: dict[str, dict[str, Any]]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for key, guest_case in guest.items():
        native_case = native.get(key)
        if native_case is None:
            counts["missing_case"] = counts.get("missing_case", 0) + 1
            continue
        for field in COMPARED_FIELDS[guest_case["kind"]]:
            if first_difference(guest_case.get(field), native_case.get(field)):
                counts[field] = counts.get(field, 0) + 1
    return counts


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


# One mutation per compared field that a consequence could plausibly get wrong: the Moogle defense
# zero, the recompute that must stay zero, the restore that must return the latest base, the A/B
# gate, the d-pad continuation, the sprite direction argument, the main-state the frame ends on,
# and one Moogle and one Stone pose form offset.
MUTATIONS: tuple[tuple[str, str, int], ...] = (
    (DEFENSE_CASE, "active_effective", 1),
    (DEFENSE_CASE, "updated_effective", 1),
    (DEFENSE_CASE, "cleared_effective", 1),
    ("normal_attack", "action_dispatched", None),
    ("moogle_attack", "action_dispatched", None),
    ("moogle_right", "movement_routed", None),
    ("stone_right", "direction", 2),
    ("moogle_0_stand", "animation", 1),
    ("moogle_3_walk", "animation", -0xC0),
    ("stone_1_walk", "animation", 0xC0),
)


def mutate(record: dict[str, Any], field: str, delta: int | None) -> dict[str, Any]:
    changed = copy.deepcopy(record)
    if delta is None:
        changed[field] = not changed[field]
    else:
        changed[field] = (changed[field] + delta) % 256
    return changed


def run_live() -> int:
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; run "
                          f"cmake -S . -B build -G Ninja && cmake --build build first")
    if not EXECUTABLE.is_file():
        raise OracleError(f"missing guest producer {EXECUTABLE}; run "
                          f"cmake --build {BUILD} --target {TARGET} first")
    lua = shutil.which("luajit")
    if lua is None:
        raise OracleError("luajit not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run([REPO / "scripts" / "build-rom.sh"])
    run([EXECUTABLE, "--project-dir", REPO, "--out", GUEST])
    run([lua, "love/oracle/player_status_consequence.lua", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), GUEST_PRODUCER)
    native = index(load_jsonl(NATIVE), NATIVE_PRODUCER)
    validate_cases(guest, GUEST_PRODUCER)
    validate_cases(native, NATIVE_PRODUCER)

    # The mutation selftest runs before the comparison so a run always reports that it can reject a
    # changed native stream, not only that it accepted an exact one.
    for case_id, field, delta in MUTATIONS:
        if case_id not in guest or case_id not in native:
            raise OracleError(f"mutation selftest has no shared case {case_id!r} to mutate")
        mutated = mutate(native[case_id], field, delta)
        if first_difference(expected_case(guest[case_id]), expected_case(mutated)) is None:
            raise OracleError(f"mutation selftest failed: changed native {case_id}.{field} "
                              f"was accepted")
        stream = dict(native)
        stream[case_id] = mutated
        if case_id not in diverging_cases(guest, stream):
            raise OracleError(f"mutation selftest failed: the comparator did not report the mutated "
                              f"{case_id}")
        print(f"mutation selftest: rejected a changed {case_id}.{field}")

    exact, message = compare(guest, native)
    if not exact:
        counts = divergence_counts(guest, native)
        diverging = diverging_cases(guest, native)
        raise OracleError(f"first player status consequence divergence: {message}; disagreeing "
                          f"cases per field: " + ", ".join(f"{field}={count}"
                                                            for field, count in sorted(counts.items()))
                          + f"; {len(diverging)}/{len(guest)} cases diverge, "
                            f"first {sorted(diverging)[:4]}")

    defense = guest[DEFENSE_CASE]
    print(f"player status consequence oracle: {len(guest)}/{EXPECTED_CASES} cases exact "
          f"(1 defense, {len(ROUTE_CASES)} input route, {len(POSE_CASES)} sprite selection)")
    print(f"defense: base {defense['initial_base']} -> active {defense['active_effective']} -> "
          f"recompute {defense['updated_effective']} -> cleared {defense['cleared_effective']}")
    for case_id in ROUTE_CASES:
        case = guest[case_id]
        print(f"route {case_id}: action_dispatched={str(case['action_dispatched']).lower()} "
              f"movement_routed={str(case['movement_routed']).lower()} direction={case['direction']}")
    forms = {form: sum(1 for case in guest.values()
                       if case["kind"] == "pose" and case["form"] == form)
             for form in ("normal", "moogle", "stone")}
    print("poses: " + "; ".join(f"{form}: {count}" for form, count in sorted(forms.items())))
    return 0


def fixture(producer: str, *, cases: int = EXPECTED_CASES) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [{
        "record": "metadata", "schema": SCHEMA, "producer": producer, "declared_cases": cases,
        "rom_sha1": "8b93c55ee2660c60cf86dd70058f96ace98782c8",
    }]
    defense = {"record": "case", "case_id": DEFENSE_CASE, "kind": "defense", "initial_base": 73,
               "updated_base": 91, "active_effective": 0, "updated_effective": 0,
               "cleared_effective": 91}
    routes = {
        "normal_attack": (16, 16, 0, True, False, 0, 0),
        "moogle_attack": (16, 16, 8, False, False, 0, 0),
        "moogle_right": (1, 0, 8, False, True, 1, 0),
        "stone_right": (1, 0, 4, False, True, 1, 0),
    }
    records.append(defense)
    for case_id in ROUTE_CASES:
        held, pressed, flags, action, movement, direction, final_state = routes[case_id]
        records.append({"record": "case", "case_id": case_id, "kind": "route", "held": held,
                        "pressed": pressed, "special_flags": flags, "action_dispatched": action,
                        "movement_routed": movement, "direction": direction,
                        "final_main_state": final_state})
    standing = {0: (0, 16), 1: (4, 20), 2: (8, 24), 3: (12, 28)}
    moogled = {0: (192, 208), 1: (196, 212), 2: (200, 216), 3: (204, 220)}
    for form in ("normal", "moogle", "stone"):
        animations = moogled if form == "moogle" else standing
        for walking in (False, True):
            for direction in range(4):
                stand, walk = animations[direction]
                records.append({"record": "case",
                                "case_id": f"{form}_{direction}_{'walk' if walking else 'stand'}",
                                "kind": "pose", "form": form, "direction": direction,
                                "requested_walking": walking,
                                "animation": walk if walking else stand})
    return records


def selftest() -> int:
    guest = index(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
    native = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
    validate_cases(guest, GUEST_PRODUCER)
    validate_cases(native, NATIVE_PRODUCER)
    exact, message = compare(guest, native)
    if len(guest) != EXPECTED_CASES or not exact:
        raise OracleError(f"the equal {EXPECTED_CASES}-case fixture was not accepted: {message}")

    for case_id, field, delta in MUTATIONS:
        mutated = mutate(native[case_id], field, delta)
        still_exact, mutated_message = compare(guest, {**native, case_id: mutated})
        if still_exact or field not in mutated_message:
            raise OracleError(f"changed native {case_id}.{field} was not identified")

    dropped = dict(native)
    dropped.pop(DEFENSE_CASE)
    still_exact, message = compare(guest, dropped)
    if still_exact or "case set" not in message:
        raise OracleError("a dropped native case was not identified")

    rejections = {
        "3/4 case matrix": (
            lambda: validate_cases({case_id: record for case_id, record in guest.items()
                                    if case_id != "stone_3_walk"}, GUEST_PRODUCER), "case matrix"),
        "missing guest SHA-1": (
            lambda: index([{**fixture(GUEST_PRODUCER)[0], "rom_sha1": "not-a-hash"}] +
                          fixture(GUEST_PRODUCER)[1:], GUEST_PRODUCER), "SHA-1"),
        "wrong declared denominator": (
            lambda: index([{**fixture(GUEST_PRODUCER)[0], "declared_cases": 4}] +
                          fixture(GUEST_PRODUCER)[1:], GUEST_PRODUCER), "declares"),
        "native producer claiming the wrong schema": (
            lambda: index([{**fixture(NATIVE_PRODUCER)[0], "schema": "ffa.other/v1"}] +
                          fixture(NATIVE_PRODUCER)[1:], NATIVE_PRODUCER), "schema"),
        "duplicate case ID": (
            lambda: index(fixture(GUEST_PRODUCER) + [fixture(GUEST_PRODUCER)[1]], GUEST_PRODUCER),
            "duplicate case ID"),
        "unknown record type": (
            lambda: index(fixture(GUEST_PRODUCER) + [{"record": "sample", "case_id": DEFENSE_CASE}],
                          GUEST_PRODUCER), "unknown record type"),
        "malformed JSON line": (
            lambda: parse_records('{"record":"metadata","schema":"x"}\n{"record":"case",\n',
                                  "fixture"), "malformed"),
        "duplicate JSON key in a line": (
            lambda: parse_records('{"record":"case","record":"case","case_id":"x"}\n', "fixture"),
            "duplicate JSON key"),
        "relabelled pose case": (
            lambda: validate_cases({**guest, "stone_1_walk": {**guest["stone_1_walk"],
                                                               "direction": 2}}, NATIVE_PRODUCER),
            "disagrees with its semantic fields"),
        "missing compared field": (
            lambda: validate_cases({**native, DEFENSE_CASE: {key: value for key, value
                                                            in native[DEFENSE_CASE].items()
                                                            if key != "cleared_effective"}},
                                   NATIVE_PRODUCER), "missing the compared field"),
        "out-of-range compared byte": (
            lambda: validate_cases({**native, "moogle_2_stand": {**native["moogle_2_stand"],
                                                                 "animation": 999}},
                                   NATIVE_PRODUCER), "not an unsigned byte"),
        "non-boolean route verdict": (
            lambda: validate_cases({**native, "stone_right": {**native["stone_right"],
                                                               "movement_routed": 1}},
                                   NATIVE_PRODUCER), "not a boolean"),
        "defense case that never zeroed": (
            lambda: validate_cases({**guest, DEFENSE_CASE: {**guest[DEFENSE_CASE],
                                                           "active_effective": 73}},
                                   GUEST_PRODUCER), "does not zero defense"),
        "renamed defense case": (
            lambda: validate_cases({**guest, "defense": guest.pop(DEFENSE_CASE)}, GUEST_PRODUCER),
            "case matrix"),
    }
    for label, (action, needle) in rejections.items():
        try:
            action()
        except OracleError as exc:
            if needle not in str(exc):
                raise OracleError(f"{label} was rejected for the wrong reason: {exc}") from exc
        else:
            raise OracleError(f"{label} was accepted")
    print(f"player status consequence oracle selftest: {EXPECTED_CASES}-case matrix accepted, "
          f"{len(MUTATIONS)} mutations rejected, and {len(rejections)} malformed traces refused")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"player status consequence oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
