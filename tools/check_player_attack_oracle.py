#!/usr/bin/env python3
"""Compare FFA's guest attack-object state machine with the shipping LÖVE attack owners."""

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
SCRATCH = REPO / "scratch" / "tests" / "player-attack-oracle"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
# build-rom.sh has just proved this build byte-identical to the ROM the guest producer ran, so
# hashing it here is what makes the guest's own rom_sha1 a checked identity instead of a claim.
ROM_IMAGE = REPO / "third_party" / "FFA-Disassembly" / "rom.gb"
SCHEMA = "ffa.player-attack/v1"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-player-attack"
CASE_COUNT = 355
TICK_COUNT = 4367
LIFECYCLE_COUNT = 20
TIMER_SAMPLES = 3
LIFECYCLE_PHASES = ("launch", "empty", "waiting", "final-retirement")
LIFECYCLE_DIRECTIONS = (1, 2, 4, 8)
SPECIAL_ATTACK_TICKS = 480
SLOT_COUNT = 7
# Every byte of the bank01 attack frame header the guest reads, plus the fixture's own table.
HEADER_FIELDS = ("object_slot", "stream_index", "stream_pointer", "frame_pointer",
                 "header_speed_ticks", "header_collision_flags", "tile_mapping_pointer")
HEADER_BYTE_FIELDS = ("object_slot", "stream_index", "header_speed_ticks", "header_collision_flags")
HEADER_ADDRESS_FIELDS = ("stream_pointer", "frame_pointer", "tile_mapping_pointer")
# Everything the bank01 functions and the bank00 moveGridlessObject seam write.
SAMPLE_FIELDS = ("active", "function_state", "speed_timer", "direction", "x", "y",
                 "collision_flags", "sprite_direction", "sprite_calls", "tile_collision_calls",
                 "gridless_calls", "program_step")
LIFECYCLE_FIXTURE = ("case_id", "phase", "direction", "collision_succeeds", "animation_type",
                     "stream_index", "frame_pointer", "stream_pointer", "object_slot",
                     "initial_main_state", "initial_functions", "initial_speed_timers",
                     "initial_program_step", "held_buttons", "pressed_buttons")
LIFECYCLE_OBSERVED = ("main_state", "functions", "speed_timers", "program_step",
                      "dispatcher_calls", "tile_collision_calls", "sprite_calls")
TIMER_FIELDS = ("ticks", "remaining", "expired")
# The two function states the guest's per-tick loop drives; anything else live is its refusal.
WRAPPING_STATE = 3
STEERING_STATE = 8
LIVE_FUNCTION_STATES = (WRAPPING_STATE, STEERING_STATE)
ICE_ANIMATION_TYPE = 0x1D
STANDING_SWORD_ANIMATION_TYPE = 1
# The frame header's byte 3 names the slot, and both corpus frames name slot 5.
ATTACK_SLOT = 5


class OracleError(RuntimeError):
    pass


def reject_duplicate_keys(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise OracleError(f"duplicate JSON key {key!r}")
        result[key] = value
    return result


class Trace:
    def __init__(self, path: pathlib.Path, producer: str) -> None:
        self.producer = producer
        self.path = path
        self.metadata: dict[str, Any] = {}
        self.cases: dict[str, dict[str, Any]] = {}
        self.ticks: dict[str, list[dict[str, Any]]] = {}
        self.lifecycle: dict[str, dict[str, Any]] = {}
        self.timers: list[dict[str, Any]] = []
        self._load()

    def _load(self) -> None:
        if not self.path.is_file():
            raise OracleError(f"missing trace {self.path}")
        text = self.path.read_text(encoding="utf-8")
        if not text.strip():
            raise OracleError(f"{self.path}: empty trace; VERIFIED NOTHING")
        for line_number, raw in enumerate(text.splitlines(), 1):
            if not raw.strip():
                continue
            try:
                value = json.loads(raw, object_pairs_hook=reject_duplicate_keys)
            except (json.JSONDecodeError, OracleError) as exc:
                raise OracleError(f"{self.path}:{line_number}: {exc}") from exc
            if not isinstance(value, dict) or not isinstance(value.get("record"), str):
                raise OracleError(f"{self.path}:{line_number}: expected an object with a record type")
            kind = value["record"]
            if kind == "metadata":
                if self.metadata:
                    raise OracleError(f"{self.path}:{line_number}: a second metadata record")
                self.metadata = value
            elif kind == "case":
                case_id = value.get("case_id")
                if not isinstance(case_id, str):
                    raise OracleError(f"{self.path}:{line_number}: a case record without a case_id")
                if case_id in self.cases:
                    raise OracleError(f"{self.path}:{line_number}: duplicate case {case_id}")
                self.cases[case_id] = value
                self.ticks[case_id] = []
            elif kind == "tick":
                case_id = value.get("case_id")
                if case_id not in self.ticks:
                    raise OracleError(f"{self.path}:{line_number}: a tick for an unopened case")
                self.ticks[case_id].append(value)
            elif kind == "lifecycle":
                case_id = value.get("case_id")
                if not isinstance(case_id, str) or case_id in self.lifecycle:
                    raise OracleError(f"{self.path}:{line_number}: a bad or duplicate lifecycle row")
                self.lifecycle[case_id] = value
            elif kind == "timer":
                self.timers.append(value)
            else:
                raise OracleError(f"{self.path}:{line_number}: unknown record type {kind!r}")
        if not self.metadata:
            raise OracleError(f"{self.path}: no metadata record; VERIFIED NOTHING")
        if self.metadata.get("schema") != SCHEMA or self.metadata.get("producer") != self.producer:
            raise OracleError(f"{self.path}: expected one {SCHEMA} {self.producer} metadata record")
        # The guest records its 20 ordinary-lifecycle rows inside the metadata record and the LÖVE leg
        # records them as their own rows; index whichever shape arrived so both compare the same way.
        for row in self.metadata.get("ordinary_lifecycle_cases") or []:
            case_id = row.get("case_id")
            if not isinstance(case_id, str) or case_id in self.lifecycle:
                raise OracleError(f"{self.path}: a bad or duplicate lifecycle row in the metadata")
            self.lifecycle[case_id] = row
        require_fields(self.metadata, ("schema", "producer", "rom_sha1", "declared_cases"),
                       self.producer)

    def document(self) -> dict[str, Any]:
        return {"cases": self.cases, "ticks": self.ticks, "lifecycle": self.lifecycle,
                "timers": self.timers}


def require_fields(record: dict[str, Any], keys: tuple[str, ...], producer: str) -> None:
    missing = sorted(set(keys) - record.keys())
    if missing:
        raise OracleError(f"{producer} record is missing fields {missing}")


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


def validate_sample(value: Any, label: str) -> dict[str, Any]:
    container(value, SAMPLE_FIELDS, label)
    if type(value["active"]) is not bool:
        raise OracleError(f"{label}.active is not a boolean")
    for field in ("function_state", "speed_timer", "direction", "x", "y", "collision_flags",
                  "sprite_calls", "tile_collision_calls", "gridless_calls", "program_step"):
        if not is_byte(value[field]):
            raise OracleError(f"{label}.{field} is not an unsigned byte")
    sprite_direction = value["sprite_direction"]
    if type(sprite_direction) is not int or not -1 <= sprite_direction <= 0xFF:
        raise OracleError(f"{label}.sprite_direction is neither -1 nor an unsigned byte")
    if value["function_state"] == 0 and value["active"]:
        raise OracleError(f"{label} is active with no function state")
    if value["function_state"] != 0 and not value["active"]:
        raise OracleError(f"{label} is inactive with function state {value['function_state']}")
    return value


def validate_case(record: dict[str, Any], ticks: list[dict[str, Any]], producer: str) -> None:
    case_id = record["case_id"]
    require_fields(record, HEADER_FIELDS + ("normal_entry", "initial"), f"{producer} case {case_id}")
    for field in HEADER_BYTE_FIELDS:
        if not is_byte(record[field]):
            raise OracleError(f"{producer} case {case_id} field {field} is not an unsigned byte")
    for field in HEADER_ADDRESS_FIELDS:
        value = record[field]
        if type(value) is not int or not 0x4000 <= value <= 0x7FFF:
            raise OracleError(f"{producer} case {case_id} field {field} is {value!r}, not a bank-01 "
                              "address")
    if record["object_slot"] >= SLOT_COUNT:
        raise OracleError(f"{producer} case {case_id} names slot {record['object_slot']}, outside "
                          f"the {SLOT_COUNT}-slot table")
    validate_sample(record["normal_entry"], f"{producer} {case_id}.normal_entry")
    validate_sample(record["initial"], f"{producer} {case_id}.initial")
    for index, tick in enumerate(ticks):
        require_fields(tick, ("case_id", "tick", "input_direction", "sample"),
                       f"{producer} tick {case_id}")
        if tick["tick"] != index or not is_byte(tick["input_direction"]):
            raise OracleError(f"{producer} case {case_id} tick {tick['tick']} is not consecutive")
        validate_sample(tick["sample"], f"{producer} {case_id} tick {index}")


def validate_lifecycle(record: dict[str, Any], producer: str) -> None:
    case_id = record["case_id"]
    require_fields(record, LIFECYCLE_FIXTURE + LIFECYCLE_OBSERVED, f"{producer} lifecycle {case_id}")
    if record["phase"] not in LIFECYCLE_PHASES:
        raise OracleError(f"{producer} lifecycle {case_id} has phase {record['phase']!r}")
    if record["direction"] not in LIFECYCLE_DIRECTIONS:
        raise OracleError(f"{producer} lifecycle {case_id} has direction {record['direction']!r}")
    byte_array(record["initial_functions"], SLOT_COUNT, f"{producer} {case_id}.initial_functions")
    byte_array(record["initial_speed_timers"], SLOT_COUNT, f"{producer} {case_id}.initial_speed_timers")
    byte_array(record["functions"], SLOT_COUNT, f"{producer} {case_id}.functions")
    byte_array(record["speed_timers"], SLOT_COUNT, f"{producer} {case_id}.speed_timers")
    if record["main_state"] not in (0, 2):
        raise OracleError(f"{producer} lifecycle {case_id} main state {record['main_state']!r} is "
                          "neither normal (0) nor attack (2)")
    if record["initial_main_state"] not in (0, 2):
        raise OracleError(f"{producer} lifecycle {case_id} initial main state is not 0 or 2")
    survivors = [index for index, value in enumerate(record["functions"]) if value != 0]
    # gameStateAttack and gameStateNormal.a_or_b_button both leave the attack state only when the
    # dispatcher returned no survivors, so a row whose main state disagrees with its own live slots
    # contradicts itself.
    if (record["main_state"] == 2) != bool(survivors):
        raise OracleError(f"{producer} lifecycle {case_id} main state {record['main_state']} does not "
                          f"follow its own live slots {record['functions']}")
    if record["dispatcher_calls"] not in (0, 1):
        raise OracleError(f"{producer} lifecycle {case_id} ran the dispatcher "
                          f"{record['dispatcher_calls']} times in one frame")


def validate_guest(trace: Trace) -> None:
    """Refuse a guest trace whose own evidence contradicts the state machine it claims to have run."""
    if trace.metadata.get("declared_cases") != len(trace.cases):
        raise OracleError(f"guest declares {trace.metadata.get('declared_cases')}/{len(trace.cases)} cases")
    if trace.metadata.get("special_duration_ticks") != SPECIAL_ATTACK_TICKS:
        raise OracleError(f"guest special attack budget is {trace.metadata.get('special_duration_ticks')}"
                          f"/{SPECIAL_ATTACK_TICKS} ticks")
    for case_id, record in trace.cases.items():
        validate_case(record, trace.ticks[case_id], GUEST_PRODUCER)
        animation_type = record["animation_type"]
        if animation_type not in (ICE_ANIMATION_TYPE, STANDING_SWORD_ANIMATION_TYPE):
            raise OracleError(f"guest case {case_id} uses attack frame type {animation_type!r}")
        if record["object_slot"] != ATTACK_SLOT:
            raise OracleError(f"guest case {case_id} names slot {record['object_slot']}, "
                              f"not the frame header's slot {ATTACK_SLOT}")
        entry = record["normal_entry"]
        accepted = record["entry_collision_succeeds"]
        # The control byte of each corpus frame's first record converts state 1 into the state-3 wrap
        # for the standing full-Will sword and into the state-8 steering for Ice.
        converted = 3 if animation_type == STANDING_SWORD_ANIMATION_TYPE else STEERING_STATE
        expected_state = converted if accepted else 0
        if entry["function_state"] != expected_state:
            raise OracleError(f"guest case {case_id} entered function state {entry['function_state']}, "
                              f"not the {expected_state} its collision verdict implies")
        if (entry["sprite_calls"], entry["tile_collision_calls"], entry["gridless_calls"]) != \
                (1 if accepted else 0, 1, 1):
            raise OracleError(f"guest case {case_id} entry call counts sprite/tile/gridless are "
                              f"{(entry['sprite_calls'], entry['tile_collision_calls'], entry['gridless_calls'])}, "
                              "not the one record application the guest's entry makes")
        if entry["speed_timer"] != record["header_speed_ticks"]:
            raise OracleError(f"guest case {case_id} entered with speed timer {entry['speed_timer']}, "
                              f"not the header speed {record['header_speed_ticks']} its own speed tick "
                              "reloads")
        for tick in trace.ticks[case_id]:
            state = tick["sample"]["function_state"]
            if state not in LIVE_FUNCTION_STATES and state != 0:
                raise OracleError(f"guest case {case_id} tick {tick['tick']} drives function state "
                                  f"{state}, which the guest producer refuses")
    lifecycle = trace.metadata.get("ordinary_lifecycle_cases")
    if not isinstance(lifecycle, list) or len(lifecycle) != LIFECYCLE_COUNT:
        raise OracleError(f"guest carries {len(lifecycle) if isinstance(lifecycle, list) else 0}"
                          f"/{LIFECYCLE_COUNT} ordinary lifecycle rows")
    seen: set[tuple[str, int, bool]] = set()
    for row in lifecycle:
        validate_lifecycle(row, GUEST_PRODUCER)
        key = (row["phase"], row["direction"], bool(row["collision_succeeds"]))
        if key in seen:
            raise OracleError(f"guest duplicates lifecycle phase {key}")
        seen.add(key)
    if len(seen) != LIFECYCLE_COUNT:
        raise OracleError(f"guest lifecycle rows cover {len(seen)}/{LIFECYCLE_COUNT} phases")
    samples = trace.metadata.get("special_timer_samples")
    if not isinstance(samples, list) or len(samples) != TIMER_SAMPLES:
        raise OracleError(f"guest carries {len(samples) if isinstance(samples, list) else 0}"
                          f"/{TIMER_SAMPLES} special timer samples")
    for sample in samples:
        require_fields(sample, TIMER_FIELDS, "guest special timer sample")
        if type(sample["expired"]) is not bool or type(sample["ticks"]) is not int \
                or not 0 <= sample["ticks"] <= SPECIAL_ATTACK_TICKS:
            raise OracleError(f"guest special timer sample at tick {sample['ticks']!r} is malformed")
    # The guest producer records its samples inside the metadata record while the LÖVE leg emits
    # them as timer rows. Point the sample list at those rows so a mutation reaches both views of
    # one sample, exactly as the lifecycle rows are indexed above.
    if not trace.timers:
        trace.timers = [dict(sample, record="timer") for sample in samples]


def validate_native(trace: Trace) -> None:
    if trace.metadata.get("declared_cases") != len(trace.cases):
        raise OracleError(f"native declares {trace.metadata.get('declared_cases')}/{len(trace.cases)} cases")
    for case_id, record in trace.cases.items():
        validate_case(record, trace.ticks[case_id], NATIVE_PRODUCER)
    for case_id, row in trace.lifecycle.items():
        validate_lifecycle(row, NATIVE_PRODUCER)
    if len(trace.timers) != TIMER_SAMPLES:
        raise OracleError(f"native carries {len(trace.timers)}/{TIMER_SAMPLES} special timer samples")
    for sample in trace.timers:
        require_fields(sample, ("case_id",) + TIMER_FIELDS, "native special timer sample")
        if type(sample["expired"]) is not bool or type(sample["ticks"]) is not int \
                or not 0 <= sample["ticks"] <= SPECIAL_ATTACK_TICKS \
                or type(sample["remaining"]) is not int \
                or not 0 <= sample["remaining"] <= SPECIAL_ATTACK_TICKS:
            raise OracleError(f"native special timer sample at tick {sample['ticks']!r} is malformed")


def denominators(guest: Trace, native: Trace) -> tuple[int, int]:
    return (sum(len(rows) for rows in guest.ticks.values()),
            sum(len(rows) for rows in native.ticks.values()))


def document(value: Trace | dict[str, Any]) -> dict[str, Any]:
    """The compared rows of one leg as a plain, mutable document."""
    if isinstance(value, Trace):
        return value.document()
    return value


def compare(guest: Trace | dict[str, Any], native: Trace | dict[str, Any]) -> str:
    """Return the first divergence, or "" when every compared field of every row agrees.

    Both legs are read as plain documents so a mutation can be applied to one and reverted without
    disturbing a validated trace.
    """
    guest, native = document(guest), document(native)
    left_cases, right_cases = guest["cases"], native["cases"]
    if set(left_cases) != set(right_cases):
        missing = sorted(set(left_cases) - set(right_cases))
        extra = sorted(set(right_cases) - set(left_cases))
        return f"case matrix missing={missing[:4]} extra={extra[:4]}"
    for case_id in sorted(left_cases):
        for field in HEADER_FIELDS:
            if left_cases[case_id][field] != right_cases[case_id][field]:
                return (f"{case_id}.{field}: guest={left_cases[case_id][field]!r} "
                        f"native={right_cases[case_id][field]!r}")
        for which in ("normal_entry", "initial"):
            for field in SAMPLE_FIELDS:
                a, b = left_cases[case_id][which][field], right_cases[case_id][which][field]
                if type(a) is not type(b) or a != b:
                    return f"{case_id}.{which}.{field}: guest={a!r} native={b!r}"
        left_ticks, right_ticks = guest["ticks"][case_id], native["ticks"][case_id]
        if len(left_ticks) != len(right_ticks):
            return f"{case_id}: guest has {len(left_ticks)} ticks, native has {len(right_ticks)}"
        for left_tick, right_tick in zip(left_ticks, right_ticks):
            if left_tick["input_direction"] != right_tick["input_direction"]:
                return (f"{case_id} tick {left_tick['tick']}.input_direction: "
                        f"guest={left_tick['input_direction']!r} "
                        f"native={right_tick['input_direction']!r}")
            for field in SAMPLE_FIELDS:
                a, b = left_tick["sample"][field], right_tick["sample"][field]
                if type(a) is not type(b) or a != b:
                    return f"{case_id} tick {left_tick['tick']}.{field}: guest={a!r} native={b!r}"
    left_life, right_life = guest["lifecycle"], native["lifecycle"]
    if set(left_life) != set(right_life):
        return (f"lifecycle rows missing={sorted(set(left_life) - set(right_life))[:4]} "
                f"extra={sorted(set(right_life) - set(left_life))[:4]}")
    for case_id in sorted(left_life):
        for field in LIFECYCLE_FIXTURE + LIFECYCLE_OBSERVED:
            a, b = left_life[case_id][field], right_life[case_id][field]
            if a != b:
                return f"{case_id}.{field}: guest={a!r} native={b!r}"
    if len(guest["timers"]) != len(native["timers"]):
        return f"special timer samples: guest={len(guest['timers'])} native={len(native['timers'])}"
    for left_sample, right_sample in zip(guest["timers"], native["timers"]):
        for field in TIMER_FIELDS:
            a, b = left_sample[field], right_sample[field]
            if type(a) is not type(b) or a != b:
                return f"special timer tick {left_sample['ticks']}.{field}: guest={a!r} native={b!r}"
    return ""



# Every compared field the product computes, each with the value a wrong answer would produce and
# the label the comparison must report. The same catalogue runs against the live corpus and against
# the --selftest fixture, so the live gate cannot drift from the one the selftest proves.
MUTATIONS: tuple[tuple[str, str, Any], ...] = (
    ("function state", "normal_entry.function_state",
     lambda d, c: d["cases"][c]["normal_entry"].__setitem__("function_state", 1)),
    ("slot index", "object_slot",
     lambda d, c: d["cases"][c].__setitem__("object_slot", 6)),
    ("speed timer", "initial.speed_timer",
     lambda d, c: d["cases"][c]["initial"].__setitem__("speed_timer", 1)),
    ("program step", "initial.program_step",
     lambda d, c: d["cases"][c]["initial"].__setitem__("program_step", 0)),
    ("placement call count", "initial.tile_collision_calls",
     lambda d, c: d["cases"][c]["initial"].__setitem__("tile_collision_calls", 1)),
    ("gridless call count", "initial.gridless_calls",
     lambda d, c: d["cases"][c]["initial"].__setitem__("gridless_calls", 1)),
    ("entry sprite call count", "normal_entry.sprite_calls",
     lambda d, c: d["cases"][c]["normal_entry"].__setitem__("sprite_calls", 2)),
    ("entry sprite direction", "normal_entry.sprite_direction",
     lambda d, c: d["cases"][c]["normal_entry"].__setitem__("sprite_direction", 16)),
    ("entry source pixel", "normal_entry.x",
     lambda d, c: d["cases"][c]["normal_entry"].__setitem__("x", 0)),
    ("entry collision class", "normal_entry.collision_flags",
     lambda d, c: d["cases"][c]["normal_entry"].__setitem__("collision_flags", 0)),
    ("entry direction byte", "normal_entry.direction",
     lambda d, c: d["cases"][c]["normal_entry"].__setitem__("direction", 8)),
    ("frame pointer", "frame_pointer",
     lambda d, c: d["cases"][c].__setitem__("frame_pointer", d["cases"][c]["frame_pointer"] + 1)),
    ("stream pointer", "stream_pointer",
     lambda d, c: d["cases"][c].__setitem__("stream_pointer",
                                            d["cases"][c]["stream_pointer"] + 1)),
    ("header speed", "header_speed_ticks",
     lambda d, c: d["cases"][c].__setitem__("header_speed_ticks",
                                            d["cases"][c]["header_speed_ticks"] - 1)),
    ("header collision flags", "header_collision_flags",
     lambda d, c: d["cases"][c].__setitem__("header_collision_flags", 0)),
    ("tile mapping pointer", "tile_mapping_pointer",
     lambda d, c: d["cases"][c].__setitem__("tile_mapping_pointer",
                                            d["cases"][c]["tile_mapping_pointer"] + 1)),
    ("tick speed timer", "tick 0.speed_timer",
     lambda d, c: d["ticks"][c][0]["sample"].__setitem__("speed_timer", 4)),
    ("tick program step", "tick 0.program_step",
     lambda d, c: d["ticks"][c][0]["sample"].__setitem__("program_step", 0)),
    ("tick placement call count", "tick 0.tile_collision_calls",
     lambda d, c: d["ticks"][c][0]["sample"].__setitem__("tile_collision_calls", 1)),
    ("tick source pixel", "tick 0.x",
     lambda d, c: d["ticks"][c][0]["sample"].__setitem__("x", 0)),
    ("tick direction byte", "tick 0.direction",
     lambda d, c: d["ticks"][c][0]["sample"].__setitem__("direction", 8)),
    ("lifecycle slot table", "functions",
     lambda d, c: d["lifecycle"]["ordinary-waiting-1-true"]["functions"].__setitem__(5, 0)),
    ("lifecycle speed timer", "speed_timers",
     lambda d, c: d["lifecycle"]["ordinary-waiting-1-true"]["speed_timers"].__setitem__(5, 2)),
    ("lifecycle program step", "program_step",
     lambda d, c: d["lifecycle"]["ordinary-final-retirement-1-true"].__setitem__("program_step", 1)),
    ("lifecycle main state", "main_state",
     lambda d, c: d["lifecycle"]["ordinary-waiting-1-true"].__setitem__("main_state", 0)),
    ("lifecycle dispatcher count", "dispatcher_calls",
     lambda d, c: d["lifecycle"]["ordinary-empty-1-true"].__setitem__("dispatcher_calls", 0)),
    ("lifecycle placement call count", "tile_collision_calls",
     lambda d, c: d["lifecycle"]["ordinary-launch-1-true"].__setitem__(
         "tile_collision_calls", d["lifecycle"]["ordinary-launch-1-true"]["tile_collision_calls"] + 1)),
    ("lifecycle sprite call count", "sprite_calls",
     lambda d, c: d["lifecycle"]["ordinary-launch-1-true"].__setitem__(
         "sprite_calls", d["lifecycle"]["ordinary-launch-1-true"]["sprite_calls"] + 1)),
    ("special timer budget", "remaining",
     lambda d, c: d["timers"][1].__setitem__("remaining", 2)),
    ("special timer expiry", "expired",
     lambda d, c: d["timers"][2].__setitem__("expired", False)),
    ("special timer sample count", "special timer samples",
     lambda d, c: d["timers"].pop()),
    ("tick row count", "ticks",
     lambda d, c: d["ticks"][c].pop()),
    ("tick input direction", "input_direction",
     lambda d, c: d["ticks"][c][0].__setitem__("input_direction", 8)),
    ("case matrix", "case matrix", lambda d, c: d["cases"].pop(c)),
    ("lifecycle row", "lifecycle rows",
     lambda d, c: d["lifecycle"].pop("ordinary-empty-1-true")),
)
# The cases the case-scoped catalogue entries are applied to. Both are present in the live corpus and
# in the --selftest fixture, so the two gates prove the same thing on an Ice and a standing-sword row.
MUTATION_CASES = ("input-0-retained-1-collision-true", "standing-sword-13-entry-true-timer--1")


def survey(guest: Trace, native: Trace) -> list[str]:
    """Every divergence, grouped, so a failing gate says how far apart the two legs are.

    This reports; it never narrows. compare() above still decides whether the oracle passes.
    """
    left, right = document(guest), document(native)
    by_field: dict[str, int] = {}
    cases: set[str] = set()

    def note(key: str) -> None:
        by_field[key] = by_field.get(key, 0) + 1

    for case_id in sorted(set(left["cases"]) & set(right["cases"])):
        for field in HEADER_FIELDS:
            if left["cases"][case_id][field] != right["cases"][case_id][field]:
                note(f"header.{field}")
                cases.add(case_id)
        for which in ("normal_entry", "initial"):
            for field in SAMPLE_FIELDS:
                if left["cases"][case_id][which][field] != right["cases"][case_id][which][field]:
                    note(f"case.{which}.{field}")
                    cases.add(case_id)
        for a_tick, b_tick in zip(left["ticks"][case_id], right["ticks"][case_id]):
            for field in SAMPLE_FIELDS:
                if a_tick["sample"][field] != b_tick["sample"][field]:
                    note(f"tick.{field}")
                    cases.add(case_id)
    lifecycle = sorted(set(left["lifecycle"]) & set(right["lifecycle"]))
    for case_id in lifecycle:
        for field in LIFECYCLE_OBSERVED:
            if left["lifecycle"][case_id][field] != right["lifecycle"][case_id][field]:
                note(f"lifecycle.{field}")
                cases.add(case_id)
    for a_sample, b_sample in zip(left["timers"], right["timers"]):
        for field in TIMER_FIELDS:
            if a_sample[field] != b_sample[field]:
                note(f"timer.{field}")
                cases.add(case_id)
    lifecycle_rows = sorted(set(left["lifecycle"]) & set(right["lifecycle"]))
    diverging_lifecycle = [case_id for case_id in lifecycle_rows
                           if any(left["lifecycle"][case_id][field] != right["lifecycle"][case_id][field]
                                  for field in LIFECYCLE_OBSERVED)]
    return [f"  {count} {key}" for key, count in sorted(by_field.items())] + [
        f"  {len(cases)}/{len(left['cases'])} cases and "
        f"{sum(len(rows) for rows in left['ticks'].values())}/"
        f"{sum(len(rows) for rows in right['ticks'].values())} ticks diverge on "
        f"{len(diverging_lifecycle)}/{len(left['lifecycle'])} lifecycle rows"
    ]


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def rom_digest() -> str:
    if not ROM_IMAGE.is_file():
        raise OracleError(f"missing {ROM_IMAGE}; run scripts/build-rom.sh first")
    return hashlib.sha1(ROM_IMAGE.read_bytes()).hexdigest()


def run_live() -> int:
    executable = BUILD / "ffa-player-attack-oracle"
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
    run([lua, "love/oracle/player_attack.lua", "--guest", GUEST, "--out", NATIVE])
    guest, native = Trace(GUEST, GUEST_PRODUCER), Trace(NATIVE, NATIVE_PRODUCER)
    if guest.metadata["rom_sha1"] != digest:
        raise OracleError(f"guest ran ROM {guest.metadata['rom_sha1']}, not the byte-identical image "
                          f"{digest}")
    if native.metadata["rom_sha1"] != digest:
        raise OracleError(f"native leg reports ROM {native.metadata['rom_sha1']}, not {digest}")
    validate_guest(guest)
    validate_native(native)
    guest_ticks, native_ticks = denominators(guest, native)
    if len(guest.cases) != CASE_COUNT or guest_ticks != TICK_COUNT:
        raise OracleError(f"guest corpus is {len(guest.cases)}/{CASE_COUNT} cases and "
                          f"{guest_ticks}/{TICK_COUNT} ticks")
    if len(native.cases) != CASE_COUNT or native_ticks != TICK_COUNT:
        raise OracleError(f"native corpus is {len(native.cases)}/{CASE_COUNT} cases and "
                          f"{native_ticks}/{TICK_COUNT} ticks")

    # The live mutations: every field this oracle exists to pin, changed by one on the native leg
    # and compared against the native leg itself, so what is proved is that the comparison notices
    # that field moving -- independently of whether the live corpus already agrees with the guest.
    baseline = native.document()
    for label, expected, mutate in MUTATIONS:
        for case_id in MUTATION_CASES:
            mutated = copy.deepcopy(baseline)
            mutate(mutated, case_id)
            message = compare(baseline, mutated)
            if not message:
                raise OracleError(f"mutation selftest accepted a changed {label}")
            if expected not in message:
                raise OracleError(f"a changed {label} on {case_id} was reported as {message!r}, "
                                  f"not at {expected}")
    print(f"Player attack oracle: ROM {digest}")
    print(f"Player attack oracle: {CASE_COUNT}/{CASE_COUNT} cases and {TICK_COUNT}/{TICK_COUNT} "
          f"ticks, {LIFECYCLE_COUNT}/{LIFECYCLE_COUNT} lifecycle rows and "
          f"{TIMER_SAMPLES}/{TIMER_SAMPLES} special timer samples compared")
    print(f"mutation selftests: rejected {len(MUTATIONS)} changed values, including the function "
          "state, slot index, speed timer, program step and placement call count")
    divergence = compare(guest, native)
    if divergence:
        for line in survey(guest, native):
            print(line)
        raise OracleError("first attack divergence: " + divergence)
    return 0


def sample(active: bool, function_state: int, speed_timer: int, direction: int, x: int, y: int,
           collision_flags: int, sprite_direction: int, sprite_calls: int, tile: int, gridless: int,
           step: int) -> dict[str, Any]:
    return {"active": active, "function_state": function_state, "speed_timer": speed_timer,
            "direction": direction, "x": x, "y": y, "collision_flags": collision_flags,
            "sprite_direction": sprite_direction, "sprite_calls": sprite_calls,
            "tile_collision_calls": tile, "gridless_calls": gridless, "program_step": step}


def fixture() -> dict[str, Any]:
    """A corpus both legs must agree on, used by --selftest without a build or a ROM.

    It is one Ice case whose entry converts into state 8, one standing-sword case already in the
    state-3 wrap, one refused entry, and the 20 lifecycle rows with the standing sword, so every
    compared field has a value that a wrong answer has to differ from.
    """
    cases: dict[str, Any] = {}
    ticks: dict[str, Any] = {}
    for case_id, animation_type, stream_index, accepted, entry in (
        ("input-0-retained-1-collision-true", ICE_ANIMATION_TYPE, 3, True,
         sample(True, 8, 3, 17, 74, 67, 90, 17, 1, 1, 1, 1)),
        ("standing-sword-13-entry-true-timer--1", STANDING_SWORD_ANIMATION_TYPE, 13, True,
         sample(True, 3, 4, 18, 48, 67, 72, 18, 1, 1, 1, 1)),
        ("standing-sword-14-entry-false-timer--1", STANDING_SWORD_ANIMATION_TYPE, 14, False,
         sample(False, 0, 4, 8, 248, 0, 0x40, -1, 0, 1, 1, 0)),
    ):
        header_speed = 3 if animation_type == ICE_ANIMATION_TYPE else 4
        collision_flags = 90 if animation_type == ICE_ANIMATION_TYPE else 72
        cases[case_id] = {
            "record": "case", "case_id": case_id, "animation_type": animation_type,
            "object_slot": ATTACK_SLOT, "stream_index": stream_index,
            "stream_pointer": 0x69A1 + stream_index * 7, "frame_pointer": 0x617D,
            "header_speed_ticks": header_speed, "header_collision_flags": collision_flags,
            "tile_mapping_pointer": 0x68CF, "window_y": 128, "collision_succeeds": True,
            "entry_collision_succeeds": accepted, "player_x": 64, "player_y": 64,
            "normal_entry": entry,
            "initial": sample(entry["active"], entry["function_state"], entry["speed_timer"],
                              5, 64, 64, collision_flags, entry["sprite_direction"],
                              0, 0, 0, entry["program_step"]),
            "input_directions": [3, 5, 0],
        }
        ticks[case_id] = [
            {"record": "tick", "case_id": case_id, "tick": 0, "input_direction": 3,
             "sample": sample(True, 8, 2, 5, 66, 65, collision_flags, 17, 0, 0, 0, 1)},
            {"record": "tick", "case_id": case_id, "tick": 1, "input_direction": 5,
             "sample": sample(True, 8, 1, 5, 66, 65, collision_flags, 17, 0, 0, 0, 1)},
        ]
    lifecycle: dict[str, Any] = {}
    for direction in LIFECYCLE_DIRECTIONS:
        facing = (1, 2, 4, 8).index(direction)
        for phase in LIFECYCLE_PHASES:
            for accepted in ((False, True) if phase == "launch" else (True,)):
                case_id = f"ordinary-{phase}-{direction}-{'true' if accepted else 'false'}"
                live = phase in ("waiting", "final-retirement") or (phase == "launch" and accepted)
                retired = phase == "final-retirement"
                launched = phase == "launch"
                live_slots = [0] * SLOT_COUNT
                if live:
                    live_slots[ATTACK_SLOT] = 1
                timers = [0] * SLOT_COUNT
                if launched or phase in ("waiting", "final-retirement"):
                    timers[ATTACK_SLOT] = 4
                lifecycle[case_id] = {
                    "record": "lifecycle", "case_id": case_id, "phase": phase,
                    "direction": direction, "collision_succeeds": accepted,
                    "animation_type": STANDING_SWORD_ANIMATION_TYPE,
                    "stream_index": 4 + facing, "frame_pointer": 0x60FF,
                    "stream_pointer": 0x69D8 + facing * 0x10, "object_slot": ATTACK_SLOT,
                    "initial_main_state": 0 if launched else 2,
                    "initial_functions": copy.deepcopy(live_slots) if not launched
                    else [0] * SLOT_COUNT,
                    "initial_speed_timers": ([0] * ATTACK_SLOT + [1 if retired else 4]
                                             + [0] * (SLOT_COUNT - ATTACK_SLOT - 1)) if live
                    and not launched else [0] * SLOT_COUNT,
                    "initial_program_step": (4 if retired else 1) if live and not launched else 0,
                    "held_buttons": 0, "pressed_buttons": 16 if launched else 0,
                    "main_state": 2 if live else 0,
                    "functions": copy.deepcopy(live_slots),
                    "speed_timers": copy.deepcopy(timers),
                    "program_step": 1 if live and not retired else 0,
                    "dispatcher_calls": 0 if launched else 1,
                    "tile_collision_calls": 1 if launched else 0,
                    "sprite_calls": 1 if (launched and accepted) else 0,
                }
    timers = [{"case_id": "special-timer", "ticks": ticks_left,
               "remaining": SPECIAL_ATTACK_TICKS - ticks_left, "expired": ticks_left >= 480}
              for ticks_left in (0, 479, 480)]
    return {
        "metadata": {"record": "metadata", "schema": SCHEMA, "producer": NATIVE_PRODUCER,
                     "rom_sha1": "8b93c55ee2660c60cf86dd70058f96ace98782c8",
                     "declared_cases": len(cases),
                     "special_duration_ticks": SPECIAL_ATTACK_TICKS,
                     "special_timer_samples": copy.deepcopy(timers),
                     "ordinary_lifecycle_cases": copy.deepcopy(list(lifecycle.values()))},
        "cases": cases, "ticks": ticks, "lifecycle": lifecycle, "timers": timers,
    }


def trace_from(document: dict[str, Any], producer: str) -> Trace:
    trace = Trace.__new__(Trace)
    trace.producer = producer
    trace.path = pathlib.Path(f"<selftest {producer}>")
    trace.metadata = copy.deepcopy(document["metadata"])
    trace.metadata["producer"] = producer
    trace.cases = copy.deepcopy(document["cases"])
    trace.ticks = copy.deepcopy(document["ticks"])
    trace.lifecycle = copy.deepcopy(document["lifecycle"])
    trace.timers = copy.deepcopy(document["timers"])
    # The guest carries the lifecycle rows inside its metadata record; point that list at the same
    # rows so a mutation reaches both views of one row.
    trace.metadata["ordinary_lifecycle_cases"] = list(trace.lifecycle.values())
    return trace


def selftest() -> int:
    document = fixture()
    guest = trace_from(document, GUEST_PRODUCER)
    native = trace_from(document, NATIVE_PRODUCER)
    validate_guest(guest)
    validate_native(native)
    message = compare(guest, native)
    if message:
        raise OracleError("an equal attack fixture was rejected: " + message)
    baseline = native.document()
    catalogue = MUTATIONS
    for label, expected, mutate in catalogue:
        for case_id in MUTATION_CASES:
            if case_id not in baseline["cases"]:
                raise OracleError(f"the mutation catalogue names the missing case {case_id}")
        for candidate in MUTATION_CASES:
            if candidate not in baseline["cases"]:
                raise OracleError(f"the mutation catalogue names the missing case {candidate}")
            mutated = copy.deepcopy(baseline)
            mutate(mutated, candidate)
            reported = compare(baseline, mutated)
            if not reported:
                raise OracleError(f"mutation selftest accepted a changed {label}")
            if expected not in reported:
                raise OracleError(f"a changed {label} on {candidate} was reported as {reported!r}, "
                                  f"not at {expected}")
    for label, mutate in (
        ("a guest whose entry contradicts its own collision verdict",
         lambda d: d["cases"]["standing-sword-14-entry-false-timer--1"]["normal_entry"].__setitem__(
             "function_state", WRAPPING_STATE)),
        ("a guest whose entry timer contradicts its own header speed",
         lambda d: d["cases"]["input-0-retained-1-collision-true"]["normal_entry"].__setitem__(
             "speed_timer", 1)),
        ("a guest whose entry skips the gridless seam",
         lambda d: d["cases"]["input-0-retained-1-collision-true"]["normal_entry"].__setitem__(
             "gridless_calls", 0)),
        ("a guest whose entry never applies a record",
         lambda d: d["cases"]["input-0-retained-1-collision-true"]["normal_entry"].__setitem__(
             "sprite_calls", 0)),
        ("a guest lifecycle row that claims the attack state with no live slot",
         lambda d: d["lifecycle"]["ordinary-waiting-1-true"]["functions"].__setitem__(5, 0)),
        ("a guest lifecycle row with a seven-slot table of the wrong length",
         lambda d: d["lifecycle"]["ordinary-waiting-1-true"]["functions"].pop()),
        ("a guest special budget that is not 480 ticks",
         lambda d: d["metadata"].__setitem__("special_duration_ticks", 240)),
        ("a guest that declares the wrong case count",
         lambda d: d["metadata"].__setitem__("declared_cases", 2)),
        ("a guest with a duplicated lifecycle phase",
         lambda d: d["metadata"]["ordinary_lifecycle_cases"].append(
             copy.deepcopy(d["metadata"]["ordinary_lifecycle_cases"][0]))),
        ("a guest tick that is not consecutive",
         lambda d: d["ticks"]["input-0-retained-1-collision-true"][1].__setitem__("tick", 5)),
    ):
        broken = trace_from(fixture(), GUEST_PRODUCER)
        target = {"cases": broken.cases, "ticks": broken.ticks, "lifecycle": broken.lifecycle,
                  "timers": broken.timers, "metadata": broken.metadata}
        mutate(target)
        try:
            validate_guest(broken)
        except OracleError:
            pass
        else:
            raise OracleError(f"{label} was accepted")
    truncated = fixture()
    truncated["cases"].pop("standing-sword-14-entry-false-timer--1")
    try:
        validate_native(trace_from(truncated, NATIVE_PRODUCER))
    except OracleError:
        pass
    else:
        raise OracleError("a native trace missing a case was accepted")
    duplicate = json.dumps(fixture()["cases"]["input-0-retained-1-collision-true"])
    try:
        json.loads(duplicate[:-1] + ', "object_slot": 5}', object_pairs_hook=reject_duplicate_keys)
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
    print(f"Player attack oracle selftest: equal fixture accepted; {len(catalogue)} changed values "
          "rejected, including the function state, slot index, speed timer, program step and "
          "placement call count; 10 self-contradicting guest rows, a short native trace, a duplicate "
          "key and a truncated trace rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (IndexError, KeyError, TypeError, ValueError, OracleError,
            subprocess.CalledProcessError) as exc:
        print(f"Player attack oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())