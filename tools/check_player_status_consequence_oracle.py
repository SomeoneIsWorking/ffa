#!/usr/bin/env python3
"""Compare live FFA Moogle/Stone consequences with the shipping Godot owners."""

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
SCRATCH = REPO / "scratch" / "tests" / "player-status-consequence"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.player-status-consequence/v1"
ROUTES = {
    "normal_attack": (0x10, 0x10, 0, True, False, 0),
    "moogle_attack": (0x10, 0x10, 0x08, False, False, 0),
    "moogle_right": (0x01, 0, 0x08, False, True, 1),
    "stone_right": (0x01, 0, 0x04, False, True, 1),
}
POSE_IDS = {
    f"{form}_{direction}_{'walk' if walking else 'stand'}"
    for form in ("normal", "moogle", "stone")
    for direction in range(4)
    for walking in (False, True)
}
CASE_IDS = {"defense_transaction", *ROUTES, *POSE_IDS}
COMPARABLE = {
    "defense": ("initial_base", "updated_base", "active_effective", "updated_effective", "cleared_effective"),
    "route": (
        "held", "pressed", "special_flags", "action_dispatched", "movement_routed", "direction",
        "final_main_state",
    ),
    "pose": ("form", "direction", "requested_walking", "animation"),
}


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
        if record["record"] != "case" or not isinstance(case_id, str) or case_id in cases:
            raise OracleError(f"{producer} trace contains an unknown, malformed, or duplicate case")
        cases[case_id] = record
    if set(cases) != CASE_IDS:
        raise OracleError(
            f"{producer} case matrix is {len(cases)}/{len(CASE_IDS)}; "
            f"missing={sorted(CASE_IDS - cases.keys())} extra={sorted(cases.keys() - CASE_IDS)}"
        )
    return cases


def expected_animation(form: str, direction: int, walking: bool) -> int:
    return direction * 4 + (0x10 if walking else 0) + (0xC0 if form == "moogle" else 0)


def validate_semantics(cases: dict[str, dict[str, Any]]) -> None:
    defense = cases["defense_transaction"]
    if defense.get("kind") != "defense" or tuple(defense.get(key) for key in COMPARABLE["defense"]) != (
        73, 91, 0, 0, 91,
    ):
        raise OracleError("defense transaction contradicts Moogle's save/zero/latest-base restoration")
    for case_id, expected in ROUTES.items():
        record = cases[case_id]
        actual = tuple(record.get(key) for key in COMPARABLE["route"][:-1])
        if record.get("kind") != "route" or actual != expected or record.get("final_main_state") != 0:
            raise OracleError(f"{case_id} contradicts the source action/movement route")
    for case_id in POSE_IDS:
        record = cases[case_id]
        form = record.get("form")
        direction = record.get("direction")
        walking = record.get("requested_walking")
        expected_id = f"{form}_{direction}_{'walk' if walking else 'stand'}"
        if (
            record.get("kind") != "pose" or form not in ("normal", "moogle", "stone")
            or type(direction) is not int or not 0 <= direction < 4 or type(walking) is not bool
            or case_id != expected_id or record.get("animation") != expected_animation(form, direction, walking)
        ):
            raise OracleError(f"{case_id} contradicts the supplied-ROM animation matrix")


def validate_guest(cases: dict[str, dict[str, Any]]) -> None:
    validate_semantics(cases)
    defense = cases["defense_transaction"]
    guest_defense = tuple(defense.get(key) for key in (
        "guest_first_saved", "guest_first_dup", "guest_first_total", "guest_active_flags",
        "guest_updated_saved", "guest_updated_dup", "guest_updated_total", "guest_cleared_flags",
        "guest_cleared_status", "guest_timer_stop_calls", "guest_clear_music_calls",
    ))
    if guest_defense != (73, 0, 0, 0x2A, 91, 0, 0, 0x22, 0, 1, 1):
        raise OracleError("guest defense transaction lacks its complete routine/state denominator")
    for case_id, expected in ROUTES.items():
        record = cases[case_id]
        action, movement = expected[3], expected[4]
        counts = tuple(record.get(key) for key in (
            "guest_update_npc_calls", "guest_sliding_calls", "guest_step_calls",
            "guest_attack_object_calls", "guest_equipped_calls", "guest_collision_calls",
            "guest_sprite_calls",
        ))
        if counts != (1, 1, 1, 1, int(action), int(movement), 1):
            raise OracleError(f"guest {case_id} did not traverse its complete controlled branch")
    for case_id in POSE_IDS:
        record = cases[case_id]
        if (record.get("guest_double_tile_calls"), record.get("guest_physics_calls")) != (2, 1):
            raise OracleError(f"guest {case_id} did not complete sprite selection")


def compare(guest: dict[str, dict[str, Any]], native: dict[str, dict[str, Any]]) -> tuple[bool, str]:
    for case_id in sorted(guest):
        kind = guest[case_id].get("kind")
        if native[case_id].get("kind") != kind or kind not in COMPARABLE:
            return False, f"{case_id}.kind: guest={kind!r} native={native[case_id].get('kind')!r}"
        for key in COMPARABLE[kind]:
            expected = guest[case_id].get(key)
            actual = native[case_id].get(key)
            if type(expected) is not type(actual) or expected != actual:
                return False, f"{case_id}.{key}: guest={expected!r} native={actual!r}"
    return True, ""


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / "ffa-player-status-consequence-oracle"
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
         "res://godot/game/player_status_consequence_oracle_runner.gd", "--", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-player-status")
    validate_guest(guest)
    validate_semantics(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first player-status consequence divergence: " + message)
    mutation = copy.deepcopy(native)
    mutation["stone_0_walk"]["animation"] = 0
    detected, mutation_message = compare(guest, mutation)
    if detected:
        raise OracleError("mutation selftest accepted a forced standing Stone pose")
    print(f"player-status consequence oracle: {len(native)}/{len(CASE_IDS)} cases exact")
    print(f"mutation selftest: rejected forced standing Stone pose ({mutation_message})")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [
        {"record": "metadata", "schema": SCHEMA, "producer": producer, "declared_cases": len(CASE_IDS)},
        {"record": "case", "case_id": "defense_transaction", "kind": "defense",
         "initial_base": 73, "updated_base": 91, "active_effective": 0,
         "updated_effective": 0, "cleared_effective": 91},
    ]
    for case_id, spec in ROUTES.items():
        records.append({"record": "case", "case_id": case_id, "kind": "route",
                        **dict(zip(COMPARABLE["route"], (*spec, 0), strict=True))})
    for form in ("normal", "moogle", "stone"):
        for direction in range(4):
            for walking in (False, True):
                case_id = f"{form}_{direction}_{'walk' if walking else 'stand'}"
                records.append({"record": "case", "case_id": case_id, "kind": "pose", "form": form,
                                "direction": direction, "requested_walking": walking,
                                "animation": expected_animation(form, direction, walking)})
    return records


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-player-status"), "godot-native-player-status")
    validate_semantics(guest)
    validate_semantics(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal player-status fixture was rejected: " + message)
    native["stone_3_walk"]["animation"] = 12
    detected, message = compare(guest, native)
    if detected or "stone_3_walk.animation" not in message:
        raise OracleError("Stone pose mutation was not identified")
    try:
        index(fixture("godot-native-player-status")[:-1], "godot-native-player-status")
    except OracleError:
        pass
    else:
        raise OracleError("incomplete 28/29 native matrix was accepted")
    print("player-status comparator selftest: equal matrix accepted; Stone mutation and 28/29 rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    try:
        return selftest() if args.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError) as exc:
        print(f"player-status consequence oracle FAILED: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
