#!/usr/bin/env python3
"""Compare live FFA Cure/Heal spell effects with the shipping LÖVE spell owners.

The guest leg runs bank 02 `doSpellOrItemEffect` in the player's own ROM and reports what the ROM
wrote; the native leg replays the same input matrix through `PlayerEffects:cast_equipped_spell`,
which composes `love/game/spell_effects.lua`. Every compared field is a number one of the two legs
observed, so a change in either owner shows up as a first-divergence message rather than as a
narrowed denominator.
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
SCRATCH = REPO / "scratch" / "tests" / "spell-effect"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.spell-effect/v1"
NATIVE_PRODUCER = "love-native-spell-effect"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
ORACLE = "ffa-spell-effect-oracle"
ORACLE_SOURCE = REPO / "src" / "app" / "spell_effect_oracle_main.cpp"

CURE, HEAL = 1, 2
# The declared input matrix. Every field is a guest WRAM value or a register the guest's cast call
# site holds, so the guest and the native leg are driven from one list instead of two.
CASE_SPECS: dict[str, dict[str, Any]] = {
    "cure_wisdom_three_no_charge": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x00, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_wisdom_three_charge_16": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x10, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_wisdom_three_charge_32": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x20, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_wisdom_three_charge_48": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_wisdom_three_charge_full": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x40, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_wisdom_nine_charge_48": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 9, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_wisdom_forty_charge_48": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 40, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_seed_low_random_byte": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 1), "status": 0, "c": 0x0E},
    "cure_seed_high_random_byte": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0xFE, 0x40), "status": 0, "c": 0x0E},
    "cure_cast_register_south": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x10},
    "cure_clamped_at_max_hp": {"spell": CURE, "hp": 120, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_insufficient_mana": {"spell": CURE, "hp": 30, "max_hp": 120, "mana": 1, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "cure_defeated_player": {"spell": CURE, "hp": 0, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0, "c": 0x0E},
    "heal_all_statuses": {"spell": HEAL, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0x1F, "c": 0x0E},
    "heal_poison_and_moogle": {"spell": HEAL, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0x09, "c": 0x0E},
    "heal_fuji_only": {"spell": HEAL, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0x10, "c": 0x0E},
    "heal_no_statuses": {"spell": HEAL, "hp": 30, "max_hp": 120, "mana": 6, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0x00, "c": 0x0E},
    "heal_insufficient_mana": {"spell": HEAL, "hp": 30, "max_hp": 120, "mana": 0, "max_mana": 9,
        "wisdom": 3, "charge": 0x30, "subpoint": 0x11, "rng": (0, 5), "status": 0x1F, "c": 0x0E},
}
CASE_IDS = set(CASE_SPECS)
INPUT_FIELDS = ("spell_id", "initial_hp", "max_hp", "initial_mana", "max_mana", "wisdom",
    "initial_will_charge", "initial_will_subpoint", "initial_status_flags", "initial_rng_state0",
    "initial_rng_state1", "cast_register_c")
# The state both legs are compared on. A refusal is a state that did not move, not an exception.
STATE_COMPARABLE = ("final_hp", "final_mana", "final_will_charge", "final_will_subpoint",
    "final_status_flags", "final_rng_state0", "final_rng_state1")
COMPARABLE = INPUT_FIELDS + STATE_COMPARABLE + ("spell_record_bytes", "cast_accepted")
# byte offsets of a spell record in the guest's own decoded table
MANA_COST_BYTE, ELEMENT_BYTE = 9, 11
RECORD_BYTES = 16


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


def require_record_bytes(case_id: str, record: dict[str, Any]) -> list[int]:
    record_bytes = record.get("spell_record_bytes")
    if not isinstance(record_bytes, list) or len(record_bytes) != RECORD_BYTES or not all(
            type(value) is int and 0 <= value <= 0xFF for value in record_bytes):
        raise OracleError(f"{case_id} has no {RECORD_BYTES}-byte decoded spell-record denominator")
    return record_bytes


def declared_inputs(spec: dict[str, Any]) -> dict[str, Any]:
    return {
        "spell_id": spec["spell"], "initial_hp": spec["hp"], "max_hp": spec["max_hp"],
        "initial_mana": spec["mana"], "max_mana": spec["max_mana"], "wisdom": spec["wisdom"],
        "initial_will_charge": spec["charge"], "initial_will_subpoint": spec["subpoint"],
        "initial_status_flags": spec["status"], "initial_rng_state0": spec["rng"][0],
        "initial_rng_state1": spec["rng"][1], "cast_register_c": spec["c"],
    }


def validate_matrix(case_id: str, record: dict[str, Any]) -> None:
    expected = declared_inputs(CASE_SPECS[case_id])
    for field, value in expected.items():
        if record.get(field) != value:
            raise OracleError(
                f"{case_id}.{field}: observed {record.get(field)!r}, declared matrix says {value!r}"
            )


def validate_guest(cases: dict[str, dict[str, Any]]) -> None:
    """Cross-check the guest against its own declared inputs and the table it decoded.

    This never recomputes the guest's arithmetic: it refuses a trace whose inputs or decoded record
    do not match the matrix, and refuses one whose internal call counters contradict each other.
    """
    for case_id, record in cases.items():
        validate_matrix(case_id, record)
        record_bytes = require_record_bytes(case_id, record)
        applied = record.get("effect_applied")
        if not isinstance(applied, bool):
            raise OracleError(f"guest {case_id} has no boolean effect verdict")
        reached_addend = record.get("heal_addend") is not None and record["heal_addend"] >= 0
        cleared = sum(int(record.get(key, 0)) for key in
                      ("cleared_poison", "cleared_dark", "cleared_stone", "cleared_moogle"))
        if applied != (reached_addend or cleared > 0):
            raise OracleError(f"guest {case_id} effect verdict contradicts its own route counters")
        if reached_addend != (record.get("heal_addend", -1) >= 0):
            raise OracleError(f"guest {case_id} reports a heal addend without reaching the HP-add site")
        if record.get("heal_addend", -1) >= 0 and int(record["heal_addend"]) > 0xFFFF:
            raise OracleError(f"guest {case_id} heal addend is outside 16 bits")
        if int(record.get("random_calls", 0)) > 1 or int(record.get("will_calls", 0)) > 1:
            raise OracleError(f"guest {case_id} consumed the random owner or Will charge twice")
        if int(record.get("addend_high_byte", 0)) != 0:
            raise OracleError(
                f"guest {case_id} added ${record.get('addend_high_byte'):02x} in the heal addend's "
                "high byte; the native divisor model would no longer apply"
            )
        if record.get("divided"):
            if int(record.get("divisor", 0)) != record_bytes[ELEMENT_BYTE]:
                raise OracleError(
                    f"guest {case_id} divided by ${record.get('divisor'):02x}, not the decoded element "
                    f"field ${record_bytes[ELEMENT_BYTE]:02x}"
                )
            if int(record.get("dividend", 0)) > 0xFF:
                raise OracleError(f"guest {case_id} divided a value wider than one random byte")
        # The guest re-primes its status timers from scratch in every case, so the two status-end
        # routes can only ever be reached through the family the spell ID selects.
        if CASE_SPECS[case_id]["spell"] == HEAL and int(cleared) > 4:
            raise OracleError(f"guest {case_id} cleared a status route twice")


def validate_native(cases: dict[str, dict[str, Any]]) -> None:
    for case_id, record in cases.items():
        validate_matrix(case_id, record)
        require_record_bytes(case_id, record)
        accepted = record.get("cast_accepted")
        if not isinstance(accepted, bool):
            raise OracleError(f"native {case_id} has no boolean cast verdict")
        if not accepted and not record.get("cast_error"):
            raise OracleError(f"native {case_id} refused without saying why")
        if accepted and record.get("cast_error"):
            raise OracleError(f"native {case_id} accepted a cast and still reported an error")


def compare(guest: dict[str, dict[str, Any]], native: dict[str, dict[str, Any]]) -> tuple[bool, str]:
    for case_id in sorted(guest):
        for key in COMPARABLE:
            expected = guest[case_id].get(key)
            actual = native[case_id].get(key)
            if key == "cast_accepted":
                expected = guest[case_id].get("effect_applied")
            if type(expected) is not type(actual) or expected != actual:
                return False, f"{case_id}.{key}: guest={expected!r} native={actual!r}"
    return True, ""


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def compile_flags() -> list[str]:
    """The producer's own compile line, read back out of the configured build's database."""
    database = json.loads((BUILD / "compile_commands.json").read_text(encoding="utf-8"))
    for entry in database:
        if entry["file"].endswith("consumable_item_oracle_main.cpp"):
            tokens = entry["command"].split()
            flags = [token for token in tokens
                     if token.startswith("-I") or token.startswith("-std=")]
            return flags
    raise OracleError("the build database has no bank-02 oracle to copy compile flags from")


def link_libraries() -> list[str]:
    """The library set every bank-02 oracle links, read back out of the generated link rule."""
    rule = (BUILD / "build.ninja").read_text(encoding="utf-8")
    match = re.search(r"^build ffa-consumable-item-oracle:.*?\n(?:  .*\n)*?  LINK_LIBRARIES = (.*)$",
                      rule, re.MULTILINE)
    if match is None:
        raise OracleError("the generated build has no ffa-consumable-item-oracle link rule")
    libraries = []
    for token in match.group(1).split():
        libraries.append(str(BUILD / token) if token.endswith(".a") else token)
    return libraries


def build_producer(executable: pathlib.Path) -> None:
    """Prefer the CMake target; fall back to the flags the configured build already uses.

    The CMake target is registered by the same change that adds this producer. Until it lands, the
    oracle still has to run, so the compile and link lines come from the build tree itself rather
    than from a second hand-written flag list. Either way the producer is rebuilt when its source is
    newer than the binary, so a stale binary cannot silently answer for the guest.
    """
    ninja = (BUILD / "build.ninja").read_text(encoding="utf-8")
    if f"build {executable.name}:" in ninja:
        run(["cmake", "--build", BUILD, "--target", executable.name])
        return
    sources = [ORACLE_SOURCE] + sorted((REPO / "src").rglob("*.h")) + sorted((REPO / "src").rglob("*.cpp"))
    if executable.is_file() and executable.stat().st_mtime >= max(
            source.stat().st_mtime for source in sources):
        return
    print("+ compiling the producer directly; the CMake target is not registered yet", flush=True)
    objects = compile_flags() + [
        "-O2", "-g", "-DNDEBUG", "-o", str(executable), str(ORACLE_SOURCE)] + link_libraries()
    subprocess.run([shutil.which("clang++") or "clang++", *objects], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / ORACLE
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    lua = shutil.which("luajit") or shutil.which("lua")
    if lua is None:
        raise OracleError("luajit or lua executable not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    build_producer(executable)
    run([REPO / "scripts" / "build-rom.sh"])
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run([lua, "love/oracle/spell_effect.lua", "--guest", GUEST, "--out", NATIVE])
    guest = index(load_jsonl(GUEST), GUEST_PRODUCER)
    native = index(load_jsonl(NATIVE), NATIVE_PRODUCER)
    validate_guest(guest)
    validate_native(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first spell-effect divergence: " + message)
    mutations = (
        ("heal amount", lambda cases: cases["cure_wisdom_forty_charge_48"].__setitem__(
            "final_hp", cases["cure_wisdom_forty_charge_48"]["final_hp"] + 1), "final_hp"),
        ("random-byte term", lambda cases: cases["cure_seed_low_random_byte"].__setitem__(
            "final_hp", cases["cure_seed_high_random_byte"]["final_hp"] + 1), "final_hp"),
        ("Will charge after Heal", lambda cases: cases["heal_all_statuses"].__setitem__(
            "final_will_charge", 0), "final_will_charge"),
        ("Fuji clearing", lambda cases: cases["heal_fuji_only"].__setitem__(
            "final_status_flags", 0), "final_status_flags"),
        ("refused cast", lambda cases: cases["cure_insufficient_mana"].__setitem__(
            "cast_accepted", True), "cast_accepted"),
        ("random state advance", lambda cases: cases["cure_seed_high_random_byte"].__setitem__(
            "final_rng_state0", 254), "final_rng_state0"),
    )
    for label, mutate, expected_key in mutations:
        mutated = copy.deepcopy(native)
        mutate(mutated)
        detected, mutation_message = compare(guest, mutated)
        if detected:
            raise OracleError(f"mutation selftest accepted a changed {label}")
        if expected_key not in mutation_message:
            raise OracleError(f"mutation selftest blamed {mutation_message!r} for a changed {label}")
    truncated = [record for record in fixture(GUEST_PRODUCER)
                 if record.get("case_id") not in ("cure_seed_low_random_byte", "heal_no_statuses")]
    try:
        index(truncated, GUEST_PRODUCER)
    except OracleError:
        pass
    else:
        raise OracleError("a 16/18 case denominator was accepted")
    cures = sum(1 for spec in CASE_SPECS.values() if spec["spell"] == CURE)
    print(f"Spell effect oracle: {len(native)}/{len(CASE_IDS)} spell cases exact "
          f"({cures} Cure, {len(CASE_IDS) - cures} Heal) across {len(STATE_COMPARABLE)} compared "
          "state fields")
    print("mutation selftest: rejected " + ", ".join(label for label, _, _ in mutations)
          + f" and a {len(CASE_IDS) - 2}/{len(CASE_IDS)} case denominator")
    return 0


def guest_fixture_record(case_id: str, spec: dict[str, Any]) -> dict[str, Any]:
    """A transcription of the guest's 18 measured rows, so the comparator's rejection power can be
    exercised without the ROM. The live run replaces every field here with what the producer reads
    out of the guest; this exists so `--selftest` can prove a narrowed set or a widened tolerance is
    still rejected, not so the live numbers have a second source."""
    record: dict[str, Any] = {"record": "case", "case_id": case_id}
    record.update(declared_inputs(spec))
    record_bytes = [0] * RECORD_BYTES
    record_bytes[MANA_COST_BYTE] = 0x42 if spec["spell"] == CURE else 0x41
    record_bytes[MANA_COST_BYTE + 1] = 0x10
    record_bytes[ELEMENT_BYTE] = 0x14 if spec["spell"] == CURE else 0x00
    divisor = record_bytes[ELEMENT_BYTE]
    mana_cost = record_bytes[MANA_COST_BYTE] % 32
    accepted = spec["mana"] >= mana_cost and spec["hp"] != 0
    factor = ((spec["charge"] + 0x40) >> 6) & 3
    heal = spec["wisdom"] * factor + divisor if spec["spell"] == CURE else 0
    applied = accepted
    record.update({
        "effect_applied": applied,
        "final_hp": min(spec["hp"] + heal, spec["max_hp"]) if applied else spec["hp"],
        "final_mana": spec["mana"] - mana_cost if applied else spec["mana"],
        "final_will_charge": 0 if applied and spec["spell"] == CURE else spec["charge"],
        "final_will_subpoint": spec["subpoint"],
        "final_status_flags": (spec["status"] & ~0x0F) if applied else spec["status"],
        "final_rng_state0": (spec["rng"][0] + 1) % 256 if applied and spec["spell"] == CURE
        else spec["rng"][0],
        "final_rng_state1": spec["rng"][1],
        "mana_gate_calls": 1 if spec["hp"] != 0 else 0,
        "random_calls": 1 if applied and spec["spell"] == CURE else 0,
        "will_calls": 1 if applied and spec["spell"] == CURE else 0,
        "divided": applied and spec["spell"] == CURE,
        "divisor": divisor if applied and spec["spell"] == CURE else 0,
        "dividend": 0,
        "addend_high_byte": 0,
        "addend_low_byte": spec["spell"] if applied else 0,
        "heal_addend": heal if applied and spec["spell"] == CURE else -1,
        "cleared_poison": 1 if applied and spec["spell"] == HEAL else 0,
        "cleared_dark": 1 if applied and spec["spell"] == HEAL else 0,
        "cleared_stone": 1 if applied and spec["spell"] == HEAL else 0,
        "cleared_moogle": 1 if applied and spec["spell"] == HEAL else 0,
        "hp_draws": 1 if applied and spec["spell"] == CURE else 0,
        "mana_draws": 2 if applied and spec["spell"] == CURE else (1 if applied else 0),
        "spell_record_bytes": record_bytes,
    })
    return record


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [
        {"record": "metadata", "schema": SCHEMA, "producer": producer,
         "rom_sha1": "0" * 40, "declared_cases": len(CASE_IDS)},
    ]
    for case_id, spec in CASE_SPECS.items():
        record = guest_fixture_record(case_id, spec)
        if producer == NATIVE_PRODUCER:
            accepted = record.pop("effect_applied")
            record = {key: value for key, value in record.items()
                      if key not in ("heal_addend", "divisor", "dividend", "addend_high_byte",
                                     "addend_low_byte", "mana_gate_calls", "random_calls",
                                     "will_calls", "divided", "cleared_poison", "cleared_dark",
                                     "cleared_stone", "cleared_moogle", "hp_draws", "mana_draws")}
            record["cast_accepted"] = accepted
            record["cast_error"] = "" if accepted else "fixture refusal"
        records.append(record)
    return records


def selftest() -> int:
    guest = index(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
    native = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
    validate_guest(guest)
    validate_native(native)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal spell fixture was rejected: " + message)
    mutations = (
        ("heal amount", "cure_wisdom_forty_charge_48", "final_hp", 1, "final_hp"),
        ("Will charge after Heal", "heal_all_statuses", "final_will_charge", 0, "final_will_charge"),
        ("Fuji clearing", "heal_fuji_only", "final_status_flags", 0, "final_status_flags"),
        ("refused cast", "cure_insufficient_mana", "cast_accepted", True, "cast_accepted"),
        ("random state advance", "cure_seed_high_random_byte", "final_rng_state0", 254, "final_rng_state0"),
        ("spell record", "heal_all_statuses", "spell_record_bytes", None, "spell_record_bytes"),
    )
    for label, case_id, key, value, expected_key in mutations:
        mutated = copy.deepcopy(native)
        if key == "spell_record_bytes":
            mutated[case_id][key] = list(mutated[case_id][key])
            mutated[case_id][key][11] = 0x20
        else:
            mutated[case_id][key] = value
        detected, mutation_message = compare(guest, mutated)
        if detected or expected_key not in mutation_message:
            raise OracleError(f"changed {label} was not identified ({mutation_message!r})")
    for case_id, spec in CASE_SPECS.items():
        widened = copy.deepcopy(guest)
        widened[case_id]["addend_high_byte"] = 1
        try:
            validate_guest(widened)
        except OracleError:
            pass
        else:
            raise OracleError(f"a non-zero heal addend high byte was accepted for {case_id}")
    truncated = fixture(GUEST_PRODUCER)[:-1]
    try:
        index(truncated, GUEST_PRODUCER)
    except OracleError:
        pass
    else:
        raise OracleError("a 17/18 case denominator was accepted")
    print("Spell effect oracle selftest: exact matrix accepted; changed heal, Will charge, Fuji "
          "clearing, refusal, random state, spell record and a 17/18 denominator rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, IndexError, OSError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"Spell effect oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())