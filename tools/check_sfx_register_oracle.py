#!/usr/bin/env python3
"""Compare FFA's live sound-effect register programs with the shipping LÖVE decoder.

The guest leg is the byte-identical C++ producer src/app/sfx_register_oracle_main.cpp, which
drives the real ROM's soundEffectPlay and soundEffectPlayStep in bank $0F and records every
channel register write with the duration the source itself loaded. The native leg is
love/oracle/sfx_registers.lua, composed from the shipping owners love/assets/apu_program.lua.
The comparison refuses a missing, short or malformed corpus, validates the guest's own metadata,
and reports the denominator it actually compared.

It also compares one thing the guest producer records but does not label: the frame
soundEffectPlayStep (0f:4982) runs soundEffectRestoreChannel1 (0f:414d) on, which is the tick at
which channel 1's duration counter reached zero. The producer drops that frame's register writes
-- its observe_channel returns before pushing an event once the counter is zero, because that is
how it detects the end of a channel -- so what is compared here is the frame, and the register
bytes the routine writes are compared by love/game/audio_restore_selftest.lua instead.
"""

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
SCRATCH = REPO / "scratch" / "tests" / "sfx-oracle"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.sfx-register-program/v1"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-sfx-register-program"
GUEST_EXECUTABLE = BUILD / "ffa-sfx-register-oracle"
NATIVE_RUNNER = REPO / "love" / "oracle" / "sfx_registers.lua"
# The 37 source requests, 1..$25. The guest declares this count in its metadata and the LÖVE
# decoder bounds itself to it, so both legs have to name the same number.
REQUEST_COUNT = 37
# Every field of a channel trace that both legs derive from the source's own rules. The
# comparator compares all of them; the list exists so a field added to one leg and forgotten in
# the other is a named omission rather than a silent pass.
CHANNEL_FIELDS = ("total_ticks", "loop_event_index", "loop_start_tick", "loop_period_ticks")
EVENT_FIELDS = ("start_tick", "duration_ticks", "registers")
# The source writes five registers to channel 1 (NR10..NR14) and two to channel 4 (NR42, NR43,
# with NR44 = $80 supplied by the instruction rather than the program).
CHANNEL1_REGISTERS = 5
CHANNEL4_REGISTERS = 2
CHANNELS = {"channel_1": CHANNEL1_REGISTERS, "channel_4": CHANNEL4_REGISTERS}
# soundEffectRestoreChannel1 (0f:414d) is called from one place, soundEffectPlayStep's channel-1
# terminator branch at 0f:4982, on the frame the terminator instruction is consumed. The guest
# producer records that frame as the tick at which channel 1's duration counter reached zero, which
# is channel_1.total_ticks -- and drops the register writes themselves, because its observe_channel
# returns before pushing an event once the counter is zero (src/app/sfx_register_oracle_main.cpp).
# So the frame is compared against the guest's own recorded number; the register bytes are compared
# by love/game/audio_restore_selftest.lua against the music engine's published WRAM, not here.
RESTORE_ABSENT = -1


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


def is_byte(value: Any) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and 0 <= value <= 0xFF


def validate_metadata(record: dict[str, Any], producer: str) -> None:
    if record.get("schema") != SCHEMA:
        raise OracleError(f"{producer} metadata schema is {record.get('schema')!r}, not {SCHEMA!r}")
    if record.get("producer") != producer:
        raise OracleError(f"{producer} metadata names producer {record.get('producer')!r},"
                          f" not {producer!r}")
    declared = record.get("declared_cases")
    if declared != REQUEST_COUNT:
        raise OracleError(f"{producer} declares {declared}/{REQUEST_COUNT} cases")
    rom_sha1 = record.get("rom_sha1")
    if not isinstance(rom_sha1, str) or len(rom_sha1) != 40:
        raise OracleError(f"{producer} metadata has a malformed rom_sha1")
    if producer == GUEST_PRODUCER:
        # The base image identity the shipping product provisions, from bootstrap.py's
        # BASE_ROM_SHA1. A guest that ran any other build is not this comparison.
        expected = "8b93c55ee2660c60cf86dd70058f96ace98782c8"
        if rom_sha1 != expected:
            raise OracleError(f"guest ROM identity is {rom_sha1}, not the provisioned {expected}")


def validate_channel(name: str, channel: Any, producer: str, request_id: int) -> list[dict[str, Any]]:
    register_count = CHANNELS[name]
    if not isinstance(channel, dict):
        raise OracleError(f"{producer} request {request_id} {name} is not an object")
    events = channel.get("events")
    if not isinstance(events, list):
        raise OracleError(f"{producer} request {request_id} {name} has no event list")
    previous_start = -1
    for position, event in enumerate(events):
        where = f"{producer} request {request_id} {name} event {position}"
        if not isinstance(event, dict):
            raise OracleError(f"{where} is not an object")
        start = event.get("start_tick")
        duration = event.get("duration_ticks")
        registers = event.get("registers")
        if not isinstance(start, int) or isinstance(start, bool) or start < 0:
            raise OracleError(f"{where} has a malformed start_tick")
        if start <= previous_start:
            raise OracleError(f"{where} starts at tick {start}, not after {previous_start}")
        previous_start = start
        if not isinstance(duration, int) or isinstance(duration, bool) or duration < 1:
            raise OracleError(f"{where} has duration {duration!r}; the source never loads zero")
        if not isinstance(registers, list) or len(registers) != register_count:
            raise OracleError(f"{where} carries {len(registers) if isinstance(registers, list) else '?'}"
                              f" registers, not {register_count}")
        if not all(is_byte(value) for value in registers):
            raise OracleError(f"{where} carries a register value that is not a byte")
    for field in CHANNEL_FIELDS:
        if not isinstance(channel.get(field), int) or isinstance(channel.get(field), bool):
            raise OracleError(f"{producer} request {request_id} {name}.{field} is not an integer")
    loop_index = channel["loop_event_index"]
    loop_start = channel["loop_start_tick"]
    loop_period = channel["loop_period_ticks"]
    if loop_index < 0:
        if loop_start != -1 or loop_period != 0:
            raise OracleError(f"{producer} request {request_id} {name} reports no loop but carries"
                              f" loop_start_tick={loop_start} and loop_period_ticks={loop_period}")
    else:
        if not 0 <= loop_index < len(events):
            raise OracleError(f"{producer} request {request_id} {name} loops at event {loop_index}"
                              f" of {len(events)}")
        if loop_start != events[loop_index]["start_tick"]:
            raise OracleError(f"{producer} request {request_id} {name} loops at tick {loop_start}"
                              f" but its event {loop_index} starts at {events[loop_index]['start_tick']}")
        if loop_period < 1:
            raise OracleError(f"{producer} request {request_id} {name} has a zero loop period")
    return events


def index(records: list[dict[str, Any]], producer: str) -> tuple[dict[str, Any], dict[int, dict[str, Any]]]:
    metadata = [record for record in records if record["record"] == "metadata"]
    if len(metadata) != 1:
        raise OracleError(f"{producer} needs exactly one {SCHEMA} metadata record, found {len(metadata)}")
    validate_metadata(metadata[0], producer)
    cases: dict[int, dict[str, Any]] = {}
    for record in records:
        if record["record"] == "metadata":
            continue
        if record["record"] != "case":
            raise OracleError(f"{producer} trace contains an unknown record type {record['record']!r}")
        request_id = record.get("request_id")
        if not isinstance(request_id, int) or isinstance(request_id, bool):
            raise OracleError(f"{producer} trace has a case without an integer request_id")
        if not 1 <= request_id <= REQUEST_COUNT:
            raise OracleError(f"{producer} case {request_id} is outside the source's 1..{REQUEST_COUNT}")
        if request_id in cases:
            raise OracleError(f"{producer} duplicates request {request_id}")
        total = record.get("total_ticks")
        if not isinstance(total, int) or isinstance(total, bool) or total < -1:
            raise OracleError(f"{producer} request {request_id} has total_ticks={total!r}")
        cases[request_id] = record
    expected = set(range(1, REQUEST_COUNT + 1))
    if set(cases) != expected:
        raise OracleError(
            f"{producer} case matrix is {len(cases)}/{REQUEST_COUNT}; "
            f"missing={sorted(expected - set(cases))} extra={sorted(set(cases) - expected)}"
        )
    return metadata[0], cases


def expected_restore_tick(case: dict[str, Any]) -> int:
    """The frame the guest runs soundEffectRestoreChannel1 on, derived from its own recorded state.

    0f:4965 reads wSoundEffectDurationChannel1, and 0f:497b..0f:4982 consume the next instruction
    when the counter reaches zero; a $00 instruction is the terminator and calls the restore. The
    guest producer observes the counter reaching zero at the tick it records as
    channel_1.total_ticks, and the $ef loop means a channel that reports a loop never got there.
    """
    channel = case["channel_1"]
    if channel["loop_event_index"] >= 0:
        return RESTORE_ABSENT
    return channel["total_ticks"]


def validate_restore(record: dict[str, Any], case: dict[str, Any], producer: str, request_id: int) -> int:
    """The native leg must label the restore frame; the guest leg does not emit one to compare."""
    if producer == GUEST_PRODUCER:
        return RESTORE_ABSENT
    restore = record.get("restore")
    if not isinstance(restore, dict):
        raise OracleError(f"{producer} request {request_id} has no restore record")
    tick = restore.get("tick")
    performed = restore.get("performed")
    if not isinstance(tick, int) or isinstance(tick, bool) or tick < RESTORE_ABSENT:
        raise OracleError(f"{producer} request {request_id} restore has a malformed tick {tick!r}")
    if not isinstance(performed, bool):
        raise OracleError(f"{producer} request {request_id} restore has a non-boolean performed")
    if performed != (tick != RESTORE_ABSENT):
        raise OracleError(f"{producer} request {request_id} restore claims performed={performed} with"
                          f" tick={tick}; a frame below zero means the channel-1 program never reached"
                          " its terminator")
    if performed and tick < 0:
        raise OracleError(f"{producer} request {request_id} restore ran on frame {tick}")
    return tick


def validate_case(record: dict[str, Any], producer: str) -> int:
    """Refuse a case whose own numbers contradict each other, and return its event count."""
    request_id = record["request_id"]
    events = 0
    looped = False
    channel_totals = []
    for name in CHANNELS:
        channel = record.get(name)
        events += len(validate_channel(name, channel, producer, request_id))
        channel_totals.append(channel["total_ticks"])
        if channel["loop_event_index"] >= 0:
            looped = True
    total = record["total_ticks"]
    if looped:
        if total != -1:
            raise OracleError(f"{producer} request {request_id} loops but reports total_ticks={total},"
                              " not -1")
    elif total != max(channel_totals):
        # A one-shot request ends when its slower channel does, which is the source's own
        # soundEffectPlayStep: each channel's duration counter reaches zero independently.
        raise OracleError(f"{producer} request {request_id} reports total_ticks={total},"
                          f" not max(channel totals)={max(channel_totals)}")
    validate_restore(record, record, producer, request_id)
    return events


def compare(guest: dict[int, dict[str, Any]], native: dict[int, dict[str, Any]]) -> tuple[bool, str, int, int]:
    events = 0
    restores = 0
    for request_id in sorted(guest):
        left, right = guest[request_id], native[request_id]
        if left["total_ticks"] != right["total_ticks"]:
            return False, (f"request ${request_id:02x}.total_ticks: guest={left['total_ticks']} "
                           f"native={right['total_ticks']}"), events, restores
        # soundEffectRestoreChannel1 runs on the frame the guest consumed channel 1's terminator on,
        # and that frame is the guest's own channel_1.total_ticks unless channel 1 loops.
        left_restore = expected_restore_tick(left)
        right_restore = right["restore"]["tick"]
        if left_restore != right_restore:
            return False, (f"request ${request_id:02x}.restore.tick: guest={left_restore} "
                           f"native={right_restore}"), events, restores
        if left_restore != RESTORE_ABSENT:
            restores += 1
        for name in CHANNELS:
            left_channel, right_channel = left[name], right[name]
            for field in CHANNEL_FIELDS:
                if left_channel[field] != right_channel[field]:
                    return False, (f"request ${request_id:02x}.{name}.{field}: "
                                   f"guest={left_channel[field]} native={right_channel[field]}"), events, restores
            left_events, right_events = left_channel["events"], right_channel["events"]
            if len(left_events) != len(right_events):
                return False, (f"request ${request_id:02x}.{name}.events: guest has "
                               f"{len(left_events)}, native has {len(right_events)}"), events, restores
            for position, (left_event, right_event) in enumerate(zip(left_events, right_events)):
                for field in EVENT_FIELDS:
                    if left_event[field] != right_event[field]:
                        return False, (f"request ${request_id:02x}.{name}.events[{position}].{field}: "
                                       f"guest={left_event[field]!r} native={right_event[field]!r}"), events, restores
                events += 1
    return True, "", events, restores


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    lua = shutil.which("luajit") or shutil.which("lua")
    if lua is None:
        raise OracleError("luajit or lua executable not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", GUEST_EXECUTABLE.name])
    run([REPO / "scripts" / "build-rom.sh"])
    run([GUEST_EXECUTABLE, "--project-dir", REPO, "--out", GUEST])
    run([lua, NATIVE_RUNNER, "--guest", GUEST, "--out", NATIVE])
    guest_metadata, guest = index(load_jsonl(GUEST), GUEST_PRODUCER)
    native_metadata, native = index(load_jsonl(NATIVE), NATIVE_PRODUCER)
    if guest_metadata["rom_sha1"] != native_metadata["rom_sha1"]:
        raise OracleError(f"the two legs decoded different images: guest={guest_metadata['rom_sha1']}"
                          f" native={native_metadata['rom_sha1']}")
    guest_events = sum(validate_case(record, GUEST_PRODUCER) for record in guest.values())
    validate_case_events = sum(validate_case(record, NATIVE_PRODUCER) for record in native.values())
    if guest_events != validate_case_events:
        raise OracleError(f"the legs report {guest_events} and {validate_case_events} register events"
                          " for the same 37 requests")
    exact, message, compared, restores = compare(guest, native)
    if not exact:
        raise OracleError("first sound-effect register divergence: " + message)

    mutation = copy.deepcopy(native)
    # A dropped duration, a shifted tick and a changed register are the three ways a decoder
    # can be wrong while still producing a well-formed trace, so all three must be caught. The
    # three restore mutations are the ways the channel-1 restore can be lost or moved off the
    # frame 0f:4982 runs it on.
    for description, apply in (
        ("a dropped register event",
         lambda cases: cases[1]["channel_1"]["events"].pop()),
        ("a shifted event start tick",
         lambda cases: cases[14]["channel_1"]["events"][0].__setitem__("start_tick", 3)),
        ("a changed register value",
         lambda cases: cases[23]["channel_4"]["events"][0]["registers"].__setitem__(1, 0x34)),
        ("a wrong total tick count",
         lambda cases: cases[6].__setitem__("total_ticks", 21)),
        ("a missed loop",
         lambda cases: cases[27]["channel_1"].__setitem__("loop_event_index", -1)),
        ("a restore that never happens",
         lambda cases: cases[1]["restore"].update({"tick": RESTORE_ABSENT, "performed": False})),
        ("a restore one frame early",
         lambda cases: cases[1]["restore"].__setitem__("tick", 14)),
        ("a restore one frame late",
         lambda cases: cases[1]["restore"].__setitem__("tick", 16)),
        ("a restore on a looping channel 1 that never reached its terminator",
         lambda cases: cases[27]["restore"].update({"tick": 13, "performed": True})),
    ):
        mutated = copy.deepcopy(native)
        try:
            apply(mutated)
            accepted, rejected_by, _, _ = compare(guest, mutated)
        except (KeyError, IndexError) as exc:
            raise OracleError(f"the mutation harness could not build {description}: {exc}") from exc
        if accepted:
            raise OracleError(f"mutation selftest accepted {description}")
        print(f"mutation selftest: rejected {description} ({rejected_by})")
    del mutation

    print(f"SFX register oracle: {len(native)}/{REQUEST_COUNT} requests, "
          f"{compared}/{compared} channel register events and {restores}/{restores} channel-1"
          " restore frames exact")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [{
        "record": "metadata", "schema": SCHEMA, "producer": producer,
        "rom_sha1": "8b93c55ee2660c60cf86dd70058f96ace98782c8",
        "declared_cases": REQUEST_COUNT,
    }]
    for request_id in range(1, REQUEST_COUNT + 1):
        channels: dict[str, Any] = {}
        for name, register_count in CHANNELS.items():
            looping = request_id in (23, 27)
            if request_id in (23, 27):
                events = [{"start_tick": 0, "duration_ticks": 4, "registers": [0x80] * register_count},
                          {"start_tick": 4, "duration_ticks": 4, "registers": [0x81] * register_count}]
            elif request_id % 3 == 0:
                events = []
            elif request_id % 3 == 1:
                events = [{"start_tick": 0, "duration_ticks": 12, "registers": [0x82] * register_count}]
            else:
                events = [{"start_tick": 0, "duration_ticks": 6, "registers": [0x83] * register_count},
                          {"start_tick": 6, "duration_ticks": 6, "registers": [0x84] * register_count}]
            channel = {"events": events, "total_ticks": 12, "loop_event_index": -1,
                       "loop_start_tick": -1, "loop_period_ticks": 0}
            if looping:
                channel = {"events": events, "total_ticks": 8, "loop_event_index": 0,
                           "loop_start_tick": 0, "loop_period_ticks": 8}
            channels[name] = channel
        total = -1 if request_id in (23, 27) else 12
        record = {"record": "case", "request_id": request_id, "total_ticks": total}
        record.update(channels)
        if producer == NATIVE_PRODUCER:
            # The frame 0f:4982 runs soundEffectRestoreChannel1 on, which the native leg labels and
            # the guest leg only implies through channel_1.total_ticks.
            tick = expected_restore_tick(record)
            record["restore"] = {"tick": tick, "performed": tick != RESTORE_ABSENT}
        records.append(record)
    return records


def selftest() -> int:
    guest_metadata, guest = index(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
    native_metadata, native = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
    guest_events = sum(validate_case(record, GUEST_PRODUCER) for record in guest.values())
    native_events = sum(validate_case(record, NATIVE_PRODUCER) for record in native.values())
    if guest_events != native_events:
        raise OracleError(f"the fixture legs hold {guest_events} and {native_events} events")
    del native_metadata
    exact, message, compared, restores = compare(guest, native)
    if not exact:
        raise OracleError("equal sound-effect fixture was rejected: " + message)
    for description, apply in (
        ("a dropped register event",
         lambda cases: cases[1]["channel_1"]["events"].pop()),
        ("a shifted event start tick",
         lambda cases: cases[14]["channel_1"]["events"][0].__setitem__("start_tick", 3)),
        ("a changed register value",
         lambda cases: cases[23]["channel_4"]["events"][0]["registers"].__setitem__(1, 0x34)),
        ("a wrong total tick count",
         lambda cases: cases[6].__setitem__("total_ticks", 21)),
        ("a missed loop",
         lambda cases: cases[27]["channel_1"].__setitem__("loop_event_index", -1)),
        ("a wrong register count",
         lambda cases: cases[4]["channel_1"]["events"][0]["registers"].append(0x00)),
        ("a restore that never happens",
         lambda cases: cases[1]["restore"].update({"tick": RESTORE_ABSENT, "performed": False})),
        ("a restore one frame early",
         lambda cases: cases[1]["restore"].__setitem__("tick", 11)),
        ("a restore one frame late",
         lambda cases: cases[1]["restore"].__setitem__("tick", 13)),
        ("a restore on a looping channel 1 that never reached its terminator",
         lambda cases: cases[27]["restore"].update({"tick": 7, "performed": True})),
        ("a restore that claims a frame and denies running",
         lambda cases: cases[2]["restore"].__setitem__("performed", False)),
    ):
        mutated = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)[1]
        apply(mutated)
        if "wrong register count" in description:
            try:
                validate_case(mutated[4], NATIVE_PRODUCER)
            except OracleError:
                pass
            else:
                raise OracleError("a case with the wrong register count was accepted")
            continue
        if "claims a frame and denies running" in description:
            try:
                validate_case(mutated[2], NATIVE_PRODUCER)
            except OracleError:
                pass
            else:
                raise OracleError("a self-contradicting restore record was accepted")
            continue
        accepted, rejected_by, _, _ = compare(guest, mutated)
        if accepted:
            raise OracleError(f"a mutated trace with {description} was accepted")
        print(f"mutation selftest: rejected {description} ({rejected_by})")
    for description, corrupt in (
        ("a missing metadata record", lambda records: [r for r in records if r["record"] != "metadata"]),
        ("a truncated corpus", lambda records: records[:-1]),
        ("a duplicated request",
         lambda records: records + [copy.deepcopy(records[3])]),
        ("a loop that points past its last event",
         lambda records: _break_loop(records)),
        ("an event that starts before the previous one",
         lambda records: _break_order(records)),
    ):
        records = corrupt(fixture(GUEST_PRODUCER))
        try:
            _, cases = index(records, GUEST_PRODUCER)
            for record in cases.values():
                validate_case(record, GUEST_PRODUCER)
        except OracleError:
            pass
        else:
            raise OracleError(f"a guest trace with {description} was accepted")
    for description, corrupt in (
        ("a case with no restore record", _drop_restore),
        ("a restore record with no tick", lambda records: _drop_restore_field(records, "tick")),
        ("a restore record with no performed flag",
         lambda records: _drop_restore_field(records, "performed")),
    ):
        records = corrupt(fixture(NATIVE_PRODUCER))
        try:
            _, cases = index(records, NATIVE_PRODUCER)
            for record in cases.values():
                validate_case(record, NATIVE_PRODUCER)
        except OracleError:
            pass
        else:
            raise OracleError(f"a native trace with {description} was accepted")
    for description, bad_metadata in (
        ("a foreign schema", {"schema": "ffa.something-else/v1"}),
        ("a foreign producer", {"producer": "some-other-producer"}),
        ("a short case count", {"declared_cases": 36}),
        ("a malformed rom_sha1", {"rom_sha1": "nope"}),
        ("another ROM", {"rom_sha1": "0" * 40}),
    ):
        records = fixture(GUEST_PRODUCER)
        records[0].update(bad_metadata)
        try:
            index(records, GUEST_PRODUCER)
        except OracleError:
            pass
        else:
            raise OracleError(f"guest metadata with {description} was accepted")
    duplicate_key = SCRATCH / "duplicate-key.jsonl"
    if duplicate_key.parent.is_dir():
        duplicate_key.write_text(
            '{"record":"metadata","schema":"' + SCHEMA + '","producer":"' + GUEST_PRODUCER
            + '","producer":"' + GUEST_PRODUCER + '"}\n', encoding="utf-8")
        try:
            load_jsonl(duplicate_key)
        except OracleError:
            pass
        else:
            raise OracleError("a trace with a duplicate JSON key was accepted")
        duplicate_key.unlink()
    print(f"SFX register oracle selftest: {REQUEST_COUNT}/{REQUEST_COUNT} requests, "
          f"{compared}/{compared} fixture events and {restores}/{restores} fixture restore frames "
          "accepted; eleven mutations, eight malformed corpora and five bad metadata records "
          "rejected")
    return 0


def _drop_restore(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record.get("record") == "case":
            record.pop("restore", None)
    return records


def _drop_restore_field(records: list[dict[str, Any]], field: str) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record.get("record") == "case":
            record["restore"].pop(field, None)
    return records


def _break_loop(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record.get("request_id") == 27:
            record["channel_1"]["loop_event_index"] = 9
    return records


def _break_order(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record.get("request_id") == 5 and record["channel_1"]["events"]:
            record["channel_1"]["events"][1]["start_tick"] = 0
    return records


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, IndexError, TypeError, ValueError, OracleError,
            subprocess.CalledProcessError) as exc:
        print(f"SFX register oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())