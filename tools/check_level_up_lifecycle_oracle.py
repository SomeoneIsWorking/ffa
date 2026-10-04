#!/usr/bin/env python3
"""Compare FFA's level-up window lifecycle with the shipping LÖVE window owner, event for event."""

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
SCRATCH = REPO / "scratch" / "tests" / "level-up"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.level-up-lifecycle/v1"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-level-up-lifecycle"

# Dialog $21 is the level-up fanfare window. The guest trace fixes every count below: one frame_setup,
# eight frame_row, three content_item, then a silent hold, then nine close_step. The hold is 150 ticks,
# which is the source's own constant read as hex: `jp_02_49f7` does `ld A, $96` /
# `ld [wLevelUpFanfareDelay], A` at bank02 02:49f7-49f9, and `call_02_4a14` decrements it once per menu
# tick at 02:4a71/4a74. It is also exactly the gap the trace shows, between the last content item (tick
# 12) and the first close step (tick 162). Nothing here is a guess.
FANFARE_DIALOG = 0x21
FANFARE_SETUP = 1
FANFARE_ROWS = 8
FANFARE_CONTENT = 3
FANFARE_CLOSE = 9
FANFARE_HOLD_TICKS = 0x96

# The guest's own watch table, so a trace carrying a kind the producer never emits is refused rather
# than compared. `kind -> how many guest addresses report it`.
GUEST_WATCHES = {
    "frame_setup": 1,
    "frame_row": 2,
    "content_item": 3,
    "close_step": 1,
    "level_increment": 1,
    "growth_commit": 1,
}
RECORD_TYPES = {"metadata", "tick", "complete"}
# The A button, as the guest encodes a pressed tick in its `input` field.
BUTTON_A = 0x10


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
        if value["record"] not in RECORD_TYPES:
            raise OracleError(f"{path}:{line_number}: unknown record type {value['record']!r}")
        records.append(value)
    if not records:
        raise OracleError(f"{path}: zero records; VERIFIED NOTHING")
    return records


class Stream:
    """One producer's trace, flattened to the ordered event sequence the comparison is about."""

    def __init__(self, records: list[dict[str, Any]], producer: str) -> None:
        metadata = [record for record in records if record["record"] == "metadata"]
        if len(metadata) != 1:
            raise OracleError(f"{producer} needs exactly one metadata record, found {len(metadata)}")
        header = metadata[0]
        if header.get("schema") != SCHEMA or header.get("producer") != producer:
            raise OracleError(f"{producer} needs exactly one {SCHEMA} metadata record, "
                              f"found schema={header.get('schema')!r} producer={header.get('producer')!r}")
        if not isinstance(header.get("tick_budget"), int) or header["tick_budget"] <= 0:
            raise OracleError(f"{producer} declares no positive tick budget")
        completions = [record for record in records if record["record"] == "complete"]
        if len(completions) != 1:
            raise OracleError(f"{producer} needs exactly one completion record, found {len(completions)}")
        self.tick_budget: int = header["tick_budget"]
        self.complete: dict[str, Any] = completions[0]

        events: list[tuple[int, int, str, int]] = []
        pressed_ticks: list[int] = []
        previous_tick = -1
        for record in records:
            if record["record"] != "tick":
                continue
            tick, pressed = record.get("tick"), record.get("input")
            if not isinstance(tick, int) or tick < 0:
                raise OracleError(f"{producer} has a tick record without a non-negative tick: {tick!r}")
            if tick < previous_tick:
                raise OracleError(f"{producer} tick records run backwards at {tick} after {previous_tick}")
            if not isinstance(pressed, int) or pressed < 0 or pressed > 0xFF:
                raise OracleError(f"{producer} tick {tick} has an out-of-range input byte {pressed!r}")
            previous_tick = tick
            # Tracked from the tick record, not from the events: a press on a tick that drew nothing is
            # still a press, and reading it back off the event list would miss every such tick.
            if pressed & BUTTON_A:
                pressed_ticks.append(tick)
            drawn = record.get("events")
            if not isinstance(drawn, list):
                raise OracleError(f"{producer} tick {tick} has no event list")
            for event in drawn:
                if not isinstance(event, dict):
                    raise OracleError(f"{producer} tick {tick} carries a non-object event")
                kind, dialog = event.get("kind"), event.get("dialog")
                if kind not in GUEST_WATCHES:
                    raise OracleError(f"{producer} tick {tick} emits kind {kind!r}, "
                                      "which the guest producer never watches")
                if not isinstance(dialog, int) or dialog < 0 or dialog > 0xFF:
                    raise OracleError(f"{producer} tick {tick} has dialog {dialog!r} outside a byte")
                events.append((tick, pressed, kind, dialog))
        if not events:
            raise OracleError(f"{producer} emitted no events; VERIFIED NOTHING")
        self.events: list[tuple[int, int, str, int]] = events
        self.pressed_ticks: list[int] = pressed_ticks

    def fanfare(self) -> list[tuple[int, int, str, int]]:
        return [event for event in self.events if event[3] == FANFARE_DIALOG]


def validate_guest(stream: Stream) -> None:
    """Refuse a guest trace whose own evidence contradicts the fanfare window it claims to have drawn.

    This is the check that makes the denominator honest. Every number the LÖVE leg is judged against is
    re-derived here from the guest's own events, so a trace that lost the fanfare window -- or that
    invents rows for it -- is refused before any comparison happens.
    """
    fanfare = stream.fanfare()
    counts: dict[str, int] = {}
    for _, _, kind, _ in fanfare:
        counts[kind] = counts.get(kind, 0) + 1
    expected = {"frame_setup": FANFARE_SETUP, "frame_row": FANFARE_ROWS,
                "content_item": FANFARE_CONTENT, "close_step": FANFARE_CLOSE}
    for kind, count in sorted(expected.items()):
        if counts.get(kind, 0) != count:
            raise OracleError(f"guest dialog ${FANFARE_DIALOG:02x} has {counts.get(kind, 0)}/{count} "
                              f"{kind} events")
    if len(fanfare) != sum(expected.values()):
        raise OracleError(f"guest dialog ${FANFARE_DIALOG:02x} carries {len(fanfare)} events, "
                          f"expected {sum(expected.values())}")

    # Ordered, one kind per tick except the setup/content collision the guest also produces: the last
    # row and the first content item share a tick.
    if fanfare[0][2] != "frame_setup" or fanfare[0][0] != 2:
        raise OracleError(f"guest dialog ${FANFARE_DIALOG:02x} setup is tick {fanfare[0][0]} "
                          f"{fanfare[0][2]}, not tick 2 frame_setup")
    rows = [event for event in fanfare if event[2] == "frame_row"]
    if [event[0] for event in rows] != list(range(3, 3 + FANFARE_ROWS)):
        raise OracleError(f"guest dialog ${FANFARE_DIALOG:02x} rows are on ticks "
                          f"{[event[0] for event in rows]}, expected {list(range(3, 3 + FANFARE_ROWS))}")
    content = [event for event in fanfare if event[2] == "content_item"]
    if [event[0] for event in content] != [10, 11, 12]:
        raise OracleError(f"guest dialog ${FANFARE_DIALOG:02x} content items are on ticks "
                          f"{[event[0] for event in content]}, expected [10, 11, 12]")
    close = [event for event in fanfare if event[2] == "close_step"]
    if [event[0] for event in close] != list(range(162, 162 + FANFARE_CLOSE)):
        raise OracleError(f"guest dialog ${FANFARE_DIALOG:02x} close steps are on ticks "
                          f"{[event[0] for event in close]}, expected "
                          f"{list(range(162, 162 + FANFARE_CLOSE))}")
    hold = close[0][0] - content[-1][0]
    if hold != FANFARE_HOLD_TICKS:
        raise OracleError(f"guest dialog ${FANFARE_DIALOG:02x} holds for {hold} ticks between its last "
                          f"content item and its first close step, expected {FANFARE_HOLD_TICKS}")

    # The fanfare window is time-driven: the guest presses A only after it has closed, so a leg that
    # needed an input to open or close it would be modelling something the guest never did.
    inside = [tick for tick in stream.pressed_ticks if tick <= close[-1][0]]
    if inside:
        raise OracleError(f"guest presses A at tick {inside[0]}, inside the fanfare window "
                          f"(ticks 2-{close[-1][0]}), so the window is not purely time-driven as modelled")
    for field, kind in (("level", int), ("input_stages", int), ("ticks", int)):
        if not isinstance(stream.complete.get(field), kind):
            raise OracleError(f"guest completion record has {field}={stream.complete.get(field)!r}")
    if stream.complete["input_stages"] != 5:
        raise OracleError(f"guest completed {stream.complete['input_stages']}/5 input stages")
    if not isinstance(stream.complete.get("stats"), list) or len(stream.complete["stats"]) != 4:
        raise OracleError("guest completion record does not carry four stats")


def compare(guest: Stream, native: Stream) -> tuple[bool, str]:
    """The whole ordered stream, in order, field by field. No tolerance, no projection."""
    if len(guest.events) != len(native.events):
        first = min(len(guest.events), len(native.events))
        for index in range(first):
            if guest.events[index] != native.events[index]:
                return False, (f"event {index} of {len(guest.events)}: "
                               f"guest={guest.events[index]} native={native.events[index]}")
        longer, producer = ("guest", "native") if len(guest.events) > len(native.events) \
            else ("native", "guest")
        count = len(guest.events) if longer == "guest" else len(native.events)
        return False, (f"{producer} stream has {count} events against the other "
                       f"{min(len(guest.events), len(native.events))}; first {first} agree, "
                       f"extra={longer}")
    for index, (expected, actual) in enumerate(zip(guest.events, native.events)):
        if expected != actual:
            for position, name in enumerate(("tick", "input", "kind", "dialog")):
                if expected[position] != actual[position]:
                    return False, (f"event {index} ({name}): guest={expected[position]!r} "
                                   f"native={actual[position]!r}; guest={expected} native={actual}")
    for field in ("ticks", "input_stages", "level"):
        expected, actual = guest.complete.get(field), native.complete.get(field)
        if expected != actual:
            return False, f"complete.{field}: guest={expected!r} native={actual!r}"
    if guest.pressed_ticks != native.pressed_ticks:
        return False, f"A-press ticks: guest={guest.pressed_ticks} native={native.pressed_ticks}"
    if guest.complete.get("stats") != native.complete.get("stats"):
        return False, (f"complete.stats: guest={guest.complete.get('stats')!r} "
                       f"native={native.complete.get('stats')!r}")
    return True, ""


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    executable = BUILD / "ffa-level-up-lifecycle-oracle"
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    lua = shutil.which("luajit") or shutil.which("lua")
    if lua is None:
        raise OracleError("luajit or lua executable not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", executable.name])
    run([REPO / "scripts" / "build-rom.sh"])
    run([executable, "--project-dir", REPO, "--out", GUEST])
    run([lua, "love/oracle/level_up_lifecycle.lua", "--guest", GUEST, "--out", NATIVE])
    guest = Stream(load_jsonl(GUEST), GUEST_PRODUCER)
    native = Stream(load_jsonl(NATIVE), NATIVE_PRODUCER)
    validate_guest(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("first level-up lifecycle divergence: " + message)
    # Each event is an immutable (tick, input, kind, dialog) tuple, so a mutation replaces the tuple
    # rather than assigning into it.
    mutation = copy.deepcopy(native)
    mutation.events = [(tick, pressed, kind, 0x12 if (dialog == FANFARE_DIALOG and kind == "frame_row")
                        else dialog) for tick, pressed, kind, dialog in native.events]
    mutation_accepted, mutation_message = compare(guest, mutation)
    if mutation_accepted:
        raise OracleError("mutation selftest accepted a fanfare row relabelled as another dialog")
    print(f"Level-up lifecycle oracle: {len(native.events)}/{len(guest.events)} ordered events exact "
          f"(dialog ${FANFARE_DIALOG:02x} fanfare: {FANFARE_SETUP} setup, {FANFARE_ROWS} rows, "
          f"{FANFARE_CONTENT} content items, {FANFARE_HOLD_TICKS}-tick hold, {FANFARE_CLOSE} close steps)")
    print(f"mutation selftest: rejected a fanfare row relabelled as another dialog ({mutation_message})")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    """A stream with the guest's own `$21` shape, used by --selftest without a build or a ROM.

    The counts and the tick numbers are the ones validate_guest derives from the real trace, so the
    selftest exercises the comparator's discrimination rather than restating a recorded answer.
    """
    drawn: dict[int, list[tuple[str, int]]] = {}
    drawn[2] = [("frame_setup", FANFARE_DIALOG)]
    for tick in range(3, 3 + FANFARE_ROWS):
        drawn[tick] = [("frame_row", FANFARE_DIALOG)]
    for tick in (10, 11, 12):
        drawn.setdefault(tick, []).append(("content_item", FANFARE_DIALOG))
    for tick in range(162, 162 + FANFARE_CLOSE):
        drawn[tick] = [("close_step", FANFARE_DIALOG)]
    # A trailing dialog, so ordering after the fanfare is compared too.
    drawn[171] = [("frame_setup", 0x12)]
    drawn[172] = [("frame_row", 0x12)]
    drawn[228] = [("level_increment", 0x15)]
    drawn[279] = [("growth_commit", 0x19)]
    # The A presses. Half of them carry an event and half do not, because both shapes have to be caught:
    # a press on a tick that drew nothing is invisible in the event list, and a press on a drawn tick is
    # invisible if the compared stream forgets to carry the input byte alongside it.
    drawn_press_ticks = (225, 238)
    silent_press_ticks = (251, 270)
    for tick in drawn_press_ticks:
        drawn[tick] = [("frame_row", 0x12)]
    pressed_ticks = drawn_press_ticks + silent_press_ticks

    records: list[dict[str, Any]] = [{"record": "metadata", "schema": SCHEMA, "producer": producer,
                                      "rom_sha1": "0" * 40, "tick_budget": 512}]
    for tick in sorted(set(drawn) | set(pressed_ticks)):
        records.append({"record": "tick", "tick": tick,
                        "input": BUTTON_A if tick in pressed_ticks else 0,
                        "events": [{"kind": kind, "dialog": dialog}
                                   for kind, dialog in drawn.get(tick, [])]})
    records.append({"record": "complete", "ticks": 343, "input_stages": 5, "level": 2,
                    "stats": [3, 4, 2, 3]})
    return records


def selftest() -> int:
    guest = Stream(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
    native = Stream(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
    validate_guest(guest)
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal level-up lifecycle fixture was rejected: " + message)

    rejected = 0

    def must_reject(label: str, mutate) -> str:
        nonlocal rejected
        broken = Stream(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
        message = mutate(broken)
        accepted, detail = compare(guest, broken)
        if accepted:
            raise OracleError(f"mutation selftest accepted {label}")
        rejected += 1
        return detail

    def drop_event(stream: Stream) -> str:
        stream.events.pop(next(index for index, event in enumerate(stream.events)
                               if event[2] == "frame_row" and event[3] == FANFARE_DIALOG))
        return "a dropped fanfare row"

    def shift_tick(stream: Stream) -> str:
        stream.events[1] = (4, stream.events[1][1], stream.events[1][2], stream.events[1][3])
        return "a fanfare row one tick late"

    def swap_kind(stream: Stream) -> str:
        stream.events[1] = (stream.events[1][0], stream.events[1][1], "content_item", FANFARE_DIALOG)
        return "a fanfare row relabelled as a content item"

    def relabel_dialog(stream: Stream) -> str:
        index = next(index for index, event in enumerate(stream.events)
                     if event[2] == "close_step" and event[3] == FANFARE_DIALOG)
        stream.events[index] = stream.events[index][:3] + (0x19,)
        return "a fanfare close step relabelled as dialog $19"

    def short_close(stream: Stream) -> str:
        index = next(index for index, event in enumerate(stream.events)
                     if event[2] == "close_step" and event[3] == FANFARE_DIALOG)
        del stream.events[index]
        return "an eight-step fanfare close"

    def wrong_hold(stream: Stream) -> str:
        index = next(index for index, event in enumerate(stream.events) if event[2] == "close_step")
        stream.events[index] = (161, stream.events[index][1], stream.events[index][2],
                                stream.events[index][3])
        return "a 149-tick fanfare hold"

    def drop_complete_field(stream: Stream) -> str:
        stream.complete["level"] = 3
        return "a wrong final level"

    def drop_stats(stream: Stream) -> str:
        stream.complete["stats"] = [3, 4, 2, 4]
        return "wrong final stats"

    def drop_input_press(stream: Stream) -> str:
        # A press on a tick that drew nothing: the shape that is invisible in the event list.
        stream.pressed_ticks.remove(251)
        return "a lost press on a tick that drew nothing"

    def drop_drawn_input_byte(stream: Stream) -> str:
        # A press on a tick that did draw: the shape that is invisible if `pressed_ticks` is ignored.
        for index, event in enumerate(stream.events):
            if event[0] == 225:
                stream.events[index] = (event[0], 0, event[2], event[3])
        stream.pressed_ticks.remove(225)
        return "a lost input byte on a tick that drew"

    def reorder_tail(stream: Stream) -> str:
        stream.events[-1], stream.events[-2] = stream.events[-2], stream.events[-1]
        return "a reordered trailing event"

    for label, mutate in (("a dropped fanfare row", drop_event), ("a fanfare row one tick late", shift_tick),
                          ("a fanfare row relabelled", swap_kind),
                          ("a close step relabelled", relabel_dialog),
                          ("an eight-step close", short_close), ("a 149-tick hold", wrong_hold),
                          ("a wrong final level", drop_complete_field), ("wrong final stats", drop_stats),
                          ("a lost silent press", drop_input_press),
                          ("a lost drawn input byte", drop_drawn_input_byte),
                          ("a reordered event", reorder_tail)):
        must_reject(label, mutate)

    # A guest trace that lost the fanfare window must be refused before any comparison, so the
    # denominator can never be quietly narrowed.
    for label, mutate in (("a missing fanfare row", lambda stream: stream.events.pop(
        next(index for index, event in enumerate(stream.events)
             if event[2] == "frame_row" and event[3] == FANFARE_DIALOG))),
        ("a missing close step", lambda stream: stream.events.pop(
            next(index for index, event in enumerate(stream.events) if event[2] == "close_step"))),
        ("an input press inside the fanfare", lambda stream: stream.pressed_ticks.append(4)),
        ("four input stages", lambda stream: stream.complete.__setitem__("input_stages", 4))):
        broken_guest = Stream(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
        mutate(broken_guest)
        try:
            validate_guest(broken_guest)
        except OracleError:
            rejected += 1
        else:
            raise OracleError(f"validate_guest accepted a guest trace with {label}")

    # Structural refusals.
    for label, records in (
            ("a duplicate JSON key", None),
            ("an unknown record type", [{"record": "banner", "text": "hello"}]),
            ("a missing metadata record", fixture(GUEST_PRODUCER)[1:]),
            ("two metadata records", fixture(GUEST_PRODUCER) +
             [{"record": "metadata", "schema": SCHEMA, "producer": GUEST_PRODUCER, "tick_budget": 512}]),
            ("a foreign producer", [{"record": "metadata", "schema": SCHEMA,
                                     "producer": "someone-else", "tick_budget": 512}]),
            ("a zero tick budget", [{"record": "metadata", "schema": SCHEMA, "producer": GUEST_PRODUCER,
                                     "tick_budget": 0}]),
            ("no events at all", [{"record": "metadata", "schema": SCHEMA, "producer": GUEST_PRODUCER,
                                   "tick_budget": 512}])):
        try:
            if label == "a duplicate JSON key":
                json.loads('{"record":"tick","tick":1,"record":"tick"}',
                           object_pairs_hook=reject_duplicate_keys)
                raise OracleError("the duplicate-key refusal did not fire")
            Stream(records, GUEST_PRODUCER)
        except OracleError:
            rejected += 1
        else:
            raise OracleError(f"accepted a trace with {label}")

    print(f"Level-up lifecycle oracle selftest: equal stream accepted; {rejected} mutations rejected "
          "(dropped row, shifted tick, relabelled kind, relabelled dialog, short close, 149-tick hold, "
          "wrong level, wrong stats, lost silent press, lost drawn input byte, reordered event, plus "
          "refused guest and structural defects)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, IndexError, TypeError, ValueError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"Level-up lifecycle oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())