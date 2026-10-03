#!/usr/bin/env python3
"""Compare FFA's guest new-game state with the canonical LÖVE new-game owner."""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import pathlib
import shutil
import subprocess
from typing import Any


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
SCRATCH = REPO / "scratch" / "tests" / "new-game-state-oracle"
GUEST = SCRATCH / "guest.json"
NATIVE = SCRATCH / "native.json"
# build-rom.sh has just proved this build byte-identical to the ROM the guest producer ran, so hashing
# it here is what makes the guest's own rom_sha1 a checked identity instead of a claim.
ROM_IMAGE = REPO / "third_party" / "FFA-Disassembly" / "rom.gb"
SCHEMA = "ffa.new-game-state/v2"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-new-game-state"
# loop_4 strips the multi-use bit with the source's own `and $7f` before indexing the equipment table.
MULTI_USE_FLAG = 0x80
ID_MASK = 0x7F
# The guest's own bounded reads, in its read order. Their lengths are the routine's array extents:
# 16 item slots, 8 known spells, 12 equipment slots, 16/8/12 carried slots and two six-byte equipped
# regions, which is the 84-byte denominator the retired instrument reported.
BOUNDED_FIELDS = (
    ("inventory", "item_amounts", 16),
    ("inventory", "known_magic", 8),
    ("inventory", "equipment_powers", 12),
    ("inventory", "items", 16),
    ("inventory", "magic", 8),
    ("inventory", "equipment", 12),
    (None, "equipped_raw", 6),
    (None, "equipped_powers_raw", 6),
)
SCRIPT_FLAG_BYTES = 16
INVENTORY_FIELDS = tuple(field for group, field, _ in BOUNDED_FIELDS if group == "inventory")
SCALARS = (
    ("vitals", "current_hp"), ("vitals", "max_hp"), ("vitals", "current_mana"), ("vitals", "max_mana"),
    ("stats", "stamina"), ("stats", "power"), ("stats", "wisdom"), ("stats", "will"),
    ("progression", "level"), ("progression", "experience"), ("progression", "next_experience"),
    ("progression", "money"), (None, "status"), (None, "will_charge"), (None, "total_ap"),
    (None, "total_dp"),
)
TOP_LEVEL = (
    "schema", "producer", "rom_sha1", "inventory", "script_flags", "equipped_raw",
    "equipped_powers_raw", "vitals", "stats", "progression", "status", "will_charge", "total_ap",
    "total_dp",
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


def load_trace(path: pathlib.Path, producer: str) -> dict[str, Any]:
    if not path.is_file():
        raise OracleError(f"missing trace {path}")
    text = path.read_text(encoding="utf-8").strip()
    if not text:
        raise OracleError(f"{path}: empty trace; VERIFIED NOTHING")
    try:
        value = json.loads(text, object_pairs_hook=reject_duplicate_keys)
    except (json.JSONDecodeError, OracleError) as exc:
        raise OracleError(f"{path}: {exc}") from exc
    if not isinstance(value, dict):
        raise OracleError(f"{path}: expected one JSON object")
    if value.get("schema") != SCHEMA or value.get("producer") != producer:
        raise OracleError(f"{path}: expected one {SCHEMA} {producer} object")
    require_fields(value, str(path))
    return value


def require_fields(value: dict[str, Any], label: str) -> None:
    """Every represented field must be present: an absent field is an uncompared field."""
    missing = sorted(set(TOP_LEVEL) - value.keys())
    if missing:
        raise OracleError(f"{label}: missing fields {missing}")
    extra = sorted(value.keys() - set(TOP_LEVEL))
    if extra:
        raise OracleError(f"{label}: carries unrepresented fields {extra}")


def is_byte(value: Any) -> bool:
    return type(value) is int and 0 <= value <= 0xFF


def byte_array(value: Any, length: int, label: str) -> list[int]:
    if not isinstance(value, list) or len(value) != length or not all(is_byte(item) for item in value):
        raise OracleError(f"{label} is not {length} unsigned bytes")
    return value


def container(value: Any, keys: tuple[str, ...], label: str) -> dict[str, Any]:
    if not isinstance(value, dict) or sorted(value.keys()) != sorted(keys):
        raise OracleError(f"{label} does not carry exactly {sorted(keys)}")
    return value


def validate(record: dict[str, Any], producer: str) -> None:
    """Refuse a trace whose own bytes and scalars are not the new-game state it claims to be."""
    container(record["inventory"], INVENTORY_FIELDS, f"{producer} inventory")
    for group, field, length in BOUNDED_FIELDS:
        label = f"{producer} {group + '.' if group else ''}{field}"
        byte_array(record[group][field] if group else record[field], length, label)
    byte_array(record["script_flags"], SCRIPT_FLAG_BYTES, f"{producer} script_flags")
    container(record["vitals"], ("current_hp", "max_hp", "current_mana", "max_mana"),
        f"{producer} vitals")
    container(record["stats"], ("stamina", "power", "wisdom", "will"), f"{producer} stats")
    container(record["progression"], ("level", "experience", "next_experience", "money"),
        f"{producer} progression")
    for group, field in SCALARS:
        value = record[group][field] if group else record[field]
        if type(value) is not int or value < 0:
            raise OracleError(f"{producer} {group + '.' if group else ''}{field} is not a "
                              f"non-negative integer")
    if record["vitals"]["current_hp"] > record["vitals"]["max_hp"] \
            or record["vitals"]["current_mana"] > record["vitals"]["max_mana"]:
        raise OracleError(f"{producer} reports current HP/mana above its maximum")
    if record["progression"]["next_experience"] <= record["progression"]["experience"]:
        raise OracleError(f"{producer} reports a next-XP threshold at or below its own XP")
    if any(flag != 0 for flag in record["script_flags"]):
        raise OracleError(f"{producer} reports a set script flag in a new game")
    # loop_4 fills the six wEquippedWeaponPower bytes, then calulateAPDP overwrites the two unnamed
    # ones with the totals it just computed from the four named powers and the two stats.
    powers = record["equipped_powers_raw"]
    if powers[2] != record["total_ap"] or powers[4] != record["total_dp"]:
        raise OracleError(f"{producer} equipped powers {powers} do not carry the totals "
                          f"{record['total_ap']}/{record['total_dp']} in the unnamed slots")
    expected_ap = record["stats"]["power"] + powers[0]
    expected_dp = record["stats"]["stamina"] + powers[1] + powers[3]
    if (record["total_ap"], record["total_dp"]) != (expected_ap, expected_dp):
        raise OracleError(f"{producer} AP/DP {record['total_ap']}/{record['total_dp']} contradicts "
                          f"its own stats and equipment powers ({expected_ap}/{expected_dp})")
    # The two unnamed equipped slots are not equipment IDs: they carry the multi-use flag and neither
    # masks onto one of the four records the region names.
    raw = record["equipped_raw"]
    named = {raw[0], raw[1], raw[3], raw[5]}
    for slot in (2, 4):
        if not raw[slot] & MULTI_USE_FLAG or raw[slot] & ID_MASK in named:
            raise OracleError(f"{producer} equipped byte {slot} (${raw[slot]:02x}) is not an "
                              f"unnamed multi-use slot")


def compare(guest: dict[str, Any], native: dict[str, Any]) -> tuple[int, int, int, str]:
    """Compare every bounded byte and every represented scalar; return the three denominators."""
    bytes_exact = 0
    bytes_total = 0
    for group, field, length in BOUNDED_FIELDS:
        expected = guest[group][field] if group else guest[field]
        actual = native[group][field] if group else native[field]
        bytes_total += length
        for index, (left, right) in enumerate(zip(expected, actual)):
            if type(left) is not type(right) or left != right:
                return bytes_exact, bytes_total, 0, \
                    f"{group + '.' if group else ''}{field}[{index}]: guest={left!r} native={right!r}"
            bytes_exact += 1
    flags_exact = 0
    for index, (left, right) in enumerate(zip(guest["script_flags"], native["script_flags"])):
        if type(left) is not type(right) or left != right:
            return bytes_exact, bytes_total, flags_exact, \
                f"script_flags[{index}]: guest={left!r} native={right!r}"
        flags_exact += 1
    scalars_exact = 0
    for group, field in SCALARS:
        expected = guest[group][field] if group else guest[field]
        actual = native[group][field] if group else native[field]
        if type(expected) is not type(actual) or expected != actual:
            return bytes_exact, bytes_total, flags_exact, \
                f"{group + '.' if group else ''}{field}: guest={expected!r} native={actual!r}"
        scalars_exact += 1
    return bytes_exact, bytes_total, flags_exact, ""


def total_scalars() -> int:
    return len(SCALARS)


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def rom_digest() -> str:
    if not ROM_IMAGE.is_file():
        raise OracleError(f"missing {ROM_IMAGE}; run scripts/build-rom.sh first")
    return hashlib.sha1(ROM_IMAGE.read_bytes()).hexdigest()


def run_live() -> int:
    executable = BUILD / "ffa-new-game-state-oracle"
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    lua = shutil.which("luajit") or shutil.which("lua")
    if lua is None:
        raise OracleError("luajit or lua executable not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", executable.name])
    run([REPO / "scripts" / "build-rom.sh"])
    digest = rom_digest()
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run([lua, "love/oracle/new_game_state.lua", "--guest", GUEST, "--out", NATIVE])
    guest, native = load_trace(GUEST, GUEST_PRODUCER), load_trace(NATIVE, NATIVE_PRODUCER)
    if guest["rom_sha1"] != digest:
        raise OracleError(f"guest ran ROM {guest['rom_sha1']}, not the byte-identical image {digest}")
    if native["rom_sha1"] != digest:
        raise OracleError(f"native leg reports ROM {native['rom_sha1']}, not {digest}")
    validate(guest, GUEST_PRODUCER)
    validate(native, NATIVE_PRODUCER)
    bounded_exact, bounded_total, flags_exact, message = compare(guest, native)
    if message:
        raise OracleError("first new-game divergence: " + message)

    # The live set-flag mutation: one cleared script flag is the one byte a new game must never hold,
    # so flipping bit 0 of wScriptFlags has to be rejected.
    mutation = copy.deepcopy(native)
    mutation["script_flags"][0] |= 0x01
    _, _, _, mutation_message = compare(guest, mutation)
    if not mutation_message:
        raise OracleError("mutation selftest accepted a set new-game script flag")
    totals = copy.deepcopy(native)
    totals["total_ap"] += 1
    _, _, _, totals_message = compare(guest, totals)
    if not totals_message:
        raise OracleError("mutation selftest accepted a changed AP total")
    powers = copy.deepcopy(native)
    powers["equipped_powers_raw"][0] += 1
    _, _, _, powers_message = compare(guest, powers)
    if not powers_message:
        raise OracleError("mutation selftest accepted a changed equipped power")

    print(f"New game state oracle: ROM {digest}")
    print(f"New game state oracle: {bounded_exact}/{bounded_total} bounded inventory/equipped bytes, "
          f"{flags_exact}/{SCRIPT_FLAG_BYTES} script-flag bytes and {total_scalars()}/{total_scalars()}"
          " scalars exact")
    print(f"mutation selftests: rejected a set script flag ({mutation_message}), a changed AP total "
          f"({totals_message}) and a changed equipped power ({powers_message})")
    return 0


def fixture(producer: str) -> dict[str, Any]:
    """The one new game both legs must agree on, used by --selftest without a build or a ROM."""
    zeros = lambda length: [0] * length
    return {
        "schema": SCHEMA, "producer": producer,
        "rom_sha1": "8b93c55ee2660c60cf86dd70058f96ace98782c8",
        "inventory": {"item_amounts": zeros(16), "known_magic": zeros(8),
                      "equipment_powers": zeros(12), "items": zeros(16), "magic": zeros(8),
                      "equipment": zeros(12)},
        "script_flags": zeros(SCRIPT_FLAG_BYTES),
        "equipped_raw": [1, 39, 175, 17, 176, 28],
        "equipped_powers_raw": [4, 2, 6, 2, 6, 0],
        "vitals": {"current_hp": 19, "max_hp": 19, "current_mana": 6, "max_mana": 6},
        "stats": {"stamina": 2, "power": 2, "wisdom": 2, "will": 2},
        "progression": {"level": 1, "experience": 0, "next_experience": 16, "money": 50},
        "status": 0, "will_charge": 1, "total_ap": 6, "total_dp": 6,
    }


def rejects(document: Any, producer: str) -> str:
    try:
        validate(document, producer)
    except OracleError as exc:
        return str(exc)
    return ""


def selftest() -> int:
    guest, native = fixture(GUEST_PRODUCER), fixture(NATIVE_PRODUCER)
    validate(guest, GUEST_PRODUCER)
    validate(native, NATIVE_PRODUCER)
    exact, total, flags, message = compare(guest, native)
    if message or (exact, total, flags) != (84, 84, SCRIPT_FLAG_BYTES):
        raise OracleError("equal new-game fixture was rejected: " + message)
    set_flag = copy.deepcopy(native)
    set_flag["script_flags"][0] |= 0x01
    if not rejects(set_flag, NATIVE_PRODUCER):
        raise OracleError("a native trace with a set script flag was accepted")
    if compare(guest, set_flag)[3] == "":
        raise OracleError("a set script flag was not identified as a divergence")
    for mutate, label in (
        (lambda d: d["script_flags"].__setitem__(9, 0x80), "script_flags[9]"),
        (lambda d: d["equipped_raw"].__setitem__(2, 0x27), "equipped_raw[2]"),
        (lambda d: d["equipped_powers_raw"].__setitem__(5, 1), "equipped_powers_raw[5]"),
        (lambda d: d["progression"].__setitem__("next_experience", 32), "progression.next_experience"),
        (lambda d: d["vitals"].__setitem__("max_hp", 20), "vitals.max_hp"),
        (lambda d: d.__setitem__("will_charge", 2), "will_charge"),
    ):
        mutated = copy.deepcopy(native)
        mutate(mutated)
        if label not in compare(guest, mutated)[3]:
            raise OracleError(f"a changed {label} was not identified")
    truncated = copy.deepcopy(native)
    truncated["inventory"]["items"] = truncated["inventory"]["items"][:-1]
    if not rejects(truncated, NATIVE_PRODUCER):
        raise OracleError("a 15-byte item inventory was accepted")
    contradicted = copy.deepcopy(guest)
    contradicted["total_dp"] = 9
    if not rejects(contradicted, GUEST_PRODUCER):
        raise OracleError("a guest DP that contradicts its own stats and powers was accepted")
    named_gap = copy.deepcopy(guest)
    named_gap["equipped_raw"][2] = 0x81
    if not rejects(named_gap, GUEST_PRODUCER):
        raise OracleError("a guest whose unnamed equipped slot names equipment was accepted")
    duplicate = json.dumps(guest)
    try:
        json.loads(duplicate[:-1] + ', "status": 0}', object_pairs_hook=reject_duplicate_keys)
    except OracleError:
        pass
    else:
        raise OracleError("a duplicate JSON key was accepted")
    try:
        json.loads(duplicate[:-1], object_pairs_hook=reject_duplicate_keys)
    except json.JSONDecodeError:
        pass
    else:
        raise OracleError("a truncated trace was accepted")
    try:
        broken = copy.deepcopy(native)
        del broken["total_dp"]
        require_fields(broken, NATIVE_PRODUCER)
    except OracleError:
        pass
    else:
        raise OracleError("a trace missing a represented field was accepted")
    try:
        extra_field = copy.deepcopy(native)
        extra_field["equipped_item"] = 0x80
        require_fields(extra_field, NATIVE_PRODUCER)
    except OracleError:
        pass
    else:
        raise OracleError("a trace with an unrepresented field was accepted")
    print("New game state oracle selftest: exact fixture accepted; set script flag, changed equipped "
          "bytes and scalars, 15/16 items, a self-contradicting guest, a named gap slot, a duplicate "
          "key and a truncated trace all rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, TypeError, ValueError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"New game state oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())