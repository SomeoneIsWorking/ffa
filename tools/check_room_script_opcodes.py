#!/usr/bin/env python3
"""Measure the LÖVE room-script interpreter's opcode coverage against the guest's own dispatcher.

The guest does not have a table of "room script operations": it has `scriptOpcodeTable`, 256 words
at bank $02 $4576, and `getScriptOpcodeFunction` (bank02 $4567) indexes it with the opcode byte
doubled. That table is the authority for both what an opcode means and how many opcodes exist at
all, so this reads it out of the ROM rather than counting anything in the port.

Three legs, and all three have to agree:

* the guest dispatcher, read from `third_party/FFA-Disassembly/rom.gb` at bank $02 $4576, giving
  256 opcode -> bank $00 handler words. Every entry is checked against the disassembly's own symbol
  table, so the port's `handler` column is verified against rgblink's output rather than trusted;
* the port's opcode table, read out of the shipping decoder
  (`love/assets/room_story_program.lua`) so the numerator is the code that runs, not a copy of it;
* the decoded instruction stream for real scripts -- every entry of the 1354-word script-pointer
  table the guest's `runScriptByIndex` can start, plus every authored map's room-script corpus -- taken
  from the same decoder the product uses.

Every instruction in that stream is checked three ways: its opcode is a dispatch entry, the handler
address the decoder reports for it is the address that entry holds, and the byte at the address the
decoder claims is that same opcode. An instruction whose boundaries or handler disagree is a
divergence, and so is an opcode the port names that the guest's dispatcher points somewhere else.

It prints the denominator rather than a percentage: "N of M opcodes execute", M counted from the
dispatch table, plus how many of the N the real corpus actually reaches and what the rest still
refuse.
"""

from __future__ import annotations

import argparse
import collections
import hashlib
import json
import pathlib
import re
import shutil
import subprocess
import sys
from typing import Any


REPO = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO / "tools"))
sys.path.insert(0, str(REPO / "tools" / "extract"))

DISASSEMBLY = REPO / "third_party" / "FFA-Disassembly"
ROM = DISASSEMBLY / "rom.gb"
SYMBOLS = DISASSEMBLY / "rom.sym"
SCRATCH = REPO / "scratch" / "tests" / "room-scripts"

# From the disassembly: getScriptOpcodeFunction lives at 02:4567 and scriptOpcodeTable at 02:4576.
DISPATCH_BANK = 0x02
DISPATCH_ADDRESS = 0x4576
DISPATCH_BANK_SYMBOL = "getScriptOpcodeFunction"
DISPATCH_SYMBOL = "scriptOpcodeTable"
HANDLER_BANK = 0x00
BANK_SIZE = 0x4000
DISPATCH_ENTRIES = 256
# The guest's dispatcher indexes with the opcode byte doubled, so it must be an even-length run of
# words ending exactly at the next symbol's boundary.
# love/assets/script_pointers.lua names the size of the guest's script-pointer table; the walk
# asks the shipping decoder for the sources rather than repeating the address here.
SCRIPT_POINTER_COUNT = 1354

SCHEMA = "ffa.room-script-opcode-stream/v1"

# The emitter is run through luajit rather than reimplemented here on purpose: this tool measures
# the shipping decoder's output, and a Python copy of that decoder could agree with a broken port
# for the same reason it agrees with a correct one.
EMITTER = """package.path = "./?.lua;./?/init.lua;" .. package.path
-- A minimal JSON writer: the structures below are numbers, strings, booleans, false and flat
-- arrays, so a full library would be a dependency this check does not otherwise need.
local ESCAPES = { ['"'] = '\\\\"', ['\\\\'] = '\\\\\\\\', ['\\n'] = '\\\\n', ['\\r'] = '\\\\r', ['\\t'] = '\\\\t' }
local function quote(text)
    return '"' .. tostring(text):gsub('[%c"\\\\]', function(character)
        return ESCAPES[character] or string.format('\\\\u%04x', character:byte())
    end) .. '"'
end
local function encode(value)
    local kind = type(value)
    if kind == "number" or kind == "boolean" then return tostring(value) end
    if kind == "string" then return quote(value) end
    if value == nil then return "null" end
    local parts = {}
    if kind == "table" then
        if #value > 0 or next(value) == nil then
            for _, entry in ipairs(value) do parts[#parts + 1] = encode(entry) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local keys = {}
        for key in pairs(value) do keys[#keys + 1] = key end
        table.sort(keys)
        for _, key in ipairs(keys) do
            parts[#parts + 1] = quote(key) .. ":" .. encode(value[key])
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    error("room script opcode stream cannot encode a " .. kind)
end
local file = assert(io.open(arg[1], "rb"))
local rom = file:read("*a")
file:close()
local Pointers = require("love.assets.script_pointers")
local Program = require("love.assets.room_story_program")
local out = assert(io.open(arg[2], "w"))
local function write(value) out:write(encode(value), "\\n") end
write({ record = "metadata", schema = "__SCHEMA__", dispatch_entries = Program.DISPATCH_ENTRIES,
    dispatch_bank = Program.DISPATCH_BANK, dispatch_address = Program.DISPATCH_ADDRESS,
    opcodes = Program.opcode_table() })
local function emit(source, programs)
    for _, program in pairs(programs) do
        local instructions = {}
        for _, instruction in ipairs(program.instructions) do
            instructions[#instructions + 1] = { at = instruction.at, opcode = instruction.opcode,
                op = instruction.op, handler = instruction.handler, next = instruction.next }
        end
        write({ record = "program", start = program.start, instructions = instructions,
            unsupported = program.unsupported and
                { opcode = program.unsupported.opcode, at = program.unsupported.at } or false })
    end
end
-- Every script the guest's runScriptByIndex can start: the whole script-pointer table.
local refused = 0
for index = 0, __ENTRIES__ - 1 do
    local source, source_error = Pointers.source_for_index(rom, index)
    if source and source.ok then
        local decoded = Program.decode_set(rom, { source })
        if decoded.ok then
            emit(source, decoded.programs)
        else
            refused = refused + 1
        end
    else
        refused = refused + 1
    end
end
-- The room scripts of every authored map, which is the corpus the shipping session actually runs.
local Terrain = require("love.world.terrain")
local terrain_fs = { list = function(_, path)
    local names, pipe = {}, assert(io.popen("ls " .. path))
    for name in pipe:lines() do names[#names + 1] = name end
    pipe:close()
    return names
end }
local story_roots, room_setup_boundaries, room_rooms, room_grid, maps = 0, {}, 0, 0, {}
for _, map in ipairs(Terrain.authored_maps(terrain_fs, "data/diorama/terrain")) do
    local scripts = assert(require("love.assets.room_scripts").decode(rom, map))
    maps[#maps + 1] = map
    room_grid = room_grid + scripts.width * scripts.height
    for _, room in ipairs(scripts.rooms) do
        room_rooms = room_rooms + 1
        if room.story_entries and room.story_programs then
            story_roots = story_roots + #room.story_entries
            local decoded = Program.decode_set(rom, room.story_entries)
            if decoded.ok then emit(room.story_entries[1], decoded.programs) end
        end
        if room.unsupported then
            local key = string.format("%%02x", room.unsupported.opcode)
            room_setup_boundaries[key] = (room_setup_boundaries[key] or 0) + 1
        end
    end
end
write({ record = "summary", table_entries = __ENTRIES__, table_refused = refused,
    room_maps = maps, room_rooms = room_rooms, room_grid = room_grid, room_story_roots = story_roots,
    room_setup_boundaries = room_setup_boundaries })
out:close()
"""


class OracleError(RuntimeError):
    pass


def run(command: list[pathlib.Path | str]) -> None:
    print("+ " + " ".join(map(str, command)), flush=True)
    subprocess.run([str(value) for value in command], cwd=REPO, check=True)


def load_rom() -> bytes:
    """The ROM this comparison is about, refused by identity rather than by file name.

    `tools/extract/ffa_rom.py` is the project's existing decoder and already owns the "is this the
    image every address in this repo describes" question, so this asks it rather than repeating the
    hash.
    """
    if not ROM.is_file():
        raise OracleError(f"missing {ROM}; run ./scripts/build-rom.sh")
    data = ROM.read_bytes()
    from ffa_rom import BASE_ROM_SHA1  # noqa: PLC0415 - needs the sys.path set up above

    digest = hashlib.sha1(data).hexdigest()
    if digest != BASE_ROM_SHA1:
        raise OracleError(f"ROM sha1 {digest} is not the base image this repo's addresses describe")
    return data


def u16(data: bytes, offset: int) -> int:
    return data[offset] | (data[offset + 1] << 8)


def dispatch_table(data: bytes) -> list[int]:
    """The guest's own opcode -> handler map, read out of the ROM."""
    start = DISPATCH_BANK * BANK_SIZE + (DISPATCH_ADDRESS - 0x4000)
    table = [u16(data, start + 2 * opcode) for opcode in range(DISPATCH_ENTRIES)]
    for opcode, handler in enumerate(table):
        if not HANDLER_BANK * BANK_SIZE <= handler < HANDLER_BANK * BANK_SIZE + BANK_SIZE:
            raise OracleError(f"opcode ${opcode:02x} dispatches to {handler:#06x}, outside bank "
                              f"${HANDLER_BANK:02x}")
    return table


def read_symbols() -> dict[str, tuple[int, int]]:
    if not SYMBOLS.is_file():
        raise OracleError(f"missing {SYMBOLS}; run ./scripts/build-rom.sh")
    symbols: dict[str, tuple[int, int]] = {}
    for line in SYMBOLS.read_text(encoding="utf-8").splitlines():
        parts = line.split()
        if len(parts) != 2 or ":" not in parts[0]:
            continue
        bank_text, address_text = parts[0].split(":", 1)
        symbols[parts[1]] = (int(bank_text, 16), int(address_text, 16))
    return symbols


def check_dispatch_against_symbols(table: list[int], symbols: dict[str, tuple[int, int]]) -> None:
    """The dispatch table must be where the disassembly says, and every entry a named routine.

    rgbasm emits the symbol table, so a handler address in the ROM that no `scriptOp*` label claims
    would mean this tool was reading a table that is not the interpreter's.
    """
    for wanted, expected in ((DISPATCH_BANK_SYMBOL, (DISPATCH_BANK, DISPATCH_ADDRESS - 0x0F)),
                             (DISPATCH_SYMBOL, (DISPATCH_BANK, DISPATCH_ADDRESS))):
        if wanted not in symbols:
            raise OracleError(f"rom.sym has no {wanted!r}; the disassembly moved the dispatcher")
        if symbols[wanted] != expected:
            raise OracleError(f"rom.sym puts {wanted} at {symbols[wanted]}, not {expected}")
    by_handler: dict[int, list[str]] = collections.defaultdict(list)
    for name, (bank, address) in symbols.items():
        if bank == HANDLER_BANK and name.startswith("scriptOp"):
            by_handler[address].append(name)
    for opcode, handler in enumerate(table):
        names = sorted(by_handler[handler])
        if not names:
            raise OracleError(f"opcode ${opcode:02x} dispatches to ${handler:04x}, which rom.sym "
                              f"names as no script opcode routine")


def load_stream(path: pathlib.Path) -> tuple[dict[str, Any], list[dict[str, Any]], dict[str, Any]]:
    if not path.is_file():
        raise OracleError(f"missing opcode stream {path}")
    records: list[dict[str, Any]] = []
    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not raw.strip():
            continue
        try:
            value = json.loads(raw)
        except json.JSONDecodeError as exc:
            raise OracleError(f"{path}:{number}: {exc}") from exc
        if not isinstance(value, dict) or value.get("record") not in {"metadata", "program", "summary"}:
            raise OracleError(f"{path}:{number}: unknown record {value.get('record')!r}")
        records.append(value)
    metadata = [record for record in records if record["record"] == "metadata"]
    summary = [record for record in records if record["record"] == "summary"]
    if len(metadata) != 1 or len(summary) != 1:
        raise OracleError("the stream needs exactly one metadata and one summary record")
    if metadata[0].get("schema") != SCHEMA:
        raise OracleError(f"stream schema is {metadata[0].get('schema')!r}, not {SCHEMA!r}")
    return metadata[0], [record for record in records if record["record"] == "program"], summary[0]


def ported_opcodes(metadata: dict[str, Any]) -> dict[int, dict[str, Any]]:
    rows = metadata.get("opcodes")
    if not isinstance(rows, list) or not rows:
        raise OracleError("the port's opcode table is missing from the stream metadata")
    table: dict[int, dict[str, Any]] = {}
    for row in rows:
        opcode = row.get("opcode")
        if not isinstance(opcode, int) or not 0 <= opcode < DISPATCH_ENTRIES:
            raise OracleError(f"ported table names a non-opcode {opcode!r}")
        if opcode in table:
            raise OracleError(f"ported table lists opcode ${opcode:02x} twice")
        table[opcode] = row
    return table


def compare(table: list[int], ported: dict[int, dict[str, Any]], programs: list[dict[str, Any]],
            data: bytes) -> tuple[int, dict[int, int], int]:
    """Every ported opcode must be the guest's, and every decoded instruction must agree."""
    for opcode, row in sorted(ported.items()):
        guest = table[opcode]
        if row.get("handler") != guest:
            raise OracleError(f"ported opcode ${opcode:02x} ({row.get('name')}) names handler "
                              f"${row.get('handler', 0):#06x}; the guest's dispatcher points it at "
                              f"${guest:#06x}")
    reached: collections.Counter[int] = collections.Counter()
    boundaries: collections.Counter[int] = collections.Counter()
    compared = 0
    for program in programs:
        if not isinstance(program.get("instructions"), list) or not program["instructions"]:
            raise OracleError(f"program at {program.get('start')!r} carries no instructions")
        for instruction in program["instructions"]:
            opcode = instruction.get("opcode")
            at = instruction.get("at")
            following = instruction.get("next")
            if not isinstance(opcode, int) or not 0 <= opcode < DISPATCH_ENTRIES:
                raise OracleError(f"instruction at {at!r} names a non-opcode {opcode!r}")
            if instruction.get("handler") != table[opcode]:
                raise OracleError(f"instruction at ${at:x} claims opcode ${opcode:02x} handled at "
                                  f"${instruction.get('handler', 0):#06x}; the guest's table says "
                                  f"${table[opcode]:#06x}")
            if data[at] != opcode:
                raise OracleError(f"instruction at ${at:x} decodes ${opcode:02x} but the ROM holds "
                                  f"${data[at]:02x} there")
            if not isinstance(following, int) or following <= at:
                raise OracleError(f"instruction at ${at:x} has no forward boundary")
            if ported[opcode].get("name") != instruction.get("op"):
                raise OracleError(f"instruction at ${at:x} is named {instruction.get('op')!r} but "
                                  f"opcode ${opcode:02x} is {ported[opcode].get('name')!r}")
            reached[opcode] += 1
            compared += 1
        boundary = program.get("unsupported")
        if boundary:
            # Where a program stops is as much a claim as what it decoded: the opcode has to be one
            # the guest's dispatcher defines, it has to be the byte the ROM holds at that address,
            # and it must NOT be one the port claims to execute -- a program that stops at a
            # ported opcode is a decoder that gave up early.
            stop = boundary.get("opcode")
            where = boundary.get("at")
            if not isinstance(stop, int) or not 0 <= stop < DISPATCH_ENTRIES:
                raise OracleError(f"program at ${program['start']:x} reports a non-opcode boundary")
            if not isinstance(where, int) or data[where] != stop:
                raise OracleError(f"program at ${program['start']:x} stops at ${stop:02x}, which is "
                                  f"not the byte the ROM holds at ${where!r}")
            if stop in ported:
                raise OracleError(f"program at ${program['start']:x} stops at ${stop:02x}, which the "
                                  f"port claims to execute")
            boundaries[stop] += 1
    return len(ported), dict(reached), compared, dict(boundaries)


NPC_ROW = re.compile(r"^scriptOpCodeNpc(\d)")
FOLLOWER = re.compile(r"^scriptOpCodeFollower")


def unported_summary(table: list[int], ported: dict[int, dict[str, Any]],
                     symbols: dict[str, tuple[int, int]]) -> list[tuple[str, list[str]]]:
    """Group the opcodes that still refuse by the guest routine that implements them."""
    by_handler: dict[int, list[int]] = collections.defaultdict(list)
    for opcode, handler in enumerate(table):
        if opcode not in ported:
            by_handler[handler].append(opcode)
    groups = []
    for handler in sorted(by_handler):
        names = sorted(name for name, (bank, address) in symbols.items()
                       if bank == HANDLER_BANK and address == handler
                       and name.startswith("scriptOp"))
        groups.append((names[0] if names else f"${handler:04x}",
                       [f"${opcode:02x}" for opcode in by_handler[handler]]))
    groups.sort(key=lambda entry: -len(entry[1]))
    return groups


def roll_up(groups: list[tuple[str, list[str]]]) -> list[tuple[str, list[str]]]:
    """Fold the per-NPC and follower blocks into one row each.

    The guest spells one block out seven times over -- scriptOpCodeNpc1StepForward through
    scriptOpCodeNpc7WalkSpeedDefault, plus the follower's -- so listing them as 96 separate rows
    would hide the twenty-odd single routines that are the actual next work.
    """
    rows: list[tuple[str, list[str]]] = []
    npc: dict[str, list[str]] = collections.defaultdict(list)
    follower: list[str] = []
    for name, opcodes in groups:
        row = NPC_ROW.match(name)
        if row:
            npc[row.group(1)].extend(opcodes)
        elif FOLLOWER.match(name):
            follower.extend(opcodes)
        else:
            rows.append((name, opcodes))
    for index in sorted(npc):
        rows.append((f"NPC {index} script movement ({len(npc[index])} opcodes)", sorted(npc[index])))
    if follower:
        rows.append((f"follower script movement ({len(follower)} opcodes)", sorted(follower)))
    rows.sort(key=lambda entry: -len(entry[1]))
    return rows


def emit_stream() -> pathlib.Path:
    lua = shutil.which("luajit") or shutil.which("lua")
    if lua is None:
        raise OracleError("luajit or lua executable not found; the shipping decoder cannot run")
    SCRATCH.mkdir(parents=True, exist_ok=True)
    emitter = SCRATCH / "emit_room_script_opcodes.lua"
    emitter.write_text(EMITTER.replace("__SCHEMA__", SCHEMA).replace(
        "__ENTRIES__", str(SCRIPT_POINTER_COUNT)), encoding="utf-8")
    out = SCRATCH / "room_script_opcodes.jsonl"
    run([lua, emitter, ROM, out])
    return out


def run_live() -> int:
    data = load_rom()
    table = dispatch_table(data)
    symbols = read_symbols()
    check_dispatch_against_symbols(table, symbols)
    stream = emit_stream()
    metadata, programs, summary = load_stream(stream)
    if metadata["dispatch_entries"] != DISPATCH_ENTRIES:
        raise OracleError(f"the port measures against {metadata['dispatch_entries']} dispatch "
                          f"entries; the guest's table holds {DISPATCH_ENTRIES}")
    if (metadata["dispatch_bank"], metadata["dispatch_address"]) != (DISPATCH_BANK, DISPATCH_ADDRESS):
        raise OracleError("the port reads its dispatch table from somewhere other than 02:4576")
    if summary.get("table_entries") != SCRIPT_POINTER_COUNT:
        raise OracleError(f"the corpus walked {summary.get('table_entries')} script-pointer entries, "
                          f"not {SCRIPT_POINTER_COUNT}")
    if not summary.get("room_maps") or summary.get("room_rooms") != summary.get("room_grid"):
        raise OracleError(f"the authored-map corpus has {summary.get('room_rooms')} rooms, not the "
                          f"{summary.get('room_grid')} of its maps' grids")
    ported = ported_opcodes(metadata)
    executed, reached, compared, boundaries = compare(table, ported, programs, data)

    print(f"room script opcodes: {executed}/{DISPATCH_ENTRIES} execute "
          f"(denominator = the {DISPATCH_ENTRIES} entries of scriptOpcodeTable at "
          f"{DISPATCH_BANK:02x}:{DISPATCH_ADDRESS:04x})")
    print(f"  reached by the real corpus: {len(reached)} of those {executed}, over {compared} "
          f"decoded instructions in {len(programs)} programs")
    print(f"  script-pointer entries walked: {summary['table_entries']} "
          f"({summary['table_refused']} not decodable as scripts), "
          f"authored maps {' '.join(f'${m:02x}' for m in summary['room_maps'])}: "
          f"{summary['room_rooms']} rooms with {summary['room_story_roots']} story roots")
    print(f"  programs that stop at an unported opcode: {sum(boundaries.values())} "
          f"across {len(boundaries)} distinct opcodes")
    groups = roll_up(unported_summary(table, ported, symbols))
    refusing = sum(len(opcodes) for _, opcodes in groups)
    print(f"  still refusing: {refusing} opcodes, by the guest routine that implements each")
    for name, opcodes in groups:
        shown = " ".join(opcodes if len(opcodes) <= 8 else opcodes[:8] + [f"... (+{len(opcodes) - 8})"])
        print(f"    {name}: {shown}")
    return 0


def fixture_table() -> list[int]:
    """A 256-entry dispatcher whose shape the comparator cannot tell from the guest's."""
    return [0x4000 + (opcode % 0x3000) for opcode in range(DISPATCH_ENTRIES)]


def fixture_programs(table: list[int], ported: dict[int, dict[str, Any]]) -> list[dict[str, Any]]:
    data = bytearray(0x8000)
    start = 0x1000
    data[start] = 0x00
    data[start + 1] = 0x12
    return [{"start": start, "instructions": [
        {"at": start, "opcode": 0x00, "op": "end", "handler": table[0], "next": start + 1},
        {"at": start + 1, "opcode": 0x12, "op": "full_heal", "handler": table[0x12],
         "next": start + 2},
    ], "unsupported": False}]


def selftest() -> int:
    table = fixture_table()
    ported = {0x00: {"opcode": 0x00, "name": "end", "handler": table[0]},
              0x12: {"opcode": 0x12, "name": "full_heal", "handler": table[0x12]}}
    data = bytearray(0x8000)
    data[0x1000] = 0x00
    data[0x1001] = 0x12
    programs = fixture_programs(table, ported)
    executed, reached, compared, boundaries = compare(table, ported, programs, bytes(data))
    if executed != 2 or reached != {0x00: 1, 0x12: 1} or compared != 2 or boundaries:
        raise OracleError(f"the equal fixture measured {executed} opcodes, {reached}, {compared}, "
                          f"{boundaries}")
    for description, mutate in (
        ("an opcode the ported table renames",
         lambda programs: programs[0]["instructions"].__setitem__(
             1, dict(programs[0]["instructions"][1], op="full_mana"))),
        ("an opcode the guest dispatches elsewhere",
         lambda programs: programs[0]["instructions"].__setitem__(
             1, dict(programs[0]["instructions"][1], handler=table[0x13]))),
        ("an opcode byte the ROM does not hold",
         lambda programs: programs[0]["instructions"].__setitem__(
             1, dict(programs[0]["instructions"][1], opcode=0x13))),
        ("an instruction that is not a dispatch entry",
         lambda programs: programs[0]["instructions"].__setitem__(
             1, dict(programs[0]["instructions"][1], opcode=0x100))),
        ("an instruction with no forward boundary",
         lambda programs: programs[0]["instructions"].__setitem__(
             1, dict(programs[0]["instructions"][1], next=0x1001))),
        ("a program with no instructions",
         lambda programs: programs.__setitem__(0, {"start": 0x1000, "instructions": []})),
        ("a boundary on a ported opcode",
         lambda programs: programs[0].__setitem__("unsupported", {"opcode": 0x12, "at": 0x1001})),
        ("a boundary the ROM does not hold",
         lambda programs: programs[0].__setitem__("unsupported", {"opcode": 0x13, "at": 0x1001})),
    ):
        mutated = [dict(program, instructions=[dict(instruction) for instruction in program["instructions"]])
                   for program in programs]
        mutate(mutated)
        try:
            compare(table, ported, mutated, bytes(data))
            rejected = False
        except OracleError:
            rejected = True
        if not rejected:
            raise OracleError(f"the mutation selftest accepted {description}")
        print(f"mutation selftest: rejected {description}")
    print(f"room script opcode selftest: {executed}/{DISPATCH_ENTRIES} fixture opcodes measured "
          f"exactly; eight mutations rejected")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--selftest", action="store_true")
    arguments = parser.parse_args()
    try:
        return selftest() if arguments.selftest else run_live()
    except (AssertionError, IndexError, KeyError, TypeError, ValueError, OracleError,
            subprocess.CalledProcessError) as exc:
        print(f"room script opcode check: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())