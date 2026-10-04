-- Bounded decoder for FFA's bank-$0F music programs, data tables and opcode dispatch tables.
--
-- Every address in this module is a port of
-- third_party/FFA-Disassembly/src/bank0F_soundengine.asm, which
-- scripts/build-rom.sh proves is byte-identical to the supplied ROM:
--
--   musicSongChannelPointers   0f:4a12  30 requests x 3 little-endian track pointers,
--                                        in the source's own order channel 2, 1, channel 3
--   musicOpCodeTableChannel1   0f:45c7  sixteen handler addresses indexed by opcode & $0f
--   musicOpCodeTableChannel2   0f:4365  "
--   musicOpCodeTableChannel3   0f:4722  "
--   musicNoteFrequencies       0f:41a0  85 big-endian pitch words, twelve notes per octave
--   musicNoteDurations         0f:424a  13 note-length tick counts
--   musicOctaveRelatvieOffsets 0f:47d1  8 signed byte offsets, +1..+4 then -1..-4 octaves
--   channel1StereoPanValues    0f:44d7  4 NR51 pan bytes
--   channel2StereoPanValues    0f:4664  "
--   .stereoPanValues           0f:4794  "
--
-- musicCallOpCode (0f:435b) and its two duplicated copies (0f:45c1, 0f:471c) do not dispatch
-- on the opcode's low nibble: they read a little-endian address out of the channel's table and
-- jump to it. So the decoder resolves a handler ADDRESS for every one of the sixteen opcode
-- bytes, and love/game/music_player.lua dispatches on that address. This is what makes the
-- source's own overruns faithful instead of approximately right: the tables are only twelve
-- (channel 1 and 3) and thirteen (channel 2) entries long, so opcode $ec on channel 1 reads
-- the address of musicOpCodeSetChannel1VolumeEnvelope out of the code that follows the table
-- and behaves exactly like $e0, while opcode $ee resolves outside the sound bank. Reading
-- sixteen entries per table reproduces both facts from the ROM rather than from a hand-written
-- entry count.
--
-- Instruction widths and successors are the source's arithmetic, not a guess:
--
--   $00-$cf  note; the low nibble is the pitch and the high nibble indexes musicNoteDurations.
--            One byte.
--   $d0-$d7  absolute octave (0f:4329); $d8-$db relative up and $dc-$df relative down through
--            musicOctaveRelatvieOffsets. One byte. Bit 3 of the opcode picks the form.
--   $e0-$ef  opcode; the width is what its handler consumes, either through
--            getNextMusicInstructionChannelX (0f:47d9), which advances the instruction pointer
--            by exactly one byte, or raw off the stream for the handlers that read their own
--            pointer field.
--
-- Three successors are not the fall-through, and each is the source's own arithmetic:
--
--   musicGetLoopTarget (0f:4417) reads a loop counter's two target bytes off the instruction
--   pointer, so its taken target is the operand and its fall-through is the operand's end.
--   musicOpCodeIfChannelXLoopCounter1Equal (0f:442a) spends a getNextMusicInstructionChannelX
--   call on its compare byte, so its not-taken successor is the end of its four-byte encoding.
--   musicOpCodeChannelXJump (0f:43a7) replaces the pointer outright, so its only successor is
--   its target.
--
-- The instruction stream is walked as a graph, not a line: jumps and loop targets point into
-- other instructions' operands, and a track's tail is frequently a jump back into its own body.
-- A byte whose resolved handler address is not one the source defines is recorded as an
-- `unknown` instruction with no successors rather than ending the decode, because the walk can
-- legitimately run off a track into the envelope and wave tables it points at. Only the
-- SEQUENCER knows whether an address is on a played path, and executing an unknown instruction
-- is a refusal naming the address.
--
-- A malformed table is refused, never returned empty: a request outside 1..$1e, a truncated or
-- out-of-bank track pointer, an address operand outside the sound bank, a walk that exceeds the
-- instruction budget, or an opcode whose handler address leaves bank $0f.

local MusicProgram = {}

MusicProgram.SOUND_BANK = 0x0F
MusicProgram.BANK_SIZE = 0x4000
MusicProgram.BANK_FIRST_CPU_ADDRESS = 0x4000
MusicProgram.BANK_LAST_CPU_ADDRESS = 0x7FFF

MusicProgram.POINTER_TABLE_CPU_ADDRESS = 0x4A12
MusicProgram.POINTERS_PER_REQUEST = 3
MusicProgram.POINTER_ENTRY_BYTES = 2
MusicProgram.REQUEST_COUNT = 30
MusicProgram.REQUEST_FIRST_ID = 1
-- The source's own pointer order inside one request (0f:4a12): channel 2, channel 1, channel 3.
MusicProgram.CHANNEL_ORDER = { "channel_2", "channel_1", "channel_3" }

MusicProgram.OPCODE_TABLE_CPU_ADDRESS = {
    channel_1 = 0x45C7,
    channel_2 = 0x4365,
    channel_3 = 0x4722,
}
MusicProgram.OPCODE_BASE = 0xE0
MusicProgram.OPCODE_ENTRY_BYTES = 2
-- `and A, $0f` (0f:434b) bounds the index to sixteen entries whatever the table's real length,
-- so sixteen addresses per channel is all the source can read.
MusicProgram.OPCODE_ENTRY_COUNT = 16

MusicProgram.NOTE_CEILING = 0xCF
MusicProgram.OCTAVE_CEILING = 0xDF
MusicProgram.OCTAVE_RELATIVE_BIT = 0x08
MusicProgram.OCTAVE_INDEX_MASK = 0x07
MusicProgram.OCTAVE_UNIT_BYTES = 24
MusicProgram.RELATIVE_OCTAVE_TABLE_CPU_ADDRESS = 0x47D1
MusicProgram.RELATIVE_OCTAVE_COUNT = 8
MusicProgram.NOTE_FREQUENCY_TABLE_CPU_ADDRESS = 0x41A0
MusicProgram.NOTE_FREQUENCY_ENTRY_COUNT = 85
MusicProgram.NOTE_DURATION_TABLE_CPU_ADDRESS = 0x424A
MusicProgram.NOTE_DURATION_COUNT = 13
MusicProgram.STEREO_PAN_TABLE_CPU_ADDRESS = {
    channel_1 = 0x44D7,
    channel_2 = 0x4664,
    channel_3 = 0x4794,
}
MusicProgram.STEREO_PAN_ENTRY_COUNT = 4

MusicProgram.NOTE_PITCH_SKIP = 0x0E
MusicProgram.NOTE_PITCH_REST = 0x0F
MusicProgram.TERMINATOR = 0xFF

MusicProgram.MAX_INSTRUCTIONS = 4096

-- The thirty-three handlers the source's three tables can reach, keyed by the address
-- musicCallOpCode jumps to.
--
-- `width` is how many bytes a handler consumes after the opcode byte, and that is ALL the
-- fall-through arithmetic needs: getNextMusicalInstructionCommon (0f:47dc) advances the
-- instruction pointer by exactly one for the opcode byte, so a handler that reads `width` bytes
-- leaves it at opcode + 1 + width. The three shapes are:
--
--   * a width-1 operand read through getNextMusicInstructionChannelX -- tempo, duty, pan, the
--     loop counter setters, channel 3's volume, double time -- so the fall-through is opcode + 2;
--   * a width-2 operand read straight off the instruction pointer -- the volume and vibrato
--     envelope addresses, the wave table address, and a loop counter's two-byte jump target --
--     so the fall-through is opcode + 3;
--   * musicOpCodeIfChannelXLoopCounter1Equal (0f:442a), which spends its width-1 operand on
--     ANOTHER getNextMusicInstructionChannelX call and then reads its width-2 target raw, so its
--     fall-through is opcode + 4. Its compare byte really is at opcode + 1 and its target at
--     opcode + 2; only reading it through the shared getNext makes the pointer one further on.
--
-- `target` marks the handlers whose operand is a branch destination read off the instruction
-- pointer -- the six loop counters and the three unconditional jumps -- and `branch` marks the
-- three conditional jumps, whose operand's first byte is a compare value rather than part of the
-- address. musicOpCodeChannelXJump replaces the pointer outright, so it has no fall-through.
local HANDLERS = {
    -- `jp musicOpCodeHalt` never returns, so it has no successor by construction.
    [0x4361] = { name = "musicOpCodeHalt", width = 0, terminal = true },
    [0x437F] = { name = "musicOpCodeSetDoubletimeMode", width = 1 },
    [0x4386] = { name = "musicOpCodeSetChannel2VolumeEnvelope", width = 2 },
    [0x43A7] = { name = "musicOpCodeChannel2Jump", width = 2, target = 1, jump = true },
    [0x43B7] = { name = "musicOpCodeChannel2LoopCounter1", width = 2, target = 1 },
    [0x43C7] = { name = "musicOpCodeChannel1LoopCounter1", width = 2, target = 1 },
    [0x43D7] = { name = "musicOpCodeChannel3LoopCounter1", width = 2, target = 1 },
    [0x43E7] = { name = "musicOpCodeChannel2LoopCounter2", width = 2, target = 1 },
    [0x43F7] = { name = "musicOpCodeChannel1LoopCounter2", width = 2, target = 1 },
    [0x4407] = { name = "musicOpCodeChannel3LoopCounter2", width = 2, target = 1 },
    [0x442A] = { name = "musicOpCodeIfChannel2LoopCounter1Equal", width = 3, target = 2, branch = true },
    [0x444B] = { name = "musicOpCodeIfChannel1LoopCounter1Equal", width = 3, target = 2, branch = true },
    [0x446C] = { name = "musicOpCodeIfChannel3LoopCounter1Equal", width = 3, target = 2, branch = true },
    [0x448D] = { name = "musicOpCodeSetChannel2LoopCounter1", width = 1 },
    [0x4494] = { name = "musicOpCodeSetChannel2LoopCounter2", width = 1 },
    [0x449B] = { name = "musicOpCodeSetChannel2VibratoEnvelope", width = 2 },
    [0x44BC] = { name = "musicChannel2SetDutyCycle", width = 1 },
    [0x44C5] = { name = "musicOpCodeSetChannel2StereoPan", width = 1 },
    [0x44DB] = { name = "musicOpCodeSetTempo", width = 1 },
    [0x45DF] = { name = "musicOpCodeSetChannel1VolumeEnvelope", width = 2 },
    [0x45FA] = { name = "musicOpCodeChannel1Jump", width = 2, target = 1, jump = true },
    [0x460A] = { name = "musicOpCodeSetChannel1LoopCounter1", width = 1 },
    [0x4611] = { name = "musicOpCodeSetChannel1LoopCounter2", width = 1 },
    [0x4618] = { name = "musicOpCodeSetChannel1VibratoEnvelope", width = 2 },
    [0x4639] = { name = "musicChannel1SetDutyCycle", width = 1 },
    [0x4649] = { name = "musicOpCodeSetChannel1StereoPan", width = 1 },
    [0x473A] = { name = "musicOpCodeSetChannel3Volume", width = 1 },
    [0x4743] = { name = "musicOpCodeChannel3Jump", width = 2, target = 1, jump = true },
    [0x4753] = { name = "musicOpCodeSetChannel3LoopCounter1", width = 1 },
    [0x475A] = { name = "musicOpCodeSetChannel3LoopCounter2", width = 1 },
    [0x4761] = { name = "musicOpCodeSetChannel3VibratoEnvelope", width = 2 },
    [0x4782] = { name = "musicOpCodeSetChannel3StereoPan", width = 1 },
    [0x4798] = { name = "musicOpCodeChannel3LoadWaveTable", width = 2 },
}

-- The handler set is the sequencer's dispatch surface, published so the two owners agree on one
-- address list rather than two.
MusicProgram.handlers = HANDLERS

local function failure(message)
    return nil, message
end

local function failure_message(message, ...)
    if select("#", ...) > 0 then
        return string.format(message, ...)
    end
    return message
end

local function rom_size(rom)
    return type(rom) == "string" and #rom or 0
end

function MusicProgram.bank_offset(cpu_address)
    if type(cpu_address) ~= "number" or cpu_address ~= math.floor(cpu_address)
        or cpu_address < MusicProgram.BANK_FIRST_CPU_ADDRESS
        or cpu_address > MusicProgram.BANK_LAST_CPU_ADDRESS then
        return nil
    end
    return MusicProgram.SOUND_BANK * MusicProgram.BANK_SIZE
        + (cpu_address - MusicProgram.BANK_FIRST_CPU_ADDRESS)
end

function MusicProgram.bank_pointer(cpu_address)
    local offset = MusicProgram.bank_offset(cpu_address)
    if offset == nil or MusicProgram.bank_offset(cpu_address + 1) == nil then return nil end
    return offset
end

local function read_byte(rom, offset)
    if offset == nil or offset < 0 or offset >= rom_size(rom) then return nil end
    return rom:byte(offset + 1)
end

function MusicProgram.read_bank_byte(rom, cpu_address)
    return read_byte(rom, MusicProgram.bank_offset(cpu_address))
end

local function read_bank_word(rom, cpu_address)
    local offset = MusicProgram.bank_pointer(cpu_address)
    if offset == nil then return nil end
    local low = read_byte(rom, offset)
    local high = read_byte(rom, offset + 1)
    if low == nil or high == nil then return nil end
    return low + high * 0x100
end

local function read_bank_block(rom, cpu_address, count)
    local values = {}
    for index = 0, count - 1 do
        local value = MusicProgram.read_bank_byte(rom, cpu_address + index)
        if value == nil then return nil end
        values[index + 1] = value
    end
    return values
end

-- The envelope and wave-table operands are absolute addresses the sequencer walks, so they must
-- name a place this module can actually read. Anything else would need memory the decoder does
-- not model, and the sequencer refuses it by name rather than reading something else.
local function require_bank_pointer(rom, cpu_address)
    if MusicProgram.bank_pointer(cpu_address) == nil then
        return failure(failure_message("address $%04x is outside bank $%02x",
            cpu_address or -1, MusicProgram.SOUND_BANK))
    end
    return read_bank_word(rom, cpu_address)
end

local function decode_opcode_table(rom, channel)
    local base = MusicProgram.OPCODE_TABLE_CPU_ADDRESS[channel]
    if base == nil then
        return failure(failure_message("music has no opcode dispatch table for %s", tostring(channel)))
    end
    local entries = {}
    for index = 0, MusicProgram.OPCODE_ENTRY_COUNT - 1 do
        local entry_address = base + index * MusicProgram.OPCODE_ENTRY_BYTES
        local handler = read_bank_word(rom, entry_address)
        if handler == nil then
            return failure(failure_message(
                "music %s opcode table entry $%04x (opcode $%02x) is truncated",
                channel, entry_address, MusicProgram.OPCODE_BASE + index))
        end
        local entry = {
            index = index,
            opcode = MusicProgram.OPCODE_BASE + index,
            entry_cpu_address = entry_address,
            handler_cpu_address = handler,
        }
        if HANDLERS[handler] ~= nil then
            entry.handler = HANDLERS[handler]
        else
            -- Either the opcode indexes past the table's real length into code or data, or the
            -- resolved address is the source's own overrun. Neither is a malformed table: the
            -- source only breaks if such an opcode is EXECUTED, which is the sequencer's refusal
            -- to make, with the address, rather than the decoder's.
            entry.in_bank = MusicProgram.bank_offset(handler) ~= nil
        end
        entries[index] = entry
    end
    return { channel = channel, base_cpu_address = base, entries = entries }
end

local function decode_data_tables(rom)
    local frequencies = {}
    for index = 0, MusicProgram.NOTE_FREQUENCY_ENTRY_COUNT - 1 do
        local entry_address = MusicProgram.NOTE_FREQUENCY_TABLE_CPU_ADDRESS + index * 2
        local word = read_bank_word(rom, entry_address)
        if word == nil then
            return failure(failure_message("music note frequency %d at $%04x is truncated",
                index, entry_address))
        end
        frequencies[index] = word
    end
    local durations = read_bank_block(rom, MusicProgram.NOTE_DURATION_TABLE_CPU_ADDRESS,
        MusicProgram.NOTE_DURATION_COUNT)
    if durations == nil then
        return failure("music note duration table is truncated")
    end
    local relative_octaves = read_bank_block(rom, MusicProgram.RELATIVE_OCTAVE_TABLE_CPU_ADDRESS,
        MusicProgram.RELATIVE_OCTAVE_COUNT)
    if relative_octaves == nil then
        return failure("music relative octave table is truncated")
    end
    local stereo_pan = {}
    for _, channel in ipairs(MusicProgram.CHANNEL_ORDER) do
        local base = MusicProgram.STEREO_PAN_TABLE_CPU_ADDRESS[channel]
        if base == nil then
            return failure(failure_message("music has no stereo pan table for %s", channel))
        end
        local values = read_bank_block(rom, base, MusicProgram.STEREO_PAN_ENTRY_COUNT)
        if values == nil then
            return failure(failure_message("music %s stereo pan table at $%04x is truncated",
                channel, base))
        end
        stereo_pan[channel] = { base_cpu_address = base, values = values }
    end
    return {
        note_frequencies = frequencies,
        note_durations = durations,
        relative_octave_offsets = relative_octaves,
        stereo_pan = stereo_pan,
    }
end

local function successor_list(...)
    local list = {}
    for _, value in ipairs({ ... }) do
        if value ~= nil then list[#list + 1] = value end
    end
    return list
end

local function decode_instruction(rom, channel, opcode_table, cpu_address, opcode)
    if opcode <= MusicProgram.NOTE_CEILING then
        return {
            op = "note", opcode = opcode, cpu_address = cpu_address,
            duration_index = math.floor(opcode / 0x10), pitch = opcode % 0x10,
            successors = successor_list(cpu_address + 1),
        }
    end
    if opcode <= MusicProgram.OCTAVE_CEILING then
        local relative = opcode % 0x10 >= MusicProgram.OCTAVE_RELATIVE_BIT
        return {
            op = relative and "octave_relative" or "octave_absolute", opcode = opcode,
            cpu_address = cpu_address,
            -- `and A, $07` is a mask, so the index is the opcode modulo eight, not modulo seven.
            index = opcode % (MusicProgram.OCTAVE_INDEX_MASK + 1),
            successors = successor_list(cpu_address + 1),
        }
    end
    if opcode == MusicProgram.TERMINATOR then
        return { op = "end", opcode = opcode, cpu_address = cpu_address, successors = {} }
    end
    if opcode < MusicProgram.OPCODE_BASE or opcode > MusicProgram.OPCODE_BASE
        + MusicProgram.OPCODE_ENTRY_COUNT - 1 then
        return { op = "unknown", opcode = opcode, cpu_address = cpu_address, successors = {} }
    end
    local entry = opcode_table.entries[opcode - MusicProgram.OPCODE_BASE]
    local handler = entry.handler
    local instruction = {
        op = handler and handler.name or "unknown", opcode = opcode,
        cpu_address = cpu_address, handler_cpu_address = entry.handler_cpu_address,
        table_entry_cpu_address = entry.entry_cpu_address,
        width = handler and handler.width or nil,
    }
    if handler == nil then
        instruction.successors = {}
        return instruction
    end
    if handler.width == 1 then
        local operand = MusicProgram.read_bank_byte(rom, cpu_address + 1)
        if operand == nil then
            return failure(failure_message("music %s %s at $%04x has a truncated operand",
                channel, handler.name, cpu_address))
        end
        instruction.operand = operand
    elseif handler.width == 2 and handler.target == nil then
        -- The envelope and wave-table opcodes store the two raw operand bytes as an address
        -- rather than as a branch, so the operand is read here and validated to be in the bank.
        local operand = require_bank_pointer(rom, cpu_address + 1)
        if operand == nil then
            return failure(failure_message("music %s %s at $%04x: %s",
                channel, handler.name, cpu_address, operand))
        end
        instruction.operand = operand
    end
    if handler.target ~= nil then
        local operand_address = cpu_address + (handler.branch and 2 or 1)
        local target = require_bank_pointer(rom, operand_address)
        if target == nil then
            return failure(failure_message("music %s %s at $%04x: %s",
                channel, handler.name, cpu_address, target))
        end
        instruction.target_cpu_address = target
        instruction.operand = target
    end
    if handler.branch then
        -- musicOpCodeIfChannelXLoopCounter1Equal compares loop counter 1 against the byte at
        -- opcode + 1, then reads its two-byte target at opcode + 2.
        instruction.compare = MusicProgram.read_bank_byte(rom, cpu_address + 1)
    end
    local successors = {}
    if handler.jump ~= true then
        successors[#successors + 1] = cpu_address + 1 + handler.width
    end
    if handler.target ~= nil then
        successors[#successors + 1] = instruction.target_cpu_address
    end
    instruction.successors = successors
    if #successors == 0 and handler.terminal ~= true then
        return failure(failure_message("music %s %s at $%04x has neither a successor nor a target",
            channel, handler.name, cpu_address))
    end
    return instruction
end

local function decode_track(rom, channel, opcode_table, start_cpu_address)
    local instructions, order, visited, pending = {}, {}, {}, { start_cpu_address }
    local terminator_cpu_address = nil
    local unknown = {}
    while #pending > 0 do
        local cursor = table.remove(pending)
        if visited[cursor] == nil then
            if #order >= MusicProgram.MAX_INSTRUCTIONS then
                return failure(failure_message(
                    "music %s track at $%04x exceeded the %d-instruction decode budget",
                    channel, start_cpu_address, MusicProgram.MAX_INSTRUCTIONS))
            end
            visited[cursor] = true
            local opcode = MusicProgram.read_bank_byte(rom, cursor)
            if opcode == nil then
                return failure(failure_message("music %s track at $%04x leaves bank $%02x at $%04x",
                    channel, start_cpu_address, MusicProgram.SOUND_BANK, cursor))
            end
            local instruction, decode_error = decode_instruction(rom, channel, opcode_table,
                cursor, opcode)
            if instruction == nil then
                return failure(failure_message("music %s track at $%04x: %s",
                    channel, start_cpu_address, decode_error))
            end
            instructions[cursor] = instruction
            order[#order + 1] = cursor
            if instruction.op == "end" then
                terminator_cpu_address = cursor
            elseif instruction.op == "unknown" then
                unknown[#unknown + 1] = cursor
            end
            for _, successor in ipairs(instruction.successors) do
                pending[#pending + 1] = successor
            end
        end
    end
    return {
        channel = channel,
        start_cpu_address = start_cpu_address,
        instructions = instructions,
        order = order,
        terminator_cpu_address = terminator_cpu_address,
        unknown_cpu_addresses = unknown,
    }
end

function MusicProgram.decode_request(rom, request_id)
    if type(rom) ~= "string" or #rom == 0 then
        return failure("music decode requires the FFA ROM bytes")
    end
    if type(request_id) ~= "number" or request_id ~= math.floor(request_id)
        or request_id < MusicProgram.REQUEST_FIRST_ID or request_id > MusicProgram.REQUEST_COUNT then
        return failure(failure_message("music request $%s is outside the source's $%02x..$%02x requests",
            tostring(request_id), MusicProgram.REQUEST_FIRST_ID, MusicProgram.REQUEST_COUNT))
    end
    local tables, tables_error = decode_data_tables(rom)
    if tables == nil then
        return failure(tables_error)
    end
    local program = {
        ok = true,
        request_id = request_id,
        -- 0f:40ac musicSongPlay decrements the song number and scales it by six, so request
        -- $01 is table entry 0.
        pointer_entry_cpu_address = MusicProgram.POINTER_TABLE_CPU_ADDRESS
            + (request_id - MusicProgram.REQUEST_FIRST_ID)
                * MusicProgram.POINTERS_PER_REQUEST * MusicProgram.POINTER_ENTRY_BYTES,
        data = tables,
        opcode_tables = {},
    }
    for _, channel in ipairs(MusicProgram.CHANNEL_ORDER) do
        local opcode_table, table_error = decode_opcode_table(rom, channel)
        if opcode_table == nil then
            return failure(table_error)
        end
        program.opcode_tables[channel] = opcode_table
    end
    for index, channel in ipairs(MusicProgram.CHANNEL_ORDER) do
        local entry = program.pointer_entry_cpu_address + (index - 1) * MusicProgram.POINTER_ENTRY_BYTES
        local pointer = read_bank_word(rom, entry)
        if pointer == nil then
            return failure(failure_message("music request $%02x %s pointer at $%04x is truncated",
                request_id, channel, entry))
        end
        if MusicProgram.bank_offset(pointer) == nil then
            return failure(failure_message("music request $%02x %s points outside bank $%02x: $%04x",
                request_id, channel, MusicProgram.SOUND_BANK, pointer))
        end
        local track, track_error = decode_track(rom, channel, program.opcode_tables[channel], pointer)
        if track == nil then
            return failure(failure_message("music request $%02x %s: %s", request_id, channel, track_error))
        end
        program[channel] = track
        program[channel .. "_pointer"] = pointer
    end
    return program
end

return MusicProgram