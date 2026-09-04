#!/usr/bin/env python3
"""Compare FFA's live level-up window lifecycle with the shipping Godot session."""

from __future__ import annotations

import argparse
import copy
import json
import pathlib
import subprocess
from collections import Counter
from typing import Any

from check_godot_project import find_godot


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
SCRATCH = REPO / "scratch" / "tests" / "level-up-lifecycle"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.level-up-lifecycle/v1"
EVENT_KINDS = {"frame_setup", "frame_row", "content_item", "close_step",
               "level_increment", "growth_commit", "complete"}
EXPECTED_COUNTS = {
    ("frame_setup", 0x21): 1, ("frame_row", 0x21): 8,
    ("content_item", 0x21): 3, ("close_step", 0x21): 9,
    ("frame_setup", 0x12): 2, ("frame_row", 0x12): 24,
    ("content_item", 0x12): 12,
    ("frame_setup", 0x13): 2, ("frame_row", 0x13): 6,
    ("content_item", 0x13): 2,
    ("frame_setup", 0x14): 2, ("frame_row", 0x14): 28,
    ("content_item", 0x14): 10,
    ("frame_setup", 0x1A): 3,
    ("frame_setup", 0x15): 2, ("frame_row", 0x15): 12,
    ("content_item", 0x15): 2,
    ("frame_setup", 0x17): 1, ("frame_row", 0x17): 6,
    ("content_item", 0x17): 2,
    ("frame_setup", 0x18): 1, ("frame_row", 0x18): 6,
    ("content_item", 0x18): 4,
    ("frame_setup", 0x19): 1, ("frame_row", 0x19): 6,
    ("content_item", 0x19): 2,
    ("level_increment", 0): 1, ("growth_commit", 0): 1,
    ("complete", 0): 1,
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


def validate_envelope(records: list[dict[str, Any]], producer: str) -> dict[str, Any]:
    metadata = [record for record in records if record["record"] == "metadata"]
    complete = [record for record in records if record["record"] == "complete"]
    if len(metadata) != 1 or metadata[0].get("schema") != SCHEMA or metadata[0].get("producer") != producer:
        raise OracleError(f"{producer} needs exactly one {SCHEMA} metadata record")
    if len(complete) != 1:
        raise OracleError(f"{producer} completed {len(complete)}/1 routes")
    return complete[0]


def validate_source_sensitive_cadence(
        events: list[tuple[int, str, int]], producer: str) -> None:
    if any(tick < 0 for tick, _kind, _dialog in events) or \
            [tick for tick, _kind, _dialog in events] != sorted(
                tick for tick, _kind, _dialog in events):
        raise OracleError(f"{producer} event ticks are missing or non-monotonic")
    for dialog in (0x21, 0x17, 0x18, 0x19):
        row_ticks = [tick for tick, kind, value in events
                     if kind == "frame_row" and value == dialog]
        content_ticks = [tick for tick, kind, value in events
                         if kind == "content_item" and value == dialog]
        if not row_ticks or not content_ticks or row_ticks[-1] != content_ticks[0]:
            raise OracleError(
                f"{producer} dialog ${dialog:02x} did not start content on its final frame-row tick")
    status_content_ticks = [tick for tick, kind, dialog in events
                            if kind == "content_item" and dialog == 0x12]
    ap_dp_setup_ticks = [tick for tick, kind, dialog in events
                         if kind == "frame_setup" and dialog == 0x1A]
    if len(status_content_ticks) != 12 or len(ap_dp_setup_ticks) != 3 or \
            ap_dp_setup_ticks[1] != status_content_ticks[7] + 1:
        raise OracleError(
            f"{producer} did not run the four-item status preview before its AP/DP setup tick")


def guest_events(records: list[dict[str, Any]]) -> list[tuple[str, int]]:
    ticks = [record for record in records if record["record"] == "tick"]
    if not ticks or [record.get("tick") for record in ticks] != list(range(len(ticks))):
        raise OracleError(f"guest tick denominator is discontinuous across {len(ticks)} records")
    complete = validate_envelope(records, "sameboy-byte-identical-guest")
    if complete.get("ticks") != len(ticks) or complete.get("input_stages") != 5:
        raise OracleError(f"guest completed {complete.get('input_stages')}/5 inputs across "
                          f"{len(ticks)}/{complete.get('ticks')} ticks")
    first = ticks[0]
    final = ticks[-1]
    if (first.get("music_backup"), first.get("music_request")) != (7, 0x1C):
        raise OracleError("guest did not request the level-up fanfare while preserving music 7")
    if final.get("music_request") != 7 or final.get("level") != 2 or final.get("stats") != [3, 4, 2, 3]:
        raise OracleError("guest final music, level, or Power-growth state is wrong")
    timed_events: list[tuple[int, str, int]] = []
    opening_dialog = -1
    for tick in ticks:
        raw_events = tick.get("events")
        if not isinstance(raw_events, list):
            raise OracleError(f"guest tick {tick.get('tick')} has no event list")
        for event in raw_events:
            kind = event.get("kind")
            if kind not in EVENT_KINDS:
                continue
            dialog = int(event.get("dialog", 0))
            if kind == "frame_setup":
                opening_dialog = dialog
            elif kind == "frame_row" and opening_dialog >= 0:
                dialog = opening_dialog
            elif kind in {"level_increment", "growth_commit"}:
                dialog = 0
            timed_events.append((int(tick["tick"]), str(kind), dialog))
    validate_source_sensitive_cadence(timed_events, "guest")
    events = [(kind, dialog) for _tick, kind, dialog in timed_events]
    events.append(("complete", 0))
    counts = Counter(events)
    if counts != Counter(EXPECTED_COUNTS):
        missing = Counter(EXPECTED_COUNTS) - counts
        extra = counts - Counter(EXPECTED_COUNTS)
        raise OracleError(f"guest event matrix mismatch across {len(events)} events; "
                          f"missing={dict(missing)} extra={dict(extra)}")
    return events


def native_events(records: list[dict[str, Any]]) -> list[tuple[str, int]]:
    complete = validate_envelope(records, "godot-native-level-up")
    raw_events = [record for record in records if record["record"] == "event"]
    if [record.get("sequence") for record in raw_events] != list(range(len(raw_events))):
        raise OracleError(f"native event denominator is discontinuous across {len(raw_events)} records")
    if complete.get("events") != len(raw_events):
        raise OracleError(f"native declares {complete.get('events')}/{len(raw_events)} events")
    stats = complete.get("stats")
    final_stats = [stats.get(name) for name in ("stamina", "power", "wisdom", "will")] \
        if isinstance(stats, dict) else []
    if complete.get("level") != 2 or final_stats != [3, 4, 2, 3] or \
            [complete.get("hp"), complete.get("max_hp"), complete.get("mana"),
             complete.get("max_mana")] != [19, 19, 6, 6]:
        raise OracleError("native final level, Power growth, HP, or MP state is wrong")
    timed_events: list[tuple[int, str, int]] = []
    for event in raw_events:
        kind = event.get("kind")
        dialog = int(event.get("dialog", 0))
        if kind not in EVENT_KINDS:
            raise OracleError(f"native trace contains unknown event {kind!r}")
        if kind in {"level_increment", "growth_commit", "complete"}:
            dialog = 0
        timed_events.append((int(event.get("tick", -1)), str(kind), dialog))
    validate_source_sensitive_cadence(timed_events, "native")
    return [(kind, dialog) for _tick, kind, dialog in timed_events]


def compare(guest: list[tuple[str, int]], native: list[tuple[str, int]]) -> tuple[bool, str]:
    for index, (expected, actual) in enumerate(zip(guest, native)):
        if expected != actual:
            return False, f"event {index}: guest={expected} native={actual}"
    if len(guest) != len(native):
        return False, f"event denominator: guest={len(guest)} native={len(native)}"
    return True, ""


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / "ffa-level-up-lifecycle-oracle"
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
         "res://godot/game/level_up_lifecycle_oracle_runner.gd", "--", "--out", NATIVE])
    guest = guest_events(load_jsonl(GUEST))
    native = native_events(load_jsonl(NATIVE))
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first level-up lifecycle divergence: " + message)
    mutation = copy.copy(native)
    mutation.pop(next(index for index, event in enumerate(mutation)
                      if event == ("content_item", 0x12) and index > 80))
    detected, mutation_message = compare(guest, mutation)
    if detected:
        raise OracleError("mutation selftest accepted a missing preview-refresh item")
    print(f"Level-up lifecycle oracle: 1/1 route and {len(native)} presentation/state events exact")
    print(f"mutation selftest: rejected missing preview refresh ({mutation_message})")
    return 0


def selftest() -> int:
    guest = [("frame_setup", 0x21), ("content_item", 0x12), ("complete", 0)]
    native = copy.copy(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal lifecycle fixture was rejected: " + message)
    native.pop(1)
    detected, message = compare(guest, native)
    if detected or "event" not in message:
        raise OracleError("missing lifecycle event was not identified")
    cadence = [
        (0, "frame_row", 0x21), (0, "content_item", 0x21),
        (1, "frame_setup", 0x1A),
        *((tick, "content_item", 0x12) for tick in (*range(2, 10), *range(11, 15))),
        (10, "frame_setup", 0x1A), (15, "frame_setup", 0x1A),
        (16, "frame_row", 0x17), (16, "content_item", 0x17),
        (17, "frame_row", 0x18), (17, "content_item", 0x18),
        (18, "frame_row", 0x19), (18, "content_item", 0x19),
    ]
    cadence.sort()
    validate_source_sensitive_cadence(cadence, "selftest")
    late_content = copy.copy(cadence)
    index = late_content.index((17, "content_item", 0x18))
    late_content[index] = (18, "content_item", 0x18)
    late_content.sort()
    try:
        validate_source_sensitive_cadence(late_content, "mutated selftest")
    except OracleError:
        pass
    else:
        raise OracleError("late first content item was not rejected")
    print("Level-up lifecycle oracle selftest: exact route/cadence accepted; "
          "missing and late events rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError, StopIteration) as exc:
        print(f"level-up lifecycle oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
