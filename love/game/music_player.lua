-- FFA's three-track music sequencer: one musicPlayStep frame, and the thirty-three opcode handlers
-- the source's three dispatch tables can reach.
--
-- This is a port of third_party/FFA-Disassembly/src/bank0F_soundengine.asm, which
-- scripts/build-rom.sh proves is byte-identical to the supplied ROM. Every rule below names its
-- address; that address list is the provenance. love/game/music_state.lua owns the memory these
-- rules read and write.
--
--   musicPlayStep                 0f:4257  one frame: tempo counter, tempo step, envelope stage
--   musicTempoPlayNotes           0f:428b  channel 2, then channel 1, then channel 3
--   musicTempoPlayNotes_Channel1  0f:44e2  "
--   musicTempoPlayNotes_Channel3  0f:4668  "
--   musicVibratoAndVolumeChannel2 0f:47ef  one channel's vibrato and volume envelope stage
--   musicVibratoAndVolumeChannel1 0f:4869  "
--   musicVibratoAndVolumeChannel3 0f:48e3  "
--   musicVibratoAndVolumeJump     0f:4932  a zero envelope duration restarts the envelope
--   musicStartEnvelope            0f:47c8  copies an envelope address into its walking pointer
--   musicLoadWaveTable            0f:47ad  NR30 = 0, sixteen wave bytes, NR30 = $80, NR32, NR34
--   musicOpCodeTableChannel1      0f:45c7  opcode & $0f -> handler address
--   musicOpCodeTableChannel2      0f:4365  "
--   musicOpCodeTableChannel3      0f:4722  "
--   channel1StereoPanValues       0f:44d7  four NR51 pan bytes, indexed by the opcode's operand
--   channel2StereoPanValues       0f:4664  "
--   .stereoPanValues              0f:4794  "
--   musicNoteFrequencies          0f:41a0  85 big-endian pitch words, twelve notes per octave
--   musicNoteDurations            0f:424a  13 note-length tick counts
--   musicOctaveRelatvieOffsets    0f:47d1  8 signed byte offsets, +1..+4 then -1..-4 octaves
--
-- Opcode dispatch is by handler ADDRESS, not by opcode: musicCallOpCode (0f:435b) reads a
-- little-endian address out of the channel's table and jumps to it, and
-- love/assets/music_program.lua resolves that address from the ROM. The thirty-three handlers are
-- therefore registered by their 0f: address and their per-channel behaviour is data, not a second
-- dispatch path.
--
-- Faithfully reproduced source quirks, each of which changes the register stream:
--
--   * Channel 1's $ff terminator (0f:457b) writes NR23 and NR24, channel 2's registers, not
--     NR13 and NR14. Channel 2's terminator (0f:4315) writes the same pair, and channel 3's
--     (0f:46d6) correctly writes NR33 and NR34.
--   * Channel 1 gates its rest check behind wSoundEffectDurationChannel1 (0f:4519): a sound
--     effect in progress makes a $0f note neither a rest nor a note. Channels 2 and 3 have no
--     such gate.
--   * musicOpCodeIfChannelXLoopCounter1Equal (0f:442a) spends a getNextMusicInstructionChannelX
--     call on its compare byte before reading its two-byte target, so its not-taken pointer is
--     the end of its four-byte encoding, opcode + 4.
--   * musicOpCodeSetTempo (0f:44db) and musicOpCodeSetDoubletimeMode (0f:437f) always read
--     their operand through getNextMusicInstructionChannel2, whichever channel's table names
--     them, so the tempo byte comes from channel 2's stream.
--   * musicOpCodeSetChannel1VolumeEnvelope (0f:45df) stores the envelope address but not the
--     walking pointer, unlike its channel 2 and channel 3 counterparts.
--   * musicOpCodeHalt (0f:4361) is `jp musicOpCodeHalt`. No request reaches it; reaching it is
--     a refusal naming the address, never a silent stop.
--   * An absolute octave (0f:4329) stores octave * 24, not octave * 8, because musicNoteFrequencies
--     holds twelve notes of two bytes each; musicOctaveRelatvieOffsets (0f:47d1) is in those same
--     units, so the two agree.
--
-- The lifecycle the playback owner needs is the source's own: a request is finished once
-- wMusicEndedOnChannel1, 2 and 3 are all $ff (0f:411d), and otherwise it keeps running until the
-- product replaces it. Whether a request REPEATS is not a source rule but the guest producer's
-- repeated-state observation, which MusicState:cycle_key() computes over the same spans.

local MusicProgram = require("love.assets.music_program")
local MusicState = require("love.game.music_state")

local MusicPlayer = {}
MusicPlayer.__index = MusicPlayer

-- The state module's layouts, bound once so the rules below read as the source reads them.
local FIELD = MusicState.FIELD
local CHANNEL_SPECS = MusicState.CHANNELS
local TEMPO_ORDER = MusicState.TEMPO_ORDER
local STAGE_FOR_SELECTION = MusicState.STAGE_FOR_SELECTION
local TERMINATED = MusicState.TERMINATED
local HRAM = MusicState.HRAM
local NR51_PAN = MusicState.NR51_PAN
local NR32_WAVE_VOLUME = MusicState.NR32_WAVE_VOLUME
local NR34_WAVE_FREQUENCY = MusicState.NR34_WAVE_FREQUENCY
local NR30_WAVE_POWER = MusicState.NR30_WAVE_POWER
local SOUND_RESTORE_PITCH_CHANNEL_1 = MusicState.SOUND_RESTORE_PITCH_CHANNEL_1

local WAVETABLE_NR30_OFF = 0x00
local WAVETABLE_NR30_ON = 0x80
local WAVETABLE_NR32 = 0x00
local WAVETABLE_NR34 = 0x87
local ENVELOPE_RESTART_DURATION = 0x00
local VOLUME_ENVELOPE_DISABLED = 0xFF
local ENVELOPE_PERIOD_SEED = 0x01
local VIBRATO_CHANNEL_LIMIT = 0x03
local MAX_INSTRUCTIONS_PER_TICK = 4096
local WAVE_RAM_FIRST = 0xFF30
local WAVE_RAM_BYTES = 16
local BROKEN_DOUBLE_TIME = 0xC1C8 -- wMusicBrokenDoubleTimeMode
local TEMPO_TIME_COUNTER = 0xC100
local TEMPO = 0xC101

local function failure(message)
    return nil, message
end

local function failure_message(message, ...)
    if select("#", ...) > 0 then
        return string.format(message, ...)
    end
    return message
end

local function byte(value)
    return value % 0x100
end

local function to_signed(value)
    return value >= 0x80 and value - 0x100 or value
end

-- Eight-bit mask and or, without the bitwise operators Lua lacks. Both operands stay inside a byte.
local function band(value, mask)
    local result, bit_position, left, right = 0, 1, value, mask
    for _ = 0, 7 do
        if left % 2 == 1 and right % 2 == 1 then result = result + bit_position end
        left = math.floor(left / 2)
        right = math.floor(right / 2)
        bit_position = bit_position * 2
    end
    return result
end

local function bor(value, mask)
    local result, bit_position, left, right = 0, 1, value, mask
    for _ = 0, 7 do
        if left % 2 == 1 or right % 2 == 1 then result = result + bit_position end
        left = math.floor(left / 2)
        right = math.floor(right / 2)
        bit_position = bit_position * 2
    end
    return result
end

function MusicPlayer.new(program, options)
    options = options or {}
    if type(program) ~= "table" or type(program.channel_1) ~= "table"
        or type(program.channel_2) ~= "table" or type(program.channel_3) ~= "table" then
        return failure("music playback needs all three decoded tracks")
    end
    if type(options.rom) ~= "string" or #options.rom == 0 then
        return failure("music playback needs the FFA ROM bytes for its note and envelope tables")
    end
    local state, state_error = MusicState.new(program, options)
    if state == nil then
        return failure(state_error)
    end
    return setmetatable({
        state = state,
        program = program,
        request_id = program.request_id,
        frames = 0,
        halted = false,
    }, MusicPlayer)
end

-- The thirty-three handlers, as data. `kind` names the one implementation of the rule; `channel`
-- is the channel whose instruction pointer the source's handler reads and writes.
local OPCODE_BEHAVIOUR = {
    [0x4361] = { kind = "halt", name = "musicOpCodeHalt" },
    [0x437F] = { kind = "set_doubletime", name = "musicOpCodeSetDoubletimeMode", channel = "channel_2" },
    [0x4386] = { kind = "set_volume_envelope", name = "musicOpCodeSetChannel2VolumeEnvelope",
        channel = "channel_2", stores_pointer = true },
    [0x45DF] = { kind = "set_volume_envelope", name = "musicOpCodeSetChannel1VolumeEnvelope",
        channel = "channel_1", stores_pointer = false },
    [0x43A7] = { kind = "jump", name = "musicOpCodeChannel2Jump", channel = "channel_2" },
    [0x45FA] = { kind = "jump", name = "musicOpCodeChannel1Jump", channel = "channel_1" },
    [0x4743] = { kind = "jump", name = "musicOpCodeChannel3Jump", channel = "channel_3" },
    [0x43B7] = { kind = "loop", name = "musicOpCodeChannel2LoopCounter1", channel = "channel_2",
        counter_field = FIELD.loop_counter1 },
    [0x43C7] = { kind = "loop", name = "musicOpCodeChannel1LoopCounter1", channel = "channel_1",
        counter_field = FIELD.loop_counter1 },
    [0x43D7] = { kind = "loop", name = "musicOpCodeChannel3LoopCounter1", channel = "channel_3",
        counter_field = FIELD.loop_counter1 },
    [0x43E7] = { kind = "loop", name = "musicOpCodeChannel2LoopCounter2", channel = "channel_2",
        counter_field = FIELD.loop_counter2 },
    [0x43F7] = { kind = "loop", name = "musicOpCodeChannel1LoopCounter2", channel = "channel_1",
        counter_field = FIELD.loop_counter2 },
    [0x4407] = { kind = "loop", name = "musicOpCodeChannel3LoopCounter2", channel = "channel_3",
        counter_field = FIELD.loop_counter2 },
    [0x442A] = { kind = "jump_if_loop_counter1", name = "musicOpCodeIfChannel2LoopCounter1Equal",
        channel = "channel_2", counter_field = FIELD.loop_counter1 },
    [0x444B] = { kind = "jump_if_loop_counter1", name = "musicOpCodeIfChannel1LoopCounter1Equal",
        channel = "channel_1", counter_field = FIELD.loop_counter1 },
    [0x446C] = { kind = "jump_if_loop_counter1", name = "musicOpCodeIfChannel3LoopCounter1Equal",
        channel = "channel_3", counter_field = FIELD.loop_counter1 },
    [0x448D] = { kind = "set_loop_counter", name = "musicOpCodeSetChannel2LoopCounter1",
        channel = "channel_2", counter_field = FIELD.loop_counter1 },
    [0x460A] = { kind = "set_loop_counter", name = "musicOpCodeSetChannel1LoopCounter1",
        channel = "channel_1", counter_field = FIELD.loop_counter1 },
    [0x4753] = { kind = "set_loop_counter", name = "musicOpCodeSetChannel3LoopCounter1",
        channel = "channel_3", counter_field = FIELD.loop_counter1 },
    [0x4494] = { kind = "set_loop_counter", name = "musicOpCodeSetChannel2LoopCounter2",
        channel = "channel_2", counter_field = FIELD.loop_counter2 },
    [0x4611] = { kind = "set_loop_counter", name = "musicOpCodeSetChannel1LoopCounter2",
        channel = "channel_1", counter_field = FIELD.loop_counter2 },
    [0x475A] = { kind = "set_loop_counter", name = "musicOpCodeSetChannel3LoopCounter2",
        channel = "channel_3", counter_field = FIELD.loop_counter2 },
    [0x449B] = { kind = "set_vibrato_envelope", name = "musicOpCodeSetChannel2VibratoEnvelope",
        channel = "channel_2" },
    [0x4618] = { kind = "set_vibrato_envelope", name = "musicOpCodeSetChannel1VibratoEnvelope",
        channel = "channel_1" },
    [0x4761] = { kind = "set_vibrato_envelope", name = "musicOpCodeSetChannel3VibratoEnvelope",
        channel = "channel_3" },
    [0x44BC] = { kind = "set_duty", name = "musicChannel2SetDutyCycle", channel = "channel_2",
        duty_gate = false },
    [0x4639] = { kind = "set_duty", name = "musicChannel1SetDutyCycle", channel = "channel_1",
        duty_gate = true },
    [0x44C5] = { kind = "set_stereo_pan", name = "musicOpCodeSetChannel2StereoPan",
        channel = "channel_2" },
    [0x4649] = { kind = "set_stereo_pan", name = "musicOpCodeSetChannel1StereoPan",
        channel = "channel_1" },
    [0x4782] = { kind = "set_stereo_pan", name = "musicOpCodeSetChannel3StereoPan",
        channel = "channel_3" },
    [0x44DB] = { kind = "set_tempo", name = "musicOpCodeSetTempo", channel = "channel_2" },
    [0x473A] = { kind = "set_wave_volume", name = "musicOpCodeSetChannel3Volume", channel = "channel_3" },
    [0x4798] = { kind = "load_wave_table", name = "musicOpCodeChannel3LoadWaveTable",
        channel = "channel_3" },
}

MusicPlayer.opcode_behaviour = OPCODE_BEHAVIOUR

local function failure(message)
    return nil, message
end

local function failure_message(message, ...)
    if select("#", ...) > 0 then
        return string.format(message, ...)
    end
    return message
end

local function byte(value)
    return value % 0x100
end

local function to_signed(value)
    return value >= 0x80 and value - 0x100 or value
end

-- Eight-bit mask, without the bitwise operators Lua lacks. Both operands stay inside a byte.
local function band(value, mask)
    local result, bit_position, left, right = 0, 1, value, mask
    for _ = 0, 7 do
        if left % 2 == 1 and right % 2 == 1 then result = result + bit_position end
        left = math.floor(left / 2)
        right = math.floor(right / 2)
        bit_position = bit_position * 2
    end
    return result
end

local function bor(value, mask)
    local result, bit_position, left, right = 0, 1, value, mask
    for _ = 0, 7 do
        if left % 2 == 1 or right % 2 == 1 then result = result + bit_position end
        left = math.floor(left / 2)
        right = math.floor(right / 2)
        bit_position = bit_position * 2
    end
    return result
end

-- ---------------------------------------------------------- envelope and note data

-- 0f:47c8 musicStartEnvelope: the duration counter is seeded with 1 and the envelope address is
-- copied into the walking pointer the envelope stage will read through.
function MusicPlayer:_start_envelope(spec, duration_offset, envelope_offset, pointer_offset)
    self.state:set(spec, duration_offset, ENVELOPE_PERIOD_SEED)
    self.state:set_word(spec, pointer_offset, self.state:get_word(spec, envelope_offset))
end

-- 0f:4932 musicVibratoAndVolumeJump and its callers at 0f:4813, 0f:488d and 0f:4907: a duration
-- byte of zero means the next two bytes are an address to restart the envelope from, and the
-- entry is then read at that address.
--
-- The cursor the caller stores back is the address of the entry plus TWO, and that is not a typo
-- in this port. L and H ARE the two bytes of HL on the SM83, so the `ld A, L` / `ld A, H` pair
-- that writes the walking pointer runs AFTER the two `ld A, [HL+]` reads have already advanced
-- HL past the entry. With no restart that leaves HL at entry + 2. musicVibratoAndVolumeJump
-- sets L and H itself, which moves HL to the restart address, so its two reads leave HL at
-- restart + 2 as well. Either way the next entry is the one two bytes on.
--
-- The jump handler also writes two bytes into the envelope data. The source notes they would
-- corrupt RAM if the envelope were not in ROM; every envelope operand in these programs is in the
-- sound bank, so they are discarded here too.
function MusicPlayer:_read_envelope_entry(pointer, what)
    local duration, duration_error = self.state:require_bank_byte(pointer, what)
    if duration == nil then
        return failure(duration_error)
    end
    local base = pointer
    if duration == ENVELOPE_RESTART_DURATION then
        base = self.state:rom_word(pointer + 1)
        if base == nil then
            return failure(failure_message("music request $%02x %s restart at $%04x has no address",
                self.request_id or 0, what, pointer))
        end
        local restart, restart_error = self.state:require_bank(base, what .. " restart")
        if restart == nil then
            return failure(restart_error)
        end
        -- The jump handler's final `ld A, [HL+]` is the duration the caller stores, so the
        -- restart entry's own duration byte replaces the zero that triggered the jump.
        duration, duration_error = self.state:require_bank_byte(base, what .. " restart")
        if duration == nil then
            return failure(duration_error)
        end
    end
    local value, value_error = self.state:require_bank_byte(base + 1, what)
    if value == nil then
        return failure(value_error)
    end
    return { duration = duration, value = value, cursor = base + 2 }
end

-- 0f:42d0 (channel 2), 0f:4536 (channel 1), 0f:46a9 (channel 3): the frequency word for this
-- note is musicNoteFrequencies plus the stored octave plus twice the pitch.
function MusicPlayer:_note_frequency_address(spec, pitch)
    local address = MusicProgram.NOTE_FREQUENCY_TABLE_CPU_ADDRESS
        + self.state:get(spec, FIELD.octave) + pitch * 2
    local bank, bank_error = self.state:require_bank(address, "note frequency")
    if bank == nil then
        return failure(bank_error)
    end
    return address
end

-- 0f:42d0 / 0f:4536 / 0f:46a9 .playNote
function MusicPlayer:_play_note(spec, pitch)
    local frequency, frequency_error = self:_note_frequency_address(spec, pitch)
    if frequency == nil then
        return failure(frequency_error)
    end
    local low, low_error = self.state:require_bank_byte(frequency, "note frequency")
    if low == nil then
        return failure(low_error)
    end
    local high, high_error = self.state:require_bank_byte(frequency + 1, "note frequency")
    if high == nil then
        return failure(high_error)
    end
    if spec.volume_envelope_stage then
        -- 0f:42de: the squares take NR22/NR12 from the volume envelope table's first two bytes
        -- and load the volume envelope's duration counter from its first byte.
        local envelope = self.state:get_word(spec, FIELD.volume_envelope)
        local duration, duration_error = self.state:require_bank_byte(envelope, "volume envelope")
        if duration == nil then
            return failure(duration_error)
        end
        local value, value_error = self.state:require_bank_byte(envelope + 1, "volume envelope")
        if value == nil then
            return failure(value_error)
        end
        self.state:set(spec, FIELD.volume_duration, duration)
        self.state:write_register(spec.register_volume, value)
    else
        -- 0f:46b6: the wave channel takes NR32 from wMusicVolumeChannel3.
        self.state:write_register(spec.register_volume, self.state:get(spec, FIELD.volume))
    end
    local frequency_high = spec.note_masks_frequency_high and (high % 0x08) or high
    self.state:write_register(spec.register_frequency_low, low)
    self.state:set(spec, FIELD.current_pitch, low)
    self.state:write_register(spec.register_frequency_high, frequency_high)
    self.state:set(spec, FIELD.current_pitch + 1, frequency_high)
    self:_start_envelope(spec, FIELD.vibrato_duration, FIELD.vibrato_envelope, FIELD.vibrato_pointer)
    if spec.volume_envelope_stage then
        self:_start_envelope(spec, FIELD.volume_duration, FIELD.volume_envelope, FIELD.volume_pointer)
    end
    return { ok = true }
end

-- 0f:42c5 (channel 2), 0f:4525 (channel 1), 0f:46a2 (channel 3)
function MusicPlayer:_rest(spec)
    for index, address in ipairs(spec.rest_registers) do
        self.state:write_register(address, spec.rest_values[index])
        if spec.rest_remembers_pitch then
            self.state:set_raw(SOUND_RESTORE_PITCH_CHANNEL_1 + index - 1, spec.rest_values[index])
        end
    end
    return { ok = true }
end

-- 0f:4315, 0f:457b, 0f:46d6
function MusicPlayer:_terminate(spec)
    self.state:set(spec, FIELD.ended, TERMINATED)
    for index, address in ipairs(spec.end_registers) do
        self.state:write_register(address, spec.end_values[index])
    end
    return { ok = true }
end

-- ---------------------------------------------------------- the opcode handlers

function MusicPlayer:_apply_opcode(spec, instruction)
    local behaviour = OPCODE_BEHAVIOUR[instruction.handler_cpu_address]
    if behaviour == nil then
        return failure(failure_message(
            "music request $%02x %s opcode $%02x at $%04x resolves to $%04x, which is not a handler"
                .. " the engine defines",
            self.request_id or 0, spec.name, instruction.opcode, instruction.cpu_address,
            instruction.handler_cpu_address or -1))
    end
    local kind = behaviour.kind
    local handler_spec = CHANNEL_SPECS[behaviour.channel]
    if kind == "halt" then
        self.halted = true
        return failure(failure_message(
            "music request $%02x %s reached musicOpCodeHalt at $%04x, where the source loops"
                .. " forever and never returns",
            self.request_id or 0, spec.name, instruction.cpu_address))
    end
    -- The opcode byte itself advanced the pointer by one when it was fetched, so a handler that
    -- reads width bytes leaves it at opcode + 1 + width. The jump and loop handlers below replace
    -- that with their own target or fall-through.
    self.state:set_word(handler_spec, FIELD.instruction_pointer,
        instruction.cpu_address + 1 + instruction.width)
    if kind == "jump" then
        self.state:set_word(handler_spec, FIELD.instruction_pointer,
            instruction.target_cpu_address)
    elseif kind == "loop" then
        -- 0f:4420 jumpIfCondition: the decremented counter chooses the target or the
        -- fall-through, and musicGetLoopTarget's two increments put the fall-through at +3.
        local counter = byte(self.state:get(handler_spec, behaviour.counter_field) - 1)
        self.state:set(handler_spec, behaviour.counter_field, counter)
        self.state:set_word(handler_spec, FIELD.instruction_pointer,
            counter == 0 and (instruction.cpu_address + 3) or instruction.target_cpu_address)
    elseif kind == "jump_if_loop_counter1" then
        local counter = self.state:get(handler_spec, behaviour.counter_field)
        self.state:set_word(handler_spec, FIELD.instruction_pointer,
            counter == instruction.compare and instruction.target_cpu_address
                or (instruction.cpu_address + 1 + instruction.width))
    elseif kind == "set_loop_counter" then
        self.state:set(handler_spec, behaviour.counter_field, instruction.operand)
    elseif kind == "set_tempo" then
        self.state:set_raw(TEMPO, instruction.operand)
    elseif kind == "set_doubletime" then
        self.state:set_raw(BROKEN_DOUBLE_TIME, instruction.operand)
    elseif kind == "set_duty" then
        if behaviour.duty_gate then
            -- 0f:4639: the WRAM copy is written first and the register only when no sound effect
            -- is sounding.
            self.state:set(handler_spec, FIELD.duty, instruction.operand)
            if self.state:get(handler_spec, FIELD.sound_effect_duration) == 0 then
                self.state:write_register(handler_spec.register_duty, instruction.operand)
            end
        else
            self.state:write_register(handler_spec.register_duty, instruction.operand)
            self.state:set(handler_spec, FIELD.duty, instruction.operand)
        end
    elseif kind == "set_stereo_pan" then
        local pan_table = self.program.data.stereo_pan[handler_spec.name]
        local pan, pan_error = self.state:require_bank_byte(
            pan_table.base_cpu_address + instruction.operand,
            handler_spec.name .. " stereo pan")
        if pan == nil then
            return failure(pan_error)
        end
        if handler_spec.pan_stores_shadow then
            -- 0f:4649 stores wMusicStereoPanChannel1 so soundEffectRestoreChannel1 (0f:414d)
            -- can put it back, and skips NR51 while a sound effect is sounding.
            self.state:set(handler_spec, FIELD.stereo_pan, pan)
            if self.state:get(handler_spec, FIELD.sound_effect_duration) ~= 0 then
                return { ok = true }
            end
        end
        self.state:write_register(NR51_PAN,
            bor(band(self.state:register(NR51_PAN), handler_spec.pan_mask), pan))
    elseif kind == "set_volume_envelope" or kind == "set_vibrato_envelope" then
        local volume = kind == "set_volume_envelope"
        local what = volume and "volume envelope" or "vibrato envelope"
        local bank, bank_error = self.state:require_bank(instruction.operand, what)
        if bank == nil then
            return failure(bank_error)
        end
        self.state:set_word(handler_spec,
            volume and FIELD.volume_envelope or FIELD.vibrato_envelope, instruction.operand)
        if behaviour.stores_pointer ~= false then
            self.state:set_word(handler_spec,
                volume and FIELD.volume_pointer or FIELD.vibrato_pointer, instruction.operand)
        end
    elseif kind == "set_wave_volume" then
        self.state:set(handler_spec, FIELD.volume, instruction.operand)
        self.state:write_register(handler_spec.register_volume, instruction.operand)
    elseif kind == "load_wave_table" then
        self.state:set_hram(HRAM.wave_table_pointer, instruction.operand % 0x100)
        self.state:set_hram(HRAM.wave_table_pointer + 1, math.floor(instruction.operand / 0x100) % 0x100)
        return self:_load_wave_table(instruction.operand)
    end
    return { ok = true }
end

-- 0f:47ad musicLoadWaveTable
function MusicPlayer:_load_wave_table(address)
    local bank, bank_error = self.state:require_bank(address, "wave table")
    if bank == nil then
        return failure(bank_error)
    end
    self.state:write_register(NR30_WAVE_POWER, WAVETABLE_NR30_OFF)
    for offset = 0, WAVE_RAM_BYTES - 1 do
        local value = self.state:rom_byte(address + offset)
        if value == nil then
            return failure(failure_message("music request $%02x wave table $%04x is truncated",
                self.request_id or 0, address))
        end
        self.state:write_register(WAVE_RAM_FIRST + offset, value)
    end
    self.state:write_register(NR30_WAVE_POWER, WAVETABLE_NR30_ON)
    self.state:write_register(NR32_WAVE_VOLUME, WAVETABLE_NR32)
    self.state:write_register(NR34_WAVE_FREQUENCY, WAVETABLE_NR34)
    return { ok = true }
end

-- 0f:47ef / 0f:4869 / 0f:48e3: one channel's vibrato and volume envelope stage.
function MusicPlayer:_vibrato_and_volume(spec)
    -- `ld A, [wSoundEffectDurationChannelX]; ld E, A; ld A, [wMusicEndedOnChannelX]; or A, E`
    if bor(self.state:get(spec, FIELD.sound_effect_duration), self.state:get(spec, FIELD.ended)) ~= 0 then
        return { ok = true }
    end
    if self.state:hram(spec.note_duration_copy) == 0 then return { ok = true } end
    if self.state:get(spec, FIELD.note_pitch) == MusicProgram.NOTE_PITCH_REST then
        return { ok = true }
    end
    local duration = byte(self.state:get(spec, FIELD.vibrato_duration) - 1)
    self.state:set(spec, FIELD.vibrato_duration, duration)
    if duration == 0 then
        local what = spec.name .. " vibrato envelope"
        local entry, entry_error = self:_read_envelope_entry(
            self.state:get_word(spec, FIELD.vibrato_pointer), what)
        if entry == nil then
            return failure(entry_error)
        end
        self.state:set(spec, FIELD.vibrato_duration, entry.duration)
        self.state:set_word(spec, FIELD.vibrato_pointer, entry.cursor)
        local shifted = self.state:get_word(spec, FIELD.current_pitch) + to_signed(entry.value)
        if shifted < 0 then shifted = shifted + 0x10000 end
        self.state:write_register(spec.register_frequency_low, shifted % 0x100)
        self.state:write_register(spec.register_frequency_high, math.floor(shifted / 0x100) % 0x08)
    end
    if not spec.volume_envelope_stage then
        return { ok = true }
    end
    local volume_duration = self.state:get(spec, FIELD.volume_duration)
    if volume_duration == VOLUME_ENVELOPE_DISABLED then return { ok = true } end
    volume_duration = byte(volume_duration - 1)
    self.state:set(spec, FIELD.volume_duration, volume_duration)
    if volume_duration ~= 0 then return { ok = true } end
    local what = spec.name .. " volume envelope"
    local entry, entry_error = self:_read_envelope_entry(
        self.state:get_word(spec, FIELD.volume_pointer), what)
    if entry == nil then
        return failure(entry_error)
    end
    self.state:set(spec, FIELD.volume_duration, entry.duration)
    self.state:write_register(spec.register_volume, entry.value)
    self.state:write_register(spec.register_frequency_high, self.state:get(spec, FIELD.current_pitch + 1))
    self.state:set_word(spec, FIELD.volume_pointer, entry.cursor)
    return { ok = true }
end

-- 0f:428b musicTempoPlayNotes for one channel: decrement its note duration, and when it reaches
-- zero run instructions until one of them is a note, a rest, or the $ff terminator.
function MusicPlayer:_tempo_play_channel(spec)
    if self.state:get(spec, FIELD.ended) == TERMINATED then return { ok = true } end
    local duration = byte(self.state:get(spec, FIELD.note_duration) - 1)
    self.state:set(spec, FIELD.note_duration, duration)
    self.state:set_hram(spec.note_duration_copy, duration)
    if duration ~= 0 then return { ok = true } end
    local track = self.program[spec.name]
    local steps = 0
    while true do
        steps = steps + 1
        if steps > MAX_INSTRUCTIONS_PER_TICK then
            return failure(failure_message(
                "music request $%02x %s ran %d instructions in one tempo tick without a note",
                self.request_id or 0, spec.name, MAX_INSTRUCTIONS_PER_TICK))
        end
        local address = self.state:get_word(spec, FIELD.instruction_pointer)
        local instruction = track.instructions[address]
        if instruction == nil then
            return failure(failure_message(
                "music request $%02x %s instruction pointer $%04x has no decoded instruction",
                self.request_id or 0, spec.name, address))
        end
        if instruction.op == "unknown" then
            return failure(failure_message(
                "music request $%02x %s reached undecoded byte $%02x at $%04x",
                self.request_id or 0, spec.name, instruction.opcode, address))
        end
        -- getNextMusicInstructionChannelX (0f:47d9) advances the pointer by exactly one byte.
        self.state:set_word(spec, FIELD.instruction_pointer, address + 1)
        local opcode = instruction.opcode
        if opcode <= MusicProgram.NOTE_CEILING then
            return self:_tempo_note(spec, instruction)
        elseif opcode == MusicProgram.TERMINATOR then
            return self:_terminate(spec)
        elseif opcode <= MusicProgram.OCTAVE_CEILING then
            local octave = self.state:get(spec, FIELD.octave)
            if instruction.op == "octave_relative" then
                local offset = self.program.data.relative_octave_offsets[instruction.index + 1]
                if offset == nil then
                    return failure(failure_message(
                        "music request $%02x %s relative octave %d at $%04x is outside the table",
                        self.request_id or 0, spec.name, instruction.index, address))
                end
                octave = byte(octave + to_signed(offset))
            else
                octave = byte(instruction.index * MusicProgram.OCTAVE_UNIT_BYTES)
            end
            self.state:set(spec, FIELD.octave, octave)
        else
            local applied, applied_error = self:_apply_opcode(spec, instruction)
            if applied == nil then
                return failure(applied_error)
            end
        end
    end
end

function MusicPlayer:_tempo_note(spec, instruction)
    local duration = self.program.data.note_durations[instruction.duration_index + 1]
    if duration == nil then
        return failure(failure_message(
            "music request $%02x %s note duration %d at $%04x is outside the table",
            self.request_id or 0, spec.name, instruction.duration_index, instruction.cpu_address))
    end
    self.state:set(spec, FIELD.note_duration, duration)
    local pitch = instruction.pitch
    self.state:set(spec, FIELD.note_pitch, pitch)
    if pitch == MusicProgram.NOTE_PITCH_SKIP then return { ok = true } end
    if spec.rest_gated_by_sound_effect and self.state:get(spec, FIELD.sound_effect_duration) ~= 0 then
        return { ok = true }
    end
    if pitch == MusicProgram.NOTE_PITCH_REST then return self:_rest(spec) end
    return self:_play_note(spec, pitch)
end

-- ---------------------------------------------------------------- musicPlayStep

function MusicPlayer:_music_tempo_play_notes()
    for _, channel in ipairs(TEMPO_ORDER) do
        local stepped, step_error = self:_tempo_play_channel(CHANNEL_SPECS[channel])
        if stepped == nil then
            return failure(failure_message("music request $%02x tempo step: %s",
                self.request_id or 0, step_error))
        end
    end
    return { ok = true }
end

-- 0f:4257 musicPlayStep: the tempo counter, then two tempo steps on carry, then exactly one
-- channel's envelope stage, selected by hVibratoVolumeChannelSelection.
function MusicPlayer:play_step()
    local counter = self.state:raw(TEMPO_TIME_COUNTER)
    local tempo = self.state:raw(TEMPO)
    local sum = counter + tempo
    self.state:set_raw(TEMPO_TIME_COUNTER, sum)
    if sum > 0xFF then
        -- 0f:4267 loads wMusicBrokenDoubleTimeMode and branches on it, but the branch is `call`,
        -- so the second tempo step always runs. The flag is still part of the cycle key.
        for _ = 1, 2 do
            local stepped, step_error = self:_music_tempo_play_notes()
            if stepped == nil then
                return failure(step_error)
            end
        end
    end
    local selection = byte(self.state:hram(HRAM.vibrato_channel_selection) + 1)
    if selection == VIBRATO_CHANNEL_LIMIT then
        selection = 0
    end
    self.state:set_hram(HRAM.vibrato_channel_selection, selection)
    local staged, stage_error = self:_vibrato_and_volume(
        CHANNEL_SPECS[STAGE_FOR_SELECTION[selection + 1]])
    if staged == nil then
        return failure(failure_message("music request $%02x envelope stage: %s",
            self.request_id or 0, stage_error))
    end
    self.frames = self.frames + 1
    return { ok = true }
end

-- ------------------------------------------------------------------- lifecycle

-- 0f:411d musicSpecialSongCheckFinished: all three music channels ended.
function MusicPlayer:is_finished()
    for _, channel in ipairs(TEMPO_ORDER) do
        if self.state:get(CHANNEL_SPECS[channel], FIELD.ended) ~= TERMINATED then return false end
    end
    return true
end

return MusicPlayer
