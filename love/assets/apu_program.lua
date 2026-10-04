-- Bounded decoder and player for FFA's bank-$0F sound-effect APU programs.
--
-- Every rule in this module is a port of
-- third_party/FFA-Disassembly/src/bank0F_soundengine.asm, which
-- scripts/build-rom.sh proves is byte-identical to the supplied ROM:
--
--   soundEffectPlay              0f:493c  request id -> per-channel program pointer,
--                                        both duration counters loaded with 1, hSFX cleared
--   soundEffectDataChannel1      0f:7b3c  37 little-endian program pointers
--   soundEffectDataChannel4      0f:7b86  37 little-endian program pointers
--   soundEffectPlayStep          0f:4965  one frame of both channels' instruction streams
--   .nextInstructionChannel1     0f:497b  channel-1 instruction dispatch
--   .copyLoop                    0f:49a8  five bytes written to NR10..NR14, rNR51 |= $11
--   .nextInstructionChannel4     0f:49d0  channel-4 instruction dispatch
--   .notSetCounterChannel4       0f:49f9  NR42, NR43, NR44 = $80, rNR51 |= $88
--   soundEffectRestoreChannel1   0f:414d  channel-1 terminator
--   soundEffectMuteChannel4      0f:4170  channel-4 terminator: NR42 = 0, NR43 = 0, NR44 = $80
--
-- The instruction dispatch is exactly the source's order: a byte of $00 terminates the
-- channel, $ef is the two-address loop, a byte below $f0 plays the channel (0f:499c
-- `jr C` takes the play branch on carry, i.e. when A < $f0) and a byte of $f0 or more
-- loads the loop counter with its low nibble.
--
-- The channel-1 terminator is the branch at 0f:4982, which calls soundEffectRestoreChannel1.
-- That routine silences NR10, writes the music channel-1 WRAM image
-- (wMusicNR11DutyCycleChannel1, wMusicNR12DefaultVolumeChannel1,
-- wSoundsMusicRestorePitchChannel1 and wMusicStereoPanChannel1 at 00:c124, 00:c128,
-- 00:c1c9/00:c1ca and 00:c12a) into NR11..NR14 and NR51, and merges the pan byte back. Those
-- bytes belong to the music leg, so this decoder only records which frame the terminator ran on:
-- restore_tick() below is that frame, and love/game/channel1_restore.lua owns the restore itself.
-- The observation the guest producer compares is the duration counter reaching zero, which
-- happens either way.
--
-- soundEffectMuteChannel4 (0f:4170) is the channel-4 terminator's counterpart -- NR42 = 0,
-- NR43 = 0, NR44 = $80 -- and is likewise not reproduced here; it is not a music-owned state.

local ApuProgram = {}

ApuProgram.SOUND_BANK = 0x0F
ApuProgram.BANK_SIZE = 0x4000
ApuProgram.BANK_FIRST_CPU_ADDRESS = 0x4000
ApuProgram.BANK_LAST_CPU_ADDRESS = 0x7FFF

ApuProgram.TABLE_CHANNEL1_CPU_ADDRESS = 0x7B3C
ApuProgram.TABLE_CHANNEL4_CPU_ADDRESS = 0x7B86
ApuProgram.TABLE_ENTRY_BYTES = 2
ApuProgram.REQUEST_COUNT = 37
ApuProgram.REQUEST_FIRST_ID = 1

ApuProgram.TERMINATOR = 0x00
ApuProgram.LOOP_OPCODE = 0xEF
ApuProgram.PLAY_OPCODE_CEILING = 0xF0
ApuProgram.LOOP_COUNTER_MASK = 0x0F
ApuProgram.LOOP_COUNTER_BITS = 8

ApuProgram.CHANNEL1_REGISTER_COUNT = 5
ApuProgram.CHANNEL4_REGISTER_COUNT = 2
ApuProgram.CHANNEL1_REGISTER_NAMES = { "NR10", "NR11", "NR12", "NR13", "NR14" }
ApuProgram.CHANNEL4_REGISTER_NAMES = { "NR42", "NR43" }
ApuProgram.NOISE_TRIGGER_NR44 = 0x80
ApuProgram.PAN_REGISTER_NR51 = 0x25
ApuProgram.PAN_CHANNEL1 = 0x11
ApuProgram.PAN_CHANNEL4 = 0x88

ApuProgram.PLAY_DURATION_SEED = 1
ApuProgram.INITIAL_LOOP_COUNTER = 0
ApuProgram.TICK_BUDGET = 4096
ApuProgram.MAX_INSTRUCTIONS = 256

local function failure(message)
    return nil, message
end

local function rom_size(rom)
    return type(rom) == "string" and #rom or 0
end

local function cpu_offset(bank, cpu_address)
    if type(cpu_address) ~= "number" or cpu_address < ApuProgram.BANK_FIRST_CPU_ADDRESS
        or cpu_address > ApuProgram.BANK_LAST_CPU_ADDRESS then
        return nil
    end
    return bank * ApuProgram.BANK_SIZE + (cpu_address - ApuProgram.BANK_FIRST_CPU_ADDRESS)
end

local function read_byte(rom, offset)
    if offset < 0 or offset >= rom_size(rom) then return nil end
    return rom:byte(offset + 1)
end

local function read_cpu_byte(rom, bank, cpu_address)
    local offset = cpu_offset(bank, cpu_address)
    if offset == nil then return nil end
    return read_byte(rom, offset)
end

local function read_cpu_word(rom, bank, cpu_address)
    local low = read_cpu_byte(rom, bank, cpu_address)
    local high = read_cpu_byte(rom, bank, cpu_address + 1)
    if low == nil or high == nil then return nil end
    return low + high * 0x100
end

local function read_cpu_block(rom, bank, cpu_address, count)
    local values = {}
    for index = 0, count - 1 do
        local value = read_cpu_byte(rom, bank, cpu_address + index)
        if value == nil then return nil end
        values[index + 1] = value
    end
    return values
end

local function failure_message(message, ...)
    if select("#", ...) > 0 then
        return string.format(message, ...)
    end
    return message
end

-- The source's instruction stream is a small graph, not a line: a $ef instruction has a
-- fall-through successor (taken when the counter reaches zero) and a jump target (taken
-- otherwise), and the loop target may point inside another instruction's register payload.
-- The walk therefore follows both successors and stops when every reachable address is decoded.
local function decode_channel(rom, bank, cpu_address, label, register_count)
    local instructions, order, visited, pending = {}, {}, {}, { cpu_address }
    local terminator_cpu_address = nil
    while #pending > 0 do
        local cursor = table.remove(pending)
        if visited[cursor] == nil then
            if #order >= ApuProgram.MAX_INSTRUCTIONS then
                return failure(failure_message(
                    "%s program at $%04x exceeded the %d-instruction decode budget",
                    label, cpu_address, ApuProgram.MAX_INSTRUCTIONS))
            end
            visited[cursor] = true
            local opcode = read_cpu_byte(rom, bank, cursor)
            if opcode == nil then
                return failure(failure_message("%s program leaves bank $%02x at $%04x",
                    label, bank, cursor))
            end
            if opcode == ApuProgram.TERMINATOR then
                instructions[cursor] = { op = "end", opcode = opcode, cpu_address = cursor }
                terminator_cpu_address = cursor
            elseif opcode == ApuProgram.LOOP_OPCODE then
                local target = read_cpu_word(rom, bank, cursor + 1)
                if target == nil then
                    return failure(failure_message("%s loop at $%04x has no two-byte target",
                        label, cursor))
                end
                instructions[cursor] = {
                    op = "loop", opcode = opcode, cpu_address = cursor,
                    target_cpu_address = target, next_cpu_address = cursor + 3,
                }
                pending[#pending + 1] = target
                pending[#pending + 1] = cursor + 3
            elseif opcode >= ApuProgram.PLAY_OPCODE_CEILING then
                instructions[cursor] = {
                    op = "set_loop_counter", opcode = opcode, cpu_address = cursor,
                    value = opcode % (ApuProgram.LOOP_COUNTER_MASK + 1),
                    next_cpu_address = cursor + 1,
                }
                pending[#pending + 1] = cursor + 1
            else
                local registers = read_cpu_block(rom, bank, cursor + 1, register_count)
                if registers == nil then
                    return failure(failure_message("%s play at $%04x runs past the ROM image",
                        label, cursor))
                end
                -- 0f:49ff: channel 4's play instruction writes a third register, NR44 = $80,
                -- that is not copied from the program. It is carried separately from
                -- `registers` so the register program a guest observes stays exactly the
                -- bytes the source copies.
                local trigger = register_count == ApuProgram.CHANNEL4_REGISTER_COUNT
                    and ApuProgram.NOISE_TRIGGER_NR44 or nil
                instructions[cursor] = {
                    op = "play", opcode = opcode, cpu_address = cursor,
                    registers = registers, trigger = trigger,
                    next_cpu_address = cursor + 1 + register_count,
                }
                pending[#pending + 1] = cursor + 1 + register_count
            end
            order[#order + 1] = cursor
        end
    end
    return {
        start_cpu_address = cpu_address,
        instructions = instructions,
        order = order,
        terminator_cpu_address = terminator_cpu_address,
    }
end

function ApuProgram.decode_request(rom, request_id)
    if type(rom) ~= "string" or #rom == 0 then
        return failure("sound-effect decode requires the FFA ROM bytes")
    end
    if type(request_id) ~= "number" or request_id ~= math.floor(request_id)
        or request_id < ApuProgram.REQUEST_FIRST_ID or request_id > ApuProgram.REQUEST_COUNT then
        return failure(failure_message(
            "sound-effect request $%s is outside the source's %d requests",
            tostring(request_id), ApuProgram.REQUEST_COUNT))
    end
    local bank = ApuProgram.SOUND_BANK
    local index = (request_id - ApuProgram.REQUEST_FIRST_ID) * ApuProgram.TABLE_ENTRY_BYTES
    local CHANNEL_TABLES = {
        { name = "channel_1", address = ApuProgram.TABLE_CHANNEL1_CPU_ADDRESS, label = "channel 1",
            register_count = ApuProgram.CHANNEL1_REGISTER_COUNT },
        { name = "channel_4", address = ApuProgram.TABLE_CHANNEL4_CPU_ADDRESS, label = "channel 4",
            register_count = ApuProgram.CHANNEL4_REGISTER_COUNT },
    }
    local program = { ok = true, request_id = request_id,
        pointer_entry_cpu_address = ApuProgram.TABLE_CHANNEL1_CPU_ADDRESS + index }
    for _, entry in ipairs(CHANNEL_TABLES) do
        local table_entry = entry.address + index
        local pointer = read_cpu_word(rom, bank, table_entry)
        if pointer == nil then
            return failure(failure_message("sound-effect pointer table entry $%04x is truncated",
                table_entry))
        end
        if pointer < ApuProgram.BANK_FIRST_CPU_ADDRESS or pointer > ApuProgram.BANK_LAST_CPU_ADDRESS then
            return failure(failure_message("sound-effect request $%02x %s points outside bank $%02x: $%04x",
                request_id, entry.name, bank, pointer))
        end
        local channel, channel_error = decode_channel(rom, bank, pointer, entry.label, entry.register_count)
        if channel == nil then
            return failure(failure_message("sound-effect request $%02x %s: %s",
                request_id, entry.name, channel_error))
        end
        program[entry.name] = channel
        program[entry.name .. "_pointer"] = pointer
    end
    return program
end

local CHANNEL_SPECS = {
    { name = "channel_1", address = "address_1", duration = "duration_1",
        loop_counter = "loop_counter_1" },
    { name = "channel_4", address = "address_4", duration = "duration_4",
        loop_counter = "loop_counter_4" },
}

local function new_channel_trace()
    return { events = {}, seen = {}, total_ticks = 0, loop_event_index = -1,
        loop_start_tick = -1, loop_period_ticks = 0, ended = false }
end

local function step_channel(program_channel, state, spec)
    -- 0f:4968 `jp Z, .channel4`: a zero duration counter leaves the channel idle.
    if state[spec.duration] == 0 then
        return nil, nil
    end
    state[spec.duration] = state[spec.duration] - 1
    if state[spec.duration] ~= 0 then
        return nil, nil
    end
    while true do
        local instruction = program_channel.instructions[state[spec.address]]
        if instruction == nil then
            return nil, failure_message(
                "%s address $%04x has no decoded instruction (program reaches its terminator at %s)",
                spec.name, state[spec.address],
                program_channel.terminator_cpu_address and string.format("$%04x",
                    program_channel.terminator_cpu_address) or "no terminator")
        end
        state[spec.duration] = instruction.opcode
        if instruction.op == "end" then
            -- 0f:4982 soundEffectRestoreChannel1 (channel 1) / 0f:49d7 soundEffectMuteChannel4
            -- (channel 4). The duration counter is now zero, which is the whole observation the
            -- guest producer makes; see the module header for the channel-1 restore.
            return nil, nil
        elseif instruction.op == "loop" then
            local counter = state[spec.loop_counter] - 1
            if counter < 0 then counter = counter + 2 ^ ApuProgram.LOOP_COUNTER_BITS end
            state[spec.loop_counter] = counter
            state[spec.address] = counter == 0 and instruction.next_cpu_address
                or instruction.target_cpu_address
        elseif instruction.op == "play" then
            state[spec.address] = instruction.next_cpu_address
            return { registers = instruction.registers, trigger = instruction.trigger }, nil
        else
            state[spec.loop_counter] = instruction.value
            state[spec.address] = instruction.next_cpu_address
        end
    end
end

local function observe_channel(trace, spec, state, tick, registers)
    if trace.loop_event_index >= 0 or trace.ended then
        return
    end
    local duration = state[spec.duration]
    if duration == 0 then
        trace.ended = true
        trace.total_ticks = tick
        return
    end
    if registers == nil then
        return
    end
    trace.events[#trace.events + 1] =
        { start_tick = tick, duration_ticks = duration, registers = registers.registers,
            trigger = registers.trigger }
    local key = duration * 0x1000000 + state[spec.address] * 0x100 + state[spec.loop_counter]
    local seen = trace.seen[key]
    if seen == nil then
        trace.seen[key] = { event_index = #trace.events - 1, start_tick = tick }
        return
    end
    trace.events[#trace.events] = nil
    trace.loop_event_index = seen.event_index
    trace.loop_start_tick = seen.start_tick
    trace.loop_period_ticks = tick - seen.start_tick
    trace.total_ticks = tick
end

local function channel_is_done(trace)
    return trace.ended or trace.loop_event_index >= 0
end

-- The frame 0f:4982 calls soundEffectRestoreChannel1 on, which is the frame channel 1 consumes
-- its terminator instruction: the same frame its duration counter reaches zero, which the trace
-- already records as channel_1.total_ticks. A channel 1 that loops never reaches its terminator,
-- so it has no restore frame and this returns nil.
function ApuProgram.restore_tick(trace)
    if type(trace) ~= "table" or type(trace.channel_1) ~= "table" then
        return failure("the channel-1 restore frame needs a decoded sound-effect trace")
    end
    if trace.channel_1.loop_event_index >= 0 then
        return nil, nil
    end
    return trace.channel_1.total_ticks, nil
end

function ApuProgram.run_request(program, options)
    options = options or {}
    if type(program) ~= "table" or program.channel_1 == nil or program.channel_4 == nil then
        return failure("sound-effect playback needs both decoded channel programs")
    end
    local tick_budget = options.tick_budget or ApuProgram.TICK_BUDGET
    local initial_loop_counter = options.initial_loop_counter or ApuProgram.INITIAL_LOOP_COUNTER
    if type(tick_budget) ~= "number" or tick_budget < 1 or tick_budget ~= math.floor(tick_budget) then
        return failure("sound-effect tick budget must be a positive integer")
    end
    local state = {
        duration_1 = ApuProgram.PLAY_DURATION_SEED,
        duration_4 = ApuProgram.PLAY_DURATION_SEED,
        address_1 = program.channel_1.start_cpu_address,
        address_4 = program.channel_4.start_cpu_address,
        loop_counter_1 = initial_loop_counter,
        loop_counter_4 = initial_loop_counter,
    }
    local traces = { channel_1 = new_channel_trace(), channel_4 = new_channel_trace() }
    local tick = 0
    while tick < tick_budget do
        for _, spec in ipairs(CHANNEL_SPECS) do
            local registers, step_error = step_channel(program[spec.name], state, spec)
            if step_error ~= nil then
                return failure(failure_message("sound-effect tick %d: %s", tick, step_error))
            end
            observe_channel(traces[spec.name], spec, state, tick, registers)
        end
        tick = tick + 1
        if channel_is_done(traces.channel_1) and channel_is_done(traces.channel_4) then
            break
        end
    end
    if tick >= tick_budget then
        return failure(failure_message(
            "sound-effect request $%02x exceeded the %d-tick playback budget",
            program.request_id or 0, tick_budget))
    end
    local looping = false
    local loop_period_ticks = 0
    for _, name in ipairs({ "channel_1", "channel_4" }) do
        if traces[name].loop_event_index >= 0 then
            looping = true
            loop_period_ticks = math.max(loop_period_ticks, traces[name].loop_period_ticks)
        end
    end
    local total_ticks = -1
    if looping then
        if loop_period_ticks <= 0 then
            return failure(failure_message(
                "sound-effect request $%02x reports a zero-length loop period",
                program.request_id or 0))
        end
    else
        total_ticks = math.max(traces.channel_1.total_ticks, traces.channel_4.total_ticks)
    end
    for _, name in ipairs({ "channel_1", "channel_4" }) do
        traces[name].seen = nil
    end
    return {
        request_id = program.request_id,
        total_ticks = total_ticks,
        looping = looping,
        loop_period_ticks = loop_period_ticks,
        playback_ticks = looping and loop_period_ticks or total_ticks,
        channel_1 = traces.channel_1,
        channel_4 = traces.channel_4,
    }
end

function ApuProgram.decode_and_run(rom, request_id, options)
    local program, program_error = ApuProgram.decode_request(rom, request_id)
    if program == nil then
        return failure(program_error)
    end
    local trace, trace_error = ApuProgram.run_request(program, options)
    if trace == nil then
        return failure(trace_error)
    end
    trace.program = program
    return trace
end

return ApuProgram