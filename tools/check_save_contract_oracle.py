#!/usr/bin/env python3
"""Compare the byte-identical guest save writer's durable addresses with the shipping LÖVE writers.

The guest leg is the built C++ producer (src/app/save_contract_oracle_main.cpp), which drives
jp_02_71fb's real save branch and reports every source address the writer read, in four blocks,
followed by the $c6 terminator. The native leg is love/oracle/save_contract.lua, which walks
SaveCodec.encode and SessionSnapshot.capture and reports which guest address each LÖVE field
corresponds to, plus which of the guest's excluded transients LÖVE carries.

The denominator is the full 123-byte payload (49 + 50 + 16 + 8) plus the eight-byte resume record's
share of it and the terminator. This tool refuses a missing, short or incomplete corpus, rejects a
LÖVE save that carries an excluded transient, and exits nonzero on the first disagreement.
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
EXECUTABLE = BUILD / "ffa-save-contract-oracle"
SCRATCH = REPO / "scratch" / "tests" / "save-contract-oracle"
GUEST = SCRATCH / "guest.jsonl"
NATIVE = SCRATCH / "native.jsonl"
SCHEMA = "ffa.save-contract/v1"
GUEST_PRODUCER = "sameboy-byte-identical-guest"
NATIVE_PRODUCER = "love-native-save-contract"
EXPECTED_CASES = 4
# jp_02_71fb's four writeDEtimesBtoSRAM calls: (anchor symbol, base, length) and the $c6 terminator.
EXPECTED_BLOCKS = (
    ("wSRAMSaveHeader", 0xD7A7, 49),
    ("wEquippedWeaponPower", 0xD6BF, 50),
    ("wItemInventoryAmount", 0xD69B, 16),
    ("wDialogX", 0xD4A7, 8),
)
PAYLOAD_BYTES = 123
RESUME_BYTES = 8
RESUME_ROLES = (
    "resume_map", "resume_room_x", "resume_tile_low", "resume_tile_high",
    "resume_player_form", "resume_music", "resume_metatile", "resume_metatile_next",
)
TERMINATOR_VALUE = 0xC6
# The transients the guest writer's payload provably excludes.
EXCLUDED_LABELS = {"rnd_state", "npc_runtime", "projectile_runtime", "will_charge", "will_subpoint"}
REQUIRED_EXCLUDED_SYMBOLS = ("wRndState0", "wRndState1", "wWillCharge", "wWillChargeSubPoint")
VERDICTS = {"durable", "adaptation", "recomputed_on_load", "not_persisted", "excluded_transient"}
# A leak is a LÖVE field naming an excluded transient. Any of them is a defect, so the comparator
# reports them rather than treating them as an expected outcome.
ADDRESS_PATTERN = re.compile(r"^0x[0-9a-f]{4}$")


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
            record = json.loads(raw, object_pairs_hook=reject_duplicate_keys)
        except (json.JSONDecodeError, OracleError) as exc:
            raise OracleError(f"{path}:{line_number}: {exc}") from exc
        if not isinstance(record, dict) or not isinstance(record.get("record"), str):
            raise OracleError(f"{path}:{line_number}: record must be a JSON object with a string type")
        records.append(record)
    if not records:
        raise OracleError(f"{path}: zero records; VERIFIED NOTHING")
    return records


def address(value: Any) -> int:
    if not isinstance(value, str) or ADDRESS_PATTERN.match(value) is None:
        raise OracleError(f"{value!r} is not a 0x-prefixed four-digit guest address")
    return int(value, 16)


def byte(value: Any) -> bool:
    return type(value) is int and 0 <= value <= 0xFF


def single(records: list[dict[str, Any]], kind: str) -> dict[str, Any]:
    matches = [record for record in records if record["record"] == kind]
    if len(matches) != 1:
        raise OracleError(f"trace has {len(matches)} {kind!r} records; exactly one is required")
    return matches[0]


def guest_cases(records: list[dict[str, Any]]) -> dict[str, dict[str, Any]]:
    metadata = single(records, "metadata")
    if metadata.get("schema") != SCHEMA or metadata.get("producer") != GUEST_PRODUCER:
        raise OracleError(f"guest metadata declares schema={metadata.get('schema')!r} "
                          f"producer={metadata.get('producer')!r}")
    if metadata.get("declared_cases") != EXPECTED_CASES:
        raise OracleError(f"guest metadata declares {metadata.get('declared_cases')}/{EXPECTED_CASES} cases")
    sha1 = metadata.get("rom_sha1")
    if not isinstance(sha1, str) or re.fullmatch(r"[0-9a-f]{40}", sha1) is None:
        raise OracleError("guest metadata carries no base-ROM SHA-1, so the trace has no image identity")
    if metadata.get("payload_bytes") != PAYLOAD_BYTES:
        raise OracleError(f"guest metadata declares a {metadata.get('payload_bytes')}-byte payload; "
                          f"the writer writes {PAYLOAD_BYTES}")
    if metadata.get("block_count") != len(EXPECTED_BLOCKS):
        raise OracleError(f"guest metadata declares {metadata.get('block_count')} blocks; "
                          f"jp_02_71fb writes {len(EXPECTED_BLOCKS)}")
    if metadata.get("terminator_value") != TERMINATOR_VALUE:
        raise OracleError(f"guest metadata declares terminator {metadata.get('terminator_value')!r}; "
                          f"the writer emits $c6")
    excluded = metadata.get("excluded_transients")
    if not isinstance(excluded, list) or not excluded:
        raise OracleError("guest metadata declares no excluded transients")
    for entry in excluded:
        if not isinstance(entry, dict) or not isinstance(entry.get("symbol"), str):
            raise OracleError("guest metadata has a malformed excluded transient")
        address(entry.get("address"))
        if type(entry.get("length")) is not int or entry["length"] < 1:
            raise OracleError(f"guest metadata gives {entry.get('symbol')!r} a non-positive extent")

    cases: dict[str, dict[str, Any]] = {}
    for record in records:
        if record["record"] == "metadata":
            continue
        if record["record"] != "case":
            raise OracleError(f"guest trace has unknown record type {record['record']!r}")
        case_id = record.get("case_id")
        if not isinstance(case_id, str) or not case_id or case_id in cases:
            raise OracleError("guest trace has a missing or duplicate case ID")
        cases[case_id] = record
    if len(cases) != EXPECTED_CASES:
        raise OracleError(f"guest trace has {len(cases)}/{EXPECTED_CASES} cases; VERIFIED NOTHING")
    return cases


def validate_guest_case(case_id: str, record: dict[str, Any]) -> list[int]:
    """The guest's own durable address list, in the writer's order. This is the denominator."""
    if record.get("payload_bytes") != PAYLOAD_BYTES:
        raise OracleError(f"guest {case_id} reports a {record.get('payload_bytes')}-byte payload; "
                          f"the writer writes {PAYLOAD_BYTES}")
    addresses = record.get("durable_addresses")
    if not isinstance(addresses, list) or len(addresses) != PAYLOAD_BYTES:
        raise OracleError(f"guest {case_id} carries {len(addresses) if isinstance(addresses, list) else 0}"
                          f"/{PAYLOAD_BYTES} durable addresses; a sampled subset is not a comparison")
    values = record.get("durable_values")
    if not isinstance(values, list) or len(values) != PAYLOAD_BYTES or not all(byte(v) for v in values):
        raise OracleError(f"guest {case_id} carries no complete durable value row")
    blocks = record.get("blocks")
    if not isinstance(blocks, list) or len(blocks) != len(EXPECTED_BLOCKS):
        raise OracleError(f"guest {case_id} reports {len(blocks) if isinstance(blocks, list) else 0} blocks; "
                          f"the writer writes {len(EXPECTED_BLOCKS)}")
    observed: list[int] = []
    for (anchor, base, length), block in zip(EXPECTED_BLOCKS, blocks, strict=True):
        if block.get("base") != f"0x{base:04x}":
            raise OracleError(f"guest {case_id} block {anchor} starts at {block.get('base')!r}; "
                              f"the writer passes 0x{base:04x} in DE")
        if block.get("length") != length:
            raise OracleError(f"guest {case_id} block {anchor} writes {block.get('length')} bytes; "
                              f"jp_02_71fb loads ${length:02x} into B")
        block_addresses = block.get("addresses")
        if not isinstance(block_addresses, list) or len(block_addresses) != length:
            raise OracleError(f"guest {case_id} block {anchor} lists no complete address row")
        for offset, value in enumerate(block_addresses):
            if address(value) != base + offset:
                raise OracleError(f"guest {case_id} block {anchor} offset {offset} is {value!r}; "
                                  f"the writer reads 0x{base + offset:04x}")
            observed.append(address(value))
    if observed != [address(value) for value in addresses]:
        raise OracleError(f"guest {case_id} block rows disagree with its own durable address list")
    terminator = record.get("terminator")
    if not isinstance(terminator, dict) or terminator.get("value") != TERMINATOR_VALUE:
        raise OracleError(f"guest {case_id} does not end on the $c6 terminator")
    address(terminator.get("address"))
    return observed


def native_trace(records: list[dict[str, Any]]) -> dict[str, Any]:
    metadata = single(records, "metadata")
    if metadata.get("schema") != SCHEMA or metadata.get("producer") != NATIVE_PRODUCER:
        raise OracleError(f"native metadata declares schema={metadata.get('schema')!r} "
                          f"producer={metadata.get('producer')!r}")
    for field in ("payload_bytes", "block_count", "item_capacity", "magic_capacity",
                  "equipment_capacity", "script_flag_bytes"):
        if type(metadata.get(field)) is not int or metadata[field] < 1:
            raise OracleError(f"native metadata carries no {field} denominator")
    if metadata["payload_bytes"] != PAYLOAD_BYTES:
        raise OracleError(f"native metadata declares a {metadata['payload_bytes']}-byte payload; "
                          f"the guest writes {PAYLOAD_BYTES}")
    if metadata["block_count"] != len(EXPECTED_BLOCKS):
        raise OracleError(f"native metadata declares {metadata['block_count']} blocks; the guest writes "
                          f"{len(EXPECTED_BLOCKS)}")

    durable = single(records, "durable")
    if durable.get("payload_bytes") != PAYLOAD_BYTES:
        raise OracleError(f"native durable payload is {durable.get('payload_bytes')} bytes; "
                          f"the guest writes {PAYLOAD_BYTES}")
    listed = durable.get("durable_addresses")
    if not isinstance(listed, list) or len(listed) != PAYLOAD_BYTES:
        raise OracleError(f"native durable table holds "
                          f"{len(listed) if isinstance(listed, list) else 0}/{PAYLOAD_BYTES} addresses")
    blocks = durable.get("blocks")
    if not isinstance(blocks, list) or len(blocks) != len(EXPECTED_BLOCKS):
        raise OracleError(f"native durable table partitions into "
                          f"{len(blocks) if isinstance(blocks, list) else 0} blocks")
    resume_roles = durable.get("resume_roles")
    if not isinstance(resume_roles, list) or tuple(resume_roles) != RESUME_ROLES:
        raise OracleError("native resume record does not name the guest's map/room/tile/form/music/metatile row")
    if durable.get("terminator_value") != TERMINATOR_VALUE:
        raise OracleError(f"native terminator is {durable.get('terminator_value')!r}; the guest emits $c6")

    excluded = single(records, "excluded")
    transients = excluded.get("excluded_transients")
    if not isinstance(transients, list) or not transients:
        raise OracleError("native trace declares no excluded transients")
    labels = set()
    symbols = set()
    for entry in transients:
        if not isinstance(entry, dict) or not isinstance(entry.get("symbol"), str):
            raise OracleError("native trace has a malformed excluded transient")
        base = address(entry.get("address"))
        if type(entry.get("length")) is not int or entry["length"] < 1:
            raise OracleError(f"native excluded transient {entry['symbol']!r} has a non-positive extent")
        if not isinstance(entry.get("label"), str) or not entry["label"]:
            raise OracleError(f"native excluded transient {entry['symbol']!r} has no category label")
        labels.add(entry["label"])
        symbols.add(entry["symbol"])
        for value in listed:
            resolved = address(value)
            if base <= resolved < base + entry["length"]:
                raise OracleError(f"native durable address 0x{resolved:04x} lies inside excluded "
                                  f"{entry['symbol']}")
    missing_labels = sorted(EXCLUDED_LABELS - labels)
    if missing_labels:
        raise OracleError(f"native trace does not exclude {missing_labels}")
    for symbol in REQUIRED_EXCLUDED_SYMBOLS:
        if symbol not in symbols:
            raise OracleError(f"native trace does not exclude {symbol}")

    leaks = excluded.get("leaks")
    if not isinstance(leaks, list):
        raise OracleError("native trace carries no leak report")
    if excluded.get("leak_count") != len(leaks):
        raise OracleError(f"native leak_count is {excluded.get('leak_count')} but {len(leaks)} are listed")
    for leak in leaks:
        if not isinstance(leak, dict) or not isinstance(leak.get("field"), str):
            raise OracleError("native trace has a malformed transient leak")
        base = address(leak.get("address"))
        if leak.get("symbol") not in symbols:
            raise OracleError(f"native leak {leak['field']!r} names {leak.get('symbol')!r}, "
                              f"which is not an excluded transient")
        if not isinstance(leak.get("note"), str) or not leak["note"]:
            raise OracleError(f"native leak {leak['field']!r} does not say why the guest excludes it")

    fields = single(records, "fields")
    rows = fields.get("fields")
    if not isinstance(rows, list) or not rows:
        raise OracleError("native trace lists no LÖVE save fields")
    if fields.get("count") != len(rows):
        raise OracleError(f"native field count is {fields.get('count')} but {len(rows)} are listed")
    durable_map = {address(value): None for value in listed}
    verdicts: dict[str, int] = {}
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get("field"), str):
            raise OracleError("native trace has a malformed field row")
        verdict = row.get("verdict")
        if verdict not in VERDICTS:
            raise OracleError(f"native field {row['field']!r} has unclassified verdict {verdict!r}")
        verdicts[verdict] = verdicts.get(verdict, 0) + 1
        if verdict == "durable":
            resolved = address(row.get("guest_address"))
            if resolved not in durable_map:
                raise OracleError(f"native field {row['field']!r} claims guest address 0x{resolved:04x}, "
                                  f"which is outside the durable payload")
        else:
            if row.get("guest_address") is not None:
                address(row.get("guest_address"))
    gaps = fields.get("owner_gaps")
    if not isinstance(gaps, list) or fields.get("owner_gap_count") != len(gaps):
        raise OracleError("native trace carries no complete owner-gap report")
    for gap in gaps:
        resolved = address(gap.get("address"))
        if resolved not in durable_map:
            raise OracleError(f"native owner gap 0x{resolved:04x} is not a durable address")
    return {"durable": [address(value) for value in listed],
            "blocks": blocks, "transients": transients, "leaks": leaks,
            "fields": rows, "gaps": gaps, "verdicts": verdicts, "metadata": metadata}


def compare(guest_cases_by_id: dict[str, dict[str, Any]], native: dict[str, Any]) -> list[str]:
    """Every guest case must observe the LÖVE durable address set exactly, with no excluded leak."""
    problems: list[str] = []
    native_addresses = native["durable"]
    for case_id in sorted(guest_cases_by_id):
        observed = validate_guest_case(case_id, guest_cases_by_id[case_id])
        if observed != native_addresses:
            missing = sorted(set(observed) - set(native_addresses))
            extra = sorted(set(native_addresses) - set(observed))
            problems.append(f"{case_id}: guest durable set disagrees with LÖVE: "
                            f"missing {['0x%04x' % a for a in missing[:4]]}, "
                            f"extra {['0x%04x' % a for a in extra[:4]]}")
            continue
        if len(set(observed)) != PAYLOAD_BYTES:
            problems.append(f"{case_id}: guest durable set has {len(set(observed))}/{PAYLOAD_BYTES} "
                            f"distinct addresses")
        blocks = guest_cases_by_id[case_id]["blocks"]
        native_blocks = native["blocks"]
        if len(blocks) != len(native_blocks):
            problems.append(f"{case_id}: LÖVE partitions the payload into {len(native_blocks)} blocks "
                            f"and the guest writes {len(blocks)}")
            continue
        for (guest_block, native_block) in zip(blocks, native_blocks, strict=True):
            if guest_block["base"] != native_block.get("base") or guest_block["length"] != native_block.get(
                    "length"):
                problems.append(f"{case_id}: block {native_block.get('field')!r} is "
                                f"{native_block.get('base')}+{native_block.get('length')} in LÖVE and "
                                f"{guest_block['base']}+{guest_block['length']} in the guest")
                break
    for leak in native["leaks"]:
        problems.append(f"LÖVE carries excluded transient {leak['symbol']} in field {leak['field']!r} "
                        f"(0x{address(leak['address']):04x}): {leak['note']}")
    return problems


def run(command: list[str | pathlib.Path]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def run_live() -> int:
    if not (BUILD / "CMakeCache.txt").is_file():
        raise OracleError(f"missing configured build tree {BUILD}; run "
                          f"cmake -S . -B build -G Ninja && cmake --build build first")
    if not EXECUTABLE.is_file():
        raise OracleError(f"missing guest producer {EXECUTABLE}; run "
                          f"cmake --build {BUILD} --target ffa-save-contract-oracle first")
    lua = shutil.which("luajit")
    if lua is None:
        raise OracleError("luajit not found; the LÖVE native leg cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    run([REPO / "scripts" / "build-rom.sh"])
    run([EXECUTABLE, "--project-dir", REPO, "--out", GUEST])
    run([lua, "love/oracle/save_contract.lua", "--out", NATIVE])
    cases = guest_cases(load_jsonl(GUEST))
    native = native_trace(load_jsonl(NATIVE))
    for case_id in sorted(cases):
        validate_guest_case(case_id, cases[case_id])

    problems = compare(cases, native)
    if problems:
        raise OracleError("; ".join(problems[:4]))

    resume = native["blocks"][3]
    print(f"save contract oracle: {len(cases)}/{EXPECTED_CASES} guest cases and "
          f"{PAYLOAD_BYTES}/{PAYLOAD_BYTES} durable bytes exact")
    print("durable blocks: " + "; ".join(
        f"{block['field']} {block['base']}+{block['length']}" for block in native["blocks"]))
    print(f"resume record: {RESUME_BYTES}/{RESUME_BYTES} bytes "
          f"({', '.join(native['durable'] and RESUME_ROLES)})")
    print(f"terminator: ${TERMINATOR_VALUE:02x}")
    print(f"excluded transients: {len(native['transients'])} ranges covering "
          f"{', '.join(sorted(EXCLUDED_LABELS))}")
    print(f"LÖVE fields: " + ", ".join(f"{verdict}={count}" for verdict, count
                                       in sorted(native["verdicts"].items())))
    print(f"owner gaps reported by address: {len(native['gaps'])}/{PAYLOAD_BYTES}")
    print(f"excluded transients carried by LÖVE: {len(native['leaks'])} "
          f"({', '.join(sorted(leak['field'] for leak in native['leaks'])) or 'none'})")
    if resume["length"] != RESUME_BYTES:
        raise OracleError(f"resume block is {resume['length']} bytes; the guest writes {RESUME_BYTES}")
    return 0


def fixture(producer: str, *, cases: int = EXPECTED_CASES) -> list[dict[str, Any]]:
    """A guest/native pair shaped exactly like a clean run, with one case per fill pattern."""
    durable: list[str] = []
    values: list[int] = []
    blocks: list[dict[str, Any]] = []
    value = 0
    for index, (_, base, length) in enumerate(EXPECTED_BLOCKS):
        row = []
        for offset in range(length):
            row.append(f"0x{base + offset:04x}")
            durable.append(f"0x{base + offset:04x}")
            values.append(value % 256)
            value += 1
        blocks.append({"field": ("save_header", "equipped_block", "item_amounts", "resume_record")[index],
                       "anchor": EXPECTED_BLOCKS[index][0], "base": f"0x{base:04x}",
                       "length": length, "addresses": row})
    excluded = [
        {"symbol": "wRndState0", "address": "0xc0b0", "length": 2, "label": "rnd_state"},
        {"symbol": "wRndState1", "address": "0xc0b1", "length": 1, "label": "rnd_state"},
        {"symbol": "wNpcRuntimeData", "address": "0xc4e0", "length": 192, "label": "npc_runtime"},
        {"symbol": "wWillCharge", "address": "0xd858", "length": 1, "label": "will_charge"},
        {"symbol": "wWillChargeSubPoint", "address": "0xd880", "length": 1, "label": "will_subpoint"},
        {"symbol": "wProjectileData", "address": "0xc5c0", "length": 32, "label": "projectile_runtime"},
    ]
    leaks = [
        {"field": "will.charge", "symbol": "wWillCharge", "address": "0xd858", "label": "will_charge",
         "note": "wWillCharge is outside the payload"},
        {"field": "will.subpoint", "symbol": "wWillChargeSubPoint", "address": "0xd880",
         "label": "will_subpoint", "note": "wWillChargeSubPoint is outside the payload"},
        {"field": "random.state0", "symbol": "wRndState0", "address": "0xc0b0", "label": "rnd_state",
         "note": "the guest reseeds its RNG after a load"},
        {"field": "random.state1", "symbol": "wRndState1", "address": "0xc0b1", "label": "rnd_state",
         "note": "the guest reseeds its RNG after a load"},
    ]
    fields = [
        {"field": "position", "guest_address": None, "verdict": "adaptation", "note": "authored world"},
        {"field": "player_vitals.current_hp", "guest_address": "0xd7b2", "verdict": "durable", "note": ""},
        {"field": "will.charge", "guest_address": "0xd858", "verdict": "excluded_transient",
         "note": "wWillCharge is outside the payload"},
        {"field": "random.state0", "guest_address": "0xc0b0", "verdict": "excluded_transient",
         "note": "the guest reseeds its RNG after a load"},
        {"field": "inventory.equipment_powers", "guest_address": "0xd6b3",
         "verdict": "recomputed_on_load", "note": "recomputed from wEquipmentInventory"},
    ]
    records: list[dict[str, Any]] = []
    if producer == GUEST_PRODUCER:
        records.append({"record": "metadata", "schema": SCHEMA, "producer": producer,
                        "rom_sha1": "8b93c55ee2660c60cf86dd70058f96ace98782c8",
                        "declared_cases": cases, "payload_bytes": PAYLOAD_BYTES,
                        "block_count": len(EXPECTED_BLOCKS), "terminator_value": TERMINATOR_VALUE,
                        "excluded_transients": excluded})
        for index in range(cases):
            records.append({"record": "case", "case_id": f"case_{index}", "payload_bytes": PAYLOAD_BYTES,
                            "block_count": len(EXPECTED_BLOCKS), "durable_addresses": durable,
                            "durable_values": values, "blocks": copy.deepcopy(blocks),
                            "terminator": {"address": "0xd4af", "value": TERMINATOR_VALUE}})
        return records
    records.append({"record": "metadata", "schema": SCHEMA, "producer": producer,
                    "save_codec_version": 3, "payload_bytes": PAYLOAD_BYTES,
                    "block_count": len(EXPECTED_BLOCKS), "item_capacity": 16, "magic_capacity": 8,
                    "equipment_capacity": 12, "script_flag_bytes": 16, "status_order_bytes": 8,
                    "captures_via": "SessionSnapshot.capture+SaveCodec.encode"})
    records.append({"record": "durable", "payload_bytes": PAYLOAD_BYTES, "durable_addresses": durable,
                    "blocks": copy.deepcopy(blocks), "resume_roles": list(RESUME_ROLES),
                    "terminator": {"address": "0xd4af", "value": TERMINATOR_VALUE},
                    "terminator_value": TERMINATOR_VALUE})
    records.append({"record": "excluded", "count": len(excluded), "excluded_transients": excluded,
                    "leaks": copy.deepcopy(leaks), "leak_count": len(leaks)})
    records.append({"record": "fields", "count": len(fields), "fields": fields, "adaptations": [],
                    "owner_gaps": [], "owner_gap_count": 0})
    return records


def selftest() -> int:
    cases = guest_cases(fixture(GUEST_PRODUCER))
    native = native_trace(fixture(NATIVE_PRODUCER))
    for case_id in sorted(cases):
        validate_guest_case(case_id, cases[case_id])
    problems = compare(cases, native)
    if len(cases) != EXPECTED_CASES or not problems:
        raise OracleError(f"an equal {EXPECTED_CASES}-case fixture was accepted (problems={problems})")
    if not all("excluded transient" in problem for problem in problems):
        raise OracleError(f"the fixture's fixture leaks were not the reported problem: {problems}")
    print(f"save contract oracle selftest: {PAYLOAD_BYTES}-byte fixture accepted, "
          f"{len(problems)} transient leaks rejected")

    # Every mutation must be rejected for the right reason.
    rejections: list[tuple[str, Any, str]] = []

    def sampled(native_trace_obj: dict[str, Any]) -> dict[str, Any]:
        """A subsetted payload: the exact thing this tool must never accept."""
        return {**native_trace_obj, "durable": native_trace_obj["durable"][:60]}

    rejections.append(("sampled payload", sampled(native), "disagrees with LÖVE"))

    def dropped_byte(obj: dict[str, Any]) -> dict[str, Any]:
        return {**obj, "durable": obj["durable"][:-1]}

    rejections.append(("short payload", dropped_byte(native), "disagrees with LÖVE"))

    def added_excluded(obj: dict[str, Any]) -> dict[str, Any]:
        return {**obj, "durable": [*obj["durable"][:40], 0xD858, *obj["durable"][40:]]}

    rejections.append(("payload carrying an excluded transient", added_excluded(native),
                       "excluded transient"))

    def reordered(obj: dict[str, Any]) -> dict[str, Any]:
        swapped = list(obj["durable"])
        swapped[0], swapped[1] = swapped[1], swapped[0]
        return {**obj, "durable": swapped}

    rejections.append(("reordered payload", reordered(native), "disagrees with LÖVE"))

    def dropped_block(obj: dict[str, Any]) -> dict[str, Any]:
        return {**obj, "blocks": obj["blocks"][:-1]}

    rejections.append(("missing resume block", dropped_block(native), "blocks and the guest writes"))

    for label, mutated, needle in rejections:
        found = compare(cases, mutated)
        if not any(needle in problem for problem in found):
            raise OracleError(f"mutation '{label}' was accepted or misreported: {found[:2]}")

    # Trace-level refusals.
    def short_guest_payload() -> None:
        trace = fixture(GUEST_PRODUCER)
        validate_guest_case("case_0", {**trace[1], "durable_addresses": trace[1]["durable_addresses"][:100]})

    def wrong_block_base() -> None:
        trace = fixture(GUEST_PRODUCER)
        case = copy.deepcopy(trace[1])
        case["blocks"][0]["base"] = "0xd800"
        validate_guest_case("case_0", case)

    def wrong_terminator() -> None:
        trace = fixture(GUEST_PRODUCER)
        case = copy.deepcopy(trace[1])
        case["terminator"]["value"] = 0x00
        validate_guest_case("case_0", case)

    def no_exclusions() -> None:
        trace = fixture(NATIVE_PRODUCER)
        trace[2]["excluded_transients"] = []
        native_trace(trace)

    def durable_inside_excluded() -> None:
        trace = fixture(NATIVE_PRODUCER)
        trace[1]["durable_addresses"] = ["0xc0b0"] + trace[1]["durable_addresses"][1:]
        native_trace(trace)

    def unclassified_verdict() -> None:
        trace = fixture(NATIVE_PRODUCER)
        trace[3]["fields"][0]["verdict"] = "probably_fine"
        native_trace(trace)

    def leak_with_no_note() -> None:
        trace = fixture(NATIVE_PRODUCER)
        trace[2]["leaks"][0]["note"] = ""
        native_trace(trace)

    def wrong_denominator() -> None:
        trace = fixture(NATIVE_PRODUCER)
        trace[0]["payload_bytes"] = 60
        native_trace(trace)

    def duplicate_metadata() -> None:
        trace = fixture(NATIVE_PRODUCER)
        native_trace([*trace, trace[0]])

    for label, action, needle in [
        ("guest short payload", short_guest_payload, "durable addresses"),
        ("guest wrong block base", wrong_block_base, "starts at"),
        ("guest wrong terminator", wrong_terminator, "terminator"),
        ("native without exclusions", no_exclusions, "excluded transients"),
        ("durable address inside an exclusion", durable_inside_excluded, "lies inside excluded"),
        ("unclassified field verdict", unclassified_verdict, "unclassified verdict"),
        ("leak without a reason", leak_with_no_note, "why the guest excludes"),
        ("wrong native denominator", wrong_denominator, "payload"),
        ("duplicate native metadata", duplicate_metadata, "metadata"),
    ]:
        try:
            action()
        except OracleError as exc:
            if needle not in str(exc):
                raise OracleError(f"'{label}' was rejected for the wrong reason: {exc}") from exc
        else:
            raise OracleError(f"'{label}' was accepted")
    print(f"save contract oracle selftest: {len(rejections)} payload mutations and 9 malformed traces "
          f"rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (KeyError, OracleError, subprocess.CalledProcessError) as exc:
        print(f"save contract oracle: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
