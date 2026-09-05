#!/usr/bin/env python3
"""Compare native music sequencing with the live FFA sound engine."""

from __future__ import annotations

import argparse
import copy
import dataclasses
import json
import pathlib
import subprocess
from typing import Any

from check_godot_project import find_godot


REPO = pathlib.Path(__file__).resolve().parents[1]
BUILD = REPO / "build"
SCRATCH = REPO / "scratch" / "tests" / "music-register"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.music-register-lifecycle/v2"
REQUEST_COUNT = 30
MAX_FRAMES_PER_REQUEST = 30_000
BASE_REGISTERS = {
    "channel_1_duty",
    "channel_1_volume",
    "channel_1_frequency_low",
    "channel_1_frequency_high",
    "channel_2_duty",
    "channel_2_volume",
    "channel_2_frequency_low",
    "channel_2_frequency_high",
    "channel_3_enable",
    "channel_3_volume",
    "channel_3_frequency_low",
    "channel_3_frequency_high",
    "stereo_pan",
}
VALID_REGISTERS = BASE_REGISTERS | {f"wave_{index:02d}" for index in range(16)}


class OracleError(RuntimeError):
    pass


@dataclasses.dataclass(frozen=True)
class Lifecycle:
    state: str
    frame_count: int
    loop_start: int | None = None
    loop_period: int | None = None


@dataclasses.dataclass
class RequestTrace:
    frames: list[list[dict[str, Any]]]
    lifecycle: Lifecycle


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
        if not isinstance(value, dict):
            raise OracleError(f"{path}:{line_number}: expected an object")
        records.append(value)
    if not records:
        raise OracleError(f"{path}: zero records; VERIFIED NOTHING")
    return records


def index(
    records: list[dict[str, Any]], producer: str
) -> dict[int, RequestTrace]:
    metadata = [record for record in records if record.get("record") == "metadata"]
    if (
        len(metadata) != 1
        or metadata[0].get("schema") != SCHEMA
        or metadata[0].get("producer") != producer
        or metadata[0].get("declared_cases") != REQUEST_COUNT
        or metadata[0].get("max_frames_per_case") != MAX_FRAMES_PER_REQUEST
    ):
        raise OracleError(
            f"{producer} needs one {SCHEMA} metadata record declaring "
            f"{REQUEST_COUNT} cases with a {MAX_FRAMES_PER_REQUEST}-frame cycle-search limit"
        )
    frames: dict[tuple[int, int], list[dict[str, Any]]] = {}
    lifecycles: dict[int, Lifecycle] = {}
    for record in records:
        if record.get("record") == "metadata":
            continue
        request_id = record.get("request_id")
        if type(request_id) is not int or not 1 <= request_id <= REQUEST_COUNT:
            raise OracleError(f"{producer} has a record with an invalid request ID")
        if record.get("record") == "frame":
            frame = record.get("frame")
            writes = record.get("writes")
            key = (request_id, frame)
            if (
                set(record) != {"record", "request_id", "frame", "writes"}
                or type(frame) is not int
                or not 0 <= frame < MAX_FRAMES_PER_REQUEST
                or key in frames
                or not isinstance(writes, list)
            ):
                raise OracleError(f"{producer} has an unknown, malformed, or duplicate frame")
            for write in writes:
                if (
                    not isinstance(write, dict)
                    or set(write) != {"register", "value"}
                    or write.get("register") not in VALID_REGISTERS
                    or type(write.get("value")) is not int
                    or not 0 <= write["value"] <= 0xFF
                ):
                    raise OracleError(
                        f"{producer} request {request_id} frame {frame} has a malformed write"
                    )
            frames[key] = writes
            continue
        if record.get("record") != "lifecycle" or request_id in lifecycles:
            raise OracleError(f"{producer} has an unknown or duplicate lifecycle record")
        state = record.get("state")
        frame_count = record.get("frame_count")
        if (
            state not in {"finished", "halted", "looped", "active"}
            or type(frame_count) is not int
            or not 1 <= frame_count <= MAX_FRAMES_PER_REQUEST
        ):
            raise OracleError(f"{producer} request {request_id} has a malformed lifecycle")
        loop_start = record.get("loop_start")
        loop_period = record.get("loop_period")
        if state == "looped":
            if (
                set(record)
                != {"record", "request_id", "state", "frame_count", "loop_start", "loop_period"}
                or type(loop_start) is not int
                or type(loop_period) is not int
                or loop_start < 0
                or loop_period <= 0
                or loop_start + loop_period != frame_count
            ):
                raise OracleError(f"{producer} request {request_id} has malformed loop closure")
        elif set(record) != {"record", "request_id", "state", "frame_count"}:
            raise OracleError(f"{producer} request {request_id} has unexpected lifecycle fields")
        lifecycles[request_id] = Lifecycle(state, frame_count, loop_start, loop_period)
    if len(lifecycles) != REQUEST_COUNT:
        missing = sorted(set(range(1, REQUEST_COUNT + 1)) - lifecycles.keys())
        raise OracleError(
            f"{producer} lifecycle coverage is {len(lifecycles)}/{REQUEST_COUNT}; missing={missing[:5]}"
        )
    result: dict[int, RequestTrace] = {}
    for request_id, lifecycle in lifecycles.items():
        expected_frames = {(request_id, frame) for frame in range(lifecycle.frame_count)}
        actual_frames = {key for key in frames if key[0] == request_id}
        if actual_frames != expected_frames:
            missing = sorted(expected_frames - actual_frames)
            extra = sorted(actual_frames - expected_frames)
            raise OracleError(
                f"{producer} request ${request_id:02x} frame coverage is "
                f"{len(actual_frames)}/{lifecycle.frame_count}; missing={missing[:5]} extra={extra[:5]}"
            )
        result[request_id] = RequestTrace(
            [frames[(request_id, frame)] for frame in range(lifecycle.frame_count)], lifecycle
        )
    return result


def compare(
    guest: dict[int, RequestTrace],
    native: dict[int, RequestTrace],
) -> tuple[bool, str]:
    for request_id in range(1, REQUEST_COUNT + 1):
        guest_trace = guest[request_id]
        native_trace = native[request_id]
        if guest_trace.lifecycle.state != native_trace.lifecycle.state:
            return False, (
                f"request ${request_id:02x} lifecycle differs: "
                f"guest={guest_trace.lifecycle} native={native_trace.lifecycle}"
            )
        if guest_trace.lifecycle.state == "looped":
            if guest_trace.lifecycle.loop_period != native_trace.lifecycle.loop_period:
                return False, (
                    f"request ${request_id:02x} loop period differs: "
                    f"guest={guest_trace.lifecycle.loop_period} native={native_trace.lifecycle.loop_period}"
                )
            frame_count = max(guest_trace.lifecycle.frame_count, native_trace.lifecycle.frame_count)
        else:
            if guest_trace.lifecycle != native_trace.lifecycle:
                return False, (
                    f"request ${request_id:02x} lifecycle differs: "
                    f"guest={guest_trace.lifecycle} native={native_trace.lifecycle}"
                )
            frame_count = guest_trace.lifecycle.frame_count
        for frame in range(frame_count):
            guest_writes = _project_frame(guest_trace, frame)
            native_writes = _project_frame(native_trace, frame)
            if guest_writes != native_writes:
                return False, f"request ${request_id:02x} frame {frame} register writes differ"
    return True, ""


def _project_frame(trace: RequestTrace, frame: int) -> list[dict[str, Any]]:
    if frame < len(trace.frames):
        return trace.frames[frame]
    lifecycle = trace.lifecycle
    if lifecycle.state != "looped" or lifecycle.loop_start is None or lifecycle.loop_period is None:
        raise OracleError(f"cannot project frame {frame} beyond a {lifecycle.state} trace")
    projected = lifecycle.loop_start + (frame - lifecycle.loop_start) % lifecycle.loop_period
    return trace.frames[projected]


def fixture(producer: str) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = [
        {
            "record": "metadata",
            "schema": SCHEMA,
            "producer": producer,
            "rom_sha1": "fixture",
            "declared_cases": REQUEST_COUNT,
            "max_frames_per_case": MAX_FRAMES_PER_REQUEST,
        }
    ]
    for request_id in range(1, REQUEST_COUNT + 1):
        for frame in range(2):
            writes = []
            if frame == 0:
                writes = [{"register": "channel_2_frequency_low", "value": request_id}]
            records.append(
                {
                    "record": "frame",
                    "request_id": request_id,
                    "frame": frame,
                    "writes": writes,
                }
            )
        records.append(
            {
                "record": "lifecycle",
                "request_id": request_id,
                "state": "looped",
                "frame_count": 2,
                "loop_start": 0,
                "loop_period": 2,
            }
        )
    return records


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    godot = find_godot()
    if godot is None:
        raise OracleError("Godot 4 executable not found")
    executable = BUILD / "ffa-music-register-oracle"
    if not executable.is_file():
        raise OracleError(f"missing oracle executable {executable}; build the project first")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run([executable, "--out", GUEST])
    run(
        [
            godot,
            "--headless",
            "--path",
            REPO,
            "--script",
            "res://godot/audio/music_register_oracle_runner.gd",
            "--",
            "--out",
            NATIVE,
        ]
    )
    guest = index(load_jsonl(GUEST), "sameboy-byte-identical-guest")
    native = index(load_jsonl(NATIVE), "godot-native-music-sequencer")
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError(message)
    frame_count = sum(len(trace.frames) for trace in guest.values())
    write_count = sum(len(writes) for trace in guest.values() for writes in trace.frames)
    if write_count == 0:
        raise OracleError(f"{frame_count} frames produced zero register writes; VERIFIED NOTHING")
    lifecycle_counts = {
        state: sum(trace.lifecycle.state == state for trace in guest.values())
        for state in ("finished", "halted", "looped", "active")
    }
    print(
        f"Music register oracle: exact {REQUEST_COUNT}/{REQUEST_COUNT} requests, "
        f"{frame_count} frames, {write_count} writes; "
        f"{lifecycle_counts['finished']} finished, {lifecycle_counts['halted']} halted, "
        f"{lifecycle_counts['looped']} looped, {lifecycle_counts['active']} active"
    )
    return 0


def selftest() -> int:
    guest = index(fixture("sameboy-byte-identical-guest"), "sameboy-byte-identical-guest")
    native = index(fixture("godot-native-music-sequencer"), "godot-native-music-sequencer")
    exact, message = compare(guest, native)
    if not exact:
        raise OracleError("equal fixture rejected: " + message)
    mutated = copy.deepcopy(native)
    mutated[0x1C].frames[0][0]["value"] ^= 1
    detected, message = compare(guest, mutated)
    if detected or "request $1c frame 0" not in message:
        raise OracleError("register mutation was not identified")
    lifecycle_mutation = copy.deepcopy(native)
    lifecycle_mutation[0x07].lifecycle = Lifecycle("finished", 2)
    detected, message = compare(guest, lifecycle_mutation)
    if detected or "request $07 lifecycle differs" not in message:
        raise OracleError("lifecycle mutation was not identified")
    incomplete = fixture("godot-native-music-sequencer")[:-1]
    try:
        index(incomplete, "godot-native-music-sequencer")
    except OracleError:
        pass
    else:
        raise OracleError("missing lifecycle record was accepted")
    print(
        "Music register comparator selftest: equality accepted; register/lifecycle mutations and "
        "missing lifecycle rejected"
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    try:
        return selftest() if args.selftest else run_live()
    except (OracleError, subprocess.CalledProcessError) as exc:
        print(f"Music register oracle FAILED: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
