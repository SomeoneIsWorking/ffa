#!/usr/bin/env python3
"""Compare FFA's live startup routine with the shipping Godot new-game state owner."""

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
SCRATCH = REPO / "scratch" / "tests" / "new-game-state-oracle"
GUEST = SCRATCH / "guest.json"
NATIVE = SCRATCH / "native.json"
SCHEMA = "ffa.new-game-state/v2"
INVENTORY_LENGTHS = {
    "item_amounts": 16,
    "known_magic": 8,
    "equipment_powers": 12,
    "items": 16,
    "magic": 8,
    "equipment": 12,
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


def load_observation(path: pathlib.Path, producer: str) -> dict[str, Any]:
    if not path.is_file():
        raise OracleError(f"missing observation {path}")
    try:
        value = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=reject_duplicate_keys)
    except (json.JSONDecodeError, OracleError) as exc:
        raise OracleError(f"{path}: {exc}") from exc
    if not isinstance(value, dict) or value.get("schema") != SCHEMA or value.get("producer") != producer:
        raise OracleError(f"{path}: expected one {SCHEMA} object from {producer}")
    validate_denominators(value, producer)
    return value


def validate_denominators(value: dict[str, Any], producer: str) -> None:
    inventory = value.get("inventory")
    if not isinstance(inventory, dict) or set(inventory) != set(INVENTORY_LENGTHS):
        raise OracleError(f"{producer} inventory does not name all six startup ranges")
    for name, expected_length in INVENTORY_LENGTHS.items():
        values = inventory[name]
        if not isinstance(values, list) or len(values) != expected_length:
            raise OracleError(
                f"{producer} inventory range {name} covers {len(values) if isinstance(values, list) else 0}/"
                f"{expected_length} bytes"
            )
        if any(type(item) is not int or item != 0 for item in values):
            raise OracleError(f"{producer} inventory range {name} is not completely empty")
    for name in ("equipped_raw", "equipped_powers_raw"):
        values = value.get(name)
        if not isinstance(values, list) or len(values) != 6:
            raise OracleError(f"{producer} {name} covers {len(values) if isinstance(values, list) else 0}/6 bytes")
    script_flags = value.get("script_flags")
    if not isinstance(script_flags, list) or len(script_flags) != 16:
        raise OracleError(f"{producer} script flags cover {len(script_flags) if isinstance(script_flags, list) else 0}/16 bytes")
    if any(type(flag) is not int or flag != 0 for flag in script_flags):
        raise OracleError(f"{producer} script flags are not completely clear")


def comparable(value: dict[str, Any]) -> dict[str, Any]:
    return {key: entry for key, entry in value.items() if key not in {"producer", "rom_sha1"}}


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


def compare(guest: dict[str, Any], native: dict[str, Any]) -> tuple[bool, str]:
    difference = first_difference(comparable(guest), comparable(native))
    if not difference:
        return True, ""
    path, expected, actual = difference
    return False, f"{path}: guest={expected!r} native={actual!r}"


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / "ffa-new-game-state-oracle"
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    godot = find_godot()
    if godot is None:
        raise OracleError("Godot 4 executable not found; set GODOT_BIN or install the platform package")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", "ffa-new-game-state-oracle"])
    if not executable.is_file():
        raise OracleError(f"build did not produce {executable}")
    run([REPO / "scripts" / "build-rom.sh"])
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run(
        [
            godot,
            "--headless",
            "--path",
            REPO,
            "--script",
            "res://godot/game/new_game_state_oracle_runner.gd",
            "--",
            "--out",
            NATIVE,
        ]
    )
    guest = load_observation(GUEST, "sameboy-byte-identical-guest")
    native = load_observation(NATIVE, "godot-native-new-game-state")
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("new-game state divergence: " + message)
    mutation = copy.deepcopy(native)
    mutation["script_flags"][0] = 1
    detected, mutation_message = compare(guest, mutation)
    if detected:
        raise OracleError("mutation selftest failed: set native script flag was accepted")
    denominator = sum(INVENTORY_LENGTHS.values()) + 12
    print(f"New-game state oracle: {denominator}/{denominator} inventory/equipped bytes, 16 script flags, and all scalar fields exact")
    print(f"mutation selftest: rejected set script flag ({mutation_message})")
    return 0


def fixture() -> dict[str, Any]:
    inventory = {name: [0] * length for name, length in INVENTORY_LENGTHS.items()}
    return {
        "schema": SCHEMA,
        "producer": "sameboy-byte-identical-guest",
        "rom_sha1": "fixture",
        "inventory": inventory,
        "equipped_raw": [1, 39, 175, 17, 176, 28],
        "equipped_powers_raw": [4, 2, 6, 2, 6, 0],
        "vitals": {"current_hp": 19, "max_hp": 19, "current_mana": 6, "max_mana": 6},
        "stats": {"stamina": 2, "power": 2, "wisdom": 2, "will": 2},
        "progression": {"level": 1, "experience": 0, "next_experience": 16, "money": 50},
        "script_flags": [0] * 16,
        "status": 0,
        "will_charge": 1,
        "total_ap": 6,
        "total_dp": 6,
    }


def selftest() -> int:
    guest = fixture()
    native = copy.deepcopy(guest)
    native["producer"] = "godot-native-new-game-state"
    native.pop("rom_sha1")
    validate_denominators(guest, "guest fixture")
    validate_denominators(native, "native fixture")
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal fixture was rejected: " + message)
    native["script_flags"][0] = 1
    detected, message = compare(guest, native)
    if detected or "script_flags[0]" not in message:
        raise OracleError("set script flag was not identified")
    truncated = fixture()
    truncated["inventory"]["items"].pop()
    try:
        validate_denominators(truncated, "truncated fixture")
    except OracleError:
        pass
    else:
        raise OracleError("truncated inventory denominator was accepted")
    print("New-game state oracle selftest: exact state accepted; set script flag and 15/16 items rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError) as exc:
        print(f"new-game state oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
