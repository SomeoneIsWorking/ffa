#!/usr/bin/env python3
"""Compare FFA's live music register lifecycle with the shipping LÖVE sequencer.

The guest leg is the byte-identical C++ producer src/app/music_register_oracle_main.cpp, which
drives the real ROM's initSoundEngineReal, musicSongPlay and musicPlayStep in bank $0F and records
every music-channel register write each frame, then classifies each request as finished, looped or
active. The native leg is love/oracle/music_registers.lua, composed from the shipping owners
love/assets/music_program.lua and love/game/music_player.lua. The comparison refuses a missing,
short or malformed corpus, validates the guest's own metadata, and reports the denominator it
actually compared.

A note on `active`: it is the guest producer's 30,000-frame search bound, not a completion. Seventeen
of the thirty songs were still playing when the comparison stopped looking, and this tool reports
that class as a bound rather than as an ending. `looped` is likewise the guest producer's
repeated-state observation over the sequencer's own state -- the WRAM span
wMusicTempoTimeCounter..wSoundsMusicRestorePitchChannel1.high, the HRAM span
hVibratoVolumeChannelSelection..hWaveTablePointer.high, and NR51 -- and not a source rule; the
native leg recomputes the same key so both legs classify a request the same way. `finished` IS the
source's rule: wMusicEndedOnChannel1, 2 and 3 are all $ff (0f:411d).
"""

from __future__ import annotations

import argparse
import copy
import json
import pathlib
import shutil
import subprocess
from typing import Any, Iterable


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
SCRATCH = REPO / "scratch" / "tests" / "music"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.music-register-lifecycle/v2"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-music-register-lifecycle"
GUEST_EXECUTABLE = BUILD / "ffa-music-register-oracle"
NATIVE_RUNNER = REPO / "love" / "oracle" / "music_registers.lua"
# The thirty songs, $01..$1e. musicSongChannelPointers holds thirty entries and musicSongPlay
# decrements the song number, so request $01 is entry 0.
REQUEST_COUNT = 30
REQUEST_FIRST_ID = 1
MAX_FRAMES_PER_CASE = 30_000
# The base image identity the shipping product provisions, from love/assets/rom_source.lua's
# BASE_ROM_SHA1. A guest that ran any other build is not this comparison.
BASE_ROM_SHA1 = "8b93c55ee2660c60cf86dd70058f96ace98782c8"
LIFECYCLE_STATES = ("finished", "looped", "active")
# The register filter the guest producer observes: music_register_oracle_main.cpp's register_name.
OBSERVED_REGISTERS = frozenset({
    "channel_1_duty", "channel_1_volume", "channel_1_frequency_low", "channel_1_frequency_high",
    "channel_2_duty", "channel_2_volume", "channel_2_frequency_low", "channel_2_frequency_high",
    "channel_3_enable", "channel_3_volume", "channel_3_frequency_low", "channel_3_frequency_high",
    "stereo_pan",
    *(f"wave_{index:02}" for index in range(16)),
})


class OracleError(RuntimeError):
    pass


def reject_duplicate_keys(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise OracleError(f"duplicate JSON key {key!r}")
        result[key] = value
    return result


def load_jsonl(path: pathlib.Path) -> Iterable[dict[str, Any]]:
    if not path.is_file():
        raise OracleError(f"missing trace {path}")
    with path.open(encoding="utf-8") as handle:
        for line_number, raw in enumerate(handle, 1):
            if not raw.strip():
                continue
            try:
                value = json.loads(raw, object_pairs_hook=reject_duplicate_keys)
            except (json.JSONDecodeError, OracleError) as exc:
                raise OracleError(f"{path}:{line_number}: {exc}") from exc
            if not isinstance(value, dict) or not isinstance(value.get("record"), str):
                raise OracleError(f"{path}:{line_number}: expected an object with a record type")
            yield value


def is_byte(value: Any) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and 0 <= value <= 0xFF


def is_index(value: Any) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def validate_metadata(record: dict[str, Any], producer: str) -> None:
    if record.get("schema") != SCHEMA:
        raise OracleError(f"{producer} metadata schema is {record.get('schema')!r}, not {SCHEMA!r}")
    if record.get("producer") != producer:
        raise OracleError(f"{producer} metadata names producer {record.get('producer')!r},"
                          f" not {producer!r}")
    declared = record.get("declared_cases")
    if declared != REQUEST_COUNT:
        raise OracleError(f"{producer} declares {declared}/{REQUEST_COUNT} cases")
    limit = record.get("max_frames_per_case")
    if limit != MAX_FRAMES_PER_CASE:
        raise OracleError(f"{producer} declares a frame bound of {limit}, not"
                          f" {MAX_FRAMES_PER_CASE}")
    rom_sha1 = record.get("rom_sha1")
    if not isinstance(rom_sha1, str) or len(rom_sha1) != 40:
        raise OracleError(f"{producer} metadata has a malformed rom_sha1")
    if rom_sha1 != BASE_ROM_SHA1:
        raise OracleError(f"{producer} ROM identity is {rom_sha1}, not the provisioned {BASE_ROM_SHA1}")


def validate_write(write: Any, where: str) -> None:
    if not isinstance(write, dict):
        raise OracleError(f"{where} is not an object")
    register = write.get("register")
    value = write.get("value")
    if register not in OBSERVED_REGISTERS:
        raise OracleError(f"{where} names register {register!r}, which the producer does not observe")
    if not is_byte(value):
        raise OracleError(f"{where} carries value {value!r}, which is not a byte")
    if set(write) != {"register", "value"}:
        raise OracleError(f"{where} carries fields {sorted(write)}, not register and value")


def validate_case(request_id: int, frames: list[dict[str, Any]], lifecycle: dict[str, Any]) -> int:
    """Refuse a case whose own numbers contradict each other, and return its write count."""
    where = f"request {request_id}"
    if not frames:
        raise OracleError(f"{where} has no frame records")
    for position, frame in enumerate(frames):
        if frame["frame"] != position:
            raise OracleError(f"{where} frame record {position} calls itself frame"
                              f" {frame['frame']}")
        writes = frame.get("writes")
        if not isinstance(writes, list):
            raise OracleError(f"{where} frame {position} has no write list")
        for write_position, write in enumerate(writes):
            validate_write(write, f"{where} frame {position} write {write_position}")
    state = lifecycle.get("state")
    if state not in LIFECYCLE_STATES:
        raise OracleError(f"{where} reports state {state!r}, which is not one of"
                          f" {', '.join(LIFECYCLE_STATES)}")
    frame_count = lifecycle.get("frame_count")
    if not is_index(frame_count):
        raise OracleError(f"{where} has a malformed frame_count")
    if frame_count != len(frames):
        raise OracleError(f"{where} reports frame_count {frame_count} but carries {len(frames)}"
                          " frame records")
    loop_start = lifecycle.get("loop_start")
    if state == "looped":
        if not is_index(loop_start) or loop_start >= frame_count:
            raise OracleError(f"{where} loops at {loop_start!r} of {frame_count} frames")
        period = lifecycle.get("loop_period")
        if period != frame_count - loop_start:
            raise OracleError(f"{where} reports loop_period {period!r}, not"
                              f" {frame_count} - {loop_start}")
    elif loop_start is not None:
        raise OracleError(f"{where} is {state} but carries loop_start {loop_start!r}")
    if state == "active" and frame_count != MAX_FRAMES_PER_CASE:
        raise OracleError(f"{where} is active after {frame_count} frames, but the producer's"
                          f" search bound is {MAX_FRAMES_PER_CASE}")
    return sum(len(frame["writes"]) for frame in frames)


def index(records: Iterable[dict[str, Any]], producer: str) -> tuple[dict[str, Any], dict[int, dict[str, Any]]]:
    metadata_records: list[dict[str, Any]] = []
    cases: dict[int, dict[str, Any]] = {}
    for record in records:
        kind = record["record"]
        if kind == "metadata":
            if metadata_records:
                raise OracleError(f"{producer} has more than one metadata record")
            metadata_records.append(record)
            continue
        if kind not in ("frame", "lifecycle"):
            raise OracleError(f"{producer} trace contains an unknown record type {kind!r}")
        request_id = record.get("request_id")
        if not isinstance(request_id, int) or isinstance(request_id, bool):
            raise OracleError(f"{producer} trace has a {kind} record without an integer request_id")
        if not REQUEST_FIRST_ID <= request_id <= REQUEST_COUNT:
            raise OracleError(f"{producer} {kind} record is for request {request_id}, outside"
                              f" {REQUEST_FIRST_ID}..{REQUEST_COUNT}")
        case = cases.setdefault(request_id, {"frames": [], "lifecycle": None})
        if kind == "frame":
            if case["lifecycle"] is not None:
                raise OracleError(f"{producer} request {request_id} has a frame record after its"
                                  " lifecycle record")
            case["frames"].append(record)
        else:
            if case["lifecycle"] is not None:
                raise OracleError(f"{producer} duplicates request {request_id}'s lifecycle record")
            case["lifecycle"] = record
    if len(metadata_records) != 1:
        raise OracleError(f"{producer} needs exactly one {SCHEMA} metadata record, found"
                          f" {len(metadata_records)}")
    validate_metadata(metadata_records[0], producer)
    expected = set(range(REQUEST_FIRST_ID, REQUEST_COUNT + 1))
    if set(cases) != expected:
        raise OracleError(f"{producer} case matrix is {len(cases)}/{REQUEST_COUNT};"
                          f" missing={sorted(expected - set(cases))}"
                          f" extra={sorted(set(cases) - expected)}")
    for request_id, case in cases.items():
        if case["lifecycle"] is None:
            raise OracleError(f"{producer} request {request_id} has no lifecycle record")
        validate_case(request_id, case["frames"], case["lifecycle"])
    return metadata_records[0], cases


def compare(guest: dict[int, dict[str, Any]], native: dict[int, dict[str, Any]]) -> tuple[bool, str, int]:
    writes = 0
    for request_id in sorted(guest):
        left, right = guest[request_id], native[request_id]
        for field in ("state", "frame_count", "loop_start", "loop_period"):
            if left["lifecycle"].get(field) != right["lifecycle"].get(field):
                return False, (f"request ${request_id:02x}.lifecycle.{field}: "
                               f"guest={left['lifecycle'].get(field)} "
                               f"native={right['lifecycle'].get(field)}"), writes
        left_frames, right_frames = left["frames"], right["frames"]
        if len(left_frames) != len(right_frames):
            return False, (f"request ${request_id:02x} has {len(left_frames)} guest frames and"
                           f" {len(right_frames)} native frames"), writes
        for position, (left_frame, right_frame) in enumerate(zip(left_frames, right_frames)):
            left_writes, right_writes = left_frame["writes"], right_frame["writes"]
            if len(left_writes) != len(right_writes):
                return False, (f"request ${request_id:02x} frame {position} has {len(left_writes)}"
                               f" guest writes and {len(right_writes)} native writes"), writes
            for write_position, (left_write, right_write) in enumerate(zip(left_writes, right_writes)):
                for field in ("register", "value"):
                    if left_write[field] != right_write[field]:
                        return False, (f"request ${request_id:02x} frame {position} write"
                                       f" {write_position} {field}: guest={left_write[field]!r}"
                                       f" native={right_write[field]!r}"), writes
                writes += 1
    return True, "", writes


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


# The ways a trace can be wrong while still being well formed. The live run and the selftest share
# this one list, so a mutation cannot be checked in one place and forgotten in the other. The
# request each one touches is named by the fixture's shape: requests 1, 4, 7 and 10 are the short
# finished songs and carry several writes in their first frame, requests 2, 5 and 8 repeat, and
# requests 3, 6 and 9 are still playing at the producer's search bound.
def reorder_write(cases: dict[int, dict[str, Any]]) -> None:
    writes = cases[1]["frames"][0]["writes"]
    writes.insert(0, writes.pop())


def drop_write(cases: dict[int, dict[str, Any]]) -> None:
    cases[4]["frames"][0]["writes"].pop()


def change_value(cases: dict[int, dict[str, Any]]) -> None:
    cases[7]["frames"][0]["writes"][0]["value"] = 0x34


def change_name(cases: dict[int, dict[str, Any]]) -> None:
    cases[2]["frames"][0]["writes"][0]["register"] = "stereo_pan"


def drop_frame(cases: dict[int, dict[str, Any]]) -> None:
    cases[1]["frames"].pop()


def append_write(cases: dict[int, dict[str, Any]]) -> None:
    cases[5]["frames"][1]["writes"].append({"register": "stereo_pan", "value": 0xFF})


def change_state(cases: dict[int, dict[str, Any]]) -> None:
    cases[6]["lifecycle"]["state"] = "finished"


def change_frame_count(cases: dict[int, dict[str, Any]]) -> None:
    cases[7]["lifecycle"]["frame_count"] = 1234


def change_loop_start(cases: dict[int, dict[str, Any]]) -> None:
    cases[2]["lifecycle"]["loop_start"] = 3


MUTATIONS: tuple[tuple[str, Any], ...] = (
    ("a reordered register write", reorder_write),
    ("a dropped register write", drop_write),
    ("a changed register value", change_value),
    ("a changed register name", change_name),
    ("a dropped frame", drop_frame),
    ("an extra register write", append_write),
    ("a wrong lifecycle class", change_state),
    ("a wrong frame_count", change_frame_count),
    ("a wrong loop_start", change_loop_start),
)


def reject_mutations(guest: dict[int, dict[str, Any]], native: dict[int, dict[str, Any]]) -> None:
    for description, apply in MUTATIONS:
        mutated = copy.deepcopy(native)
        try:
            apply(mutated)
            accepted, rejected_by, _ = compare(guest, mutated)
        except (KeyError, IndexError, TypeError) as exc:
            raise OracleError(f"the mutation harness could not build {description}: {exc}") from exc
        if accepted:
            raise OracleError(f"mutation selftest accepted {description}")
        print(f"mutation selftest: rejected {description} ({rejected_by})")


def run_live() -> int:
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; configure build first")
    lua = shutil.which("luajit") or shutil.which("lua")
    if lua is None:
        raise OracleError("luajit or lua executable not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run(["cmake", "--build", BUILD, "--target", GUEST_EXECUTABLE.name])
    # The thirty traces are about ninety megabytes, so the guest producer writes them one file at a
    # time under scratch and the comparator reads both legs back a line at a time. Nothing is held
    # whole in memory.
    run([REPO / "scripts" / "build-rom.sh"])
    run([GUEST_EXECUTABLE, "--project-dir", REPO, "--out", GUEST])
    run([lua, NATIVE_RUNNER, "--guest", GUEST, "--out", NATIVE])
    guest_metadata, guest = index(load_jsonl(GUEST), GUEST_PRODUCER)
    native_metadata, native = index(load_jsonl(NATIVE), NATIVE_PRODUCER)
    if guest_metadata["rom_sha1"] != native_metadata["rom_sha1"]:
        raise OracleError(f"the two legs decoded different images: guest={guest_metadata['rom_sha1']}"
                          f" native={native_metadata['rom_sha1']}")
    exact, message, compared = compare(guest, native)
    if not exact:
        raise OracleError("first music register divergence: " + message)
    reject_mutations(guest, native)

    classes = {state: 0 for state in LIFECYCLE_STATES}
    for case in native.values():
        classes[case["lifecycle"]["state"]] += 1
    print(f"Music register oracle: {len(native)}/{REQUEST_COUNT} requests and "
          f"{compared}/{compared} ordered register writes exact; lifecycle "
          f"{classes['finished']} finished / {classes['looped']} looped / "
          f"{classes['active']} active at the {MAX_FRAMES_PER_CASE}-frame bound")
    return 0


def fixture(producer: str) -> list[dict[str, Any]]:
    """A well-formed corpus with the same shape the producer emits, for the mutation harness."""
    records: list[dict[str, Any]] = [{
        "record": "metadata", "schema": SCHEMA, "producer": producer,
        "rom_sha1": BASE_ROM_SHA1, "declared_cases": REQUEST_COUNT,
        "max_frames_per_case": MAX_FRAMES_PER_CASE,
    }]
    for request_id in range(REQUEST_FIRST_ID, REQUEST_COUNT + 1):
        # Three shapes, so the comparator's lifecycle fields and the mutation harness each have a
        # case to work on: a short one-shot, a repeating song, and a song still playing at the
        # producer's search bound.
        if request_id % 3 == 1:
            frames = [
                {"record": "frame", "request_id": request_id, "frame": 0,
                 "writes": [{"register": "channel_2_duty", "value": 0x80},
                            {"register": "stereo_pan", "value": 0xFF}]},
                {"record": "frame", "request_id": request_id, "frame": 1,
                 "writes": [{"register": "wave_00", "value": 0xBB}]},
            ]
            lifecycle = {"record": "lifecycle", "request_id": request_id, "state": "finished",
                         "frame_count": 2}
        elif request_id % 3 == 2:
            frames = [
                {"record": "frame", "request_id": request_id, "frame": frame,
                 "writes": [{"register": "channel_1_frequency_low", "value": 0x40 + frame}]}
                for frame in range(3)
            ]
            lifecycle = {"record": "lifecycle", "request_id": request_id, "state": "looped",
                         "frame_count": 3, "loop_start": 0, "loop_period": 3}
        else:
            frames = [
                {"record": "frame", "request_id": request_id, "frame": frame, "writes": []}
                for frame in range(MAX_FRAMES_PER_CASE)
            ]
            lifecycle = {"record": "lifecycle", "request_id": request_id, "state": "active",
                         "frame_count": MAX_FRAMES_PER_CASE}
        records.extend(frames)
        records.append(lifecycle)
    return records


def selftest() -> int:
    _, guest = index(fixture(GUEST_PRODUCER), GUEST_PRODUCER)
    _, native = index(fixture(NATIVE_PRODUCER), NATIVE_PRODUCER)
    exact, message, compared = compare(guest, native)
    if not exact:
        raise OracleError("equal music fixture was rejected: " + message)
    reject_mutations(guest, native)
    for description, corrupt in (
        ("a missing metadata record", lambda records: [r for r in records if r["record"] != "metadata"]),
        ("a truncated corpus", lambda records: records[:-1]),
        ("a duplicated request", lambda records: records + [copy.deepcopy(records[3])]),
        ("a duplicated lifecycle record", lambda records: _duplicate_lifecycle(records)),
        ("a frame record out of order", lambda records: _break_frame_order(records)),
        ("a frame record after its lifecycle record", lambda records: _append_after_lifecycle(records)),
        ("a write naming an unobserved register", lambda records: _rename_write(records)),
        ("a write that is not a byte", lambda records: _widen_write(records)),
        ("a loop that points past the last frame", lambda records: _break_loop(records)),
        ("a lifecycle that disagrees with its own frames", lambda records: _stretch_frames(records)),
        ("an active case short of the search bound", lambda records: _shorten_active(records)),
    ):
        records = corrupt(fixture(GUEST_PRODUCER))
        try:
            _, cases = index(records, GUEST_PRODUCER)
            for request_id, case in cases.items():
                validate_case(request_id, case["frames"], case["lifecycle"])
        except OracleError:
            pass
        else:
            raise OracleError(f"a guest trace with {description} was accepted")
    for description, bad_metadata in (
        ("a foreign schema", {"schema": "ffa.something-else/v1"}),
        ("a foreign producer", {"producer": "some-other-producer"}),
        ("a short case count", {"declared_cases": 29}),
        ("a different frame bound", {"max_frames_per_case": 1000}),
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
    duplicate_key.parent.mkdir(parents=True, exist_ok=True)
    duplicate_key.write_text(
        '{"record":"metadata","schema":"' + SCHEMA + '","producer":"' + GUEST_PRODUCER
        + '","producer":"' + GUEST_PRODUCER + '"}\n', encoding="utf-8")
    try:
        list(load_jsonl(duplicate_key))
    except OracleError:
        pass
    else:
        raise OracleError("a trace with a duplicate JSON key was accepted")
    finally:
        duplicate_key.unlink()
    print(f"Music register oracle selftest: {REQUEST_COUNT}/{REQUEST_COUNT} requests and "
          f"{compared}/{compared} fixture register writes accepted; {len(MUTATIONS)} mutations, eleven "
          "malformed corpora and six bad metadata records rejected")
    return 0


def _duplicate_lifecycle(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    lifecycle = [r for r in records if r["record"] == "lifecycle"]
    records.append(copy.deepcopy(lifecycle[0]))
    return records


def _break_frame_order(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record["record"] == "frame" and record["request_id"] == 1 and record["frame"] == 1:
            record["frame"] = 0
            break
    return records


def _append_after_lifecycle(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for position, record in enumerate(records):
        if record["record"] == "lifecycle" and record["request_id"] == 1:
            records.insert(position + 1, {"record": "frame", "request_id": 1, "frame": 99,
                                          "writes": []})
            break
    return records


def _rename_write(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record["record"] == "frame" and record["writes"]:
            record["writes"][0]["register"] = "channel_4_volume"
            break
    return records


def _widen_write(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record["record"] == "frame" and record["writes"]:
            record["writes"][0]["value"] = 256
            break
    return records


def _break_loop(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record["record"] == "lifecycle" and record["state"] == "looped":
            record["loop_start"] = record["frame_count"]
            record["loop_period"] = 0
            break
    return records


def _stretch_frames(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for record in records:
        if record["record"] == "lifecycle" and record["state"] == "finished":
            record["frame_count"] = record["frame_count"] + 1
            break
    return records


def _shorten_active(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    records = copy.deepcopy(records)
    for position, record in enumerate(records):
        if record["record"] == "lifecycle" and record["state"] == "active":
            records[position] = {**record, "frame_count": MAX_FRAMES_PER_CASE - 1}
            break
    return records


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, IndexError, TypeError, ValueError, OracleError,
            subprocess.CalledProcessError) as exc:
        print(f"Music register oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())