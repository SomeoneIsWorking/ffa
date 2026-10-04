-- FFA's music sequencer memory: the state musicInitChannels builds, and every byte the bank-$0F
-- music engine writes into it.
--
-- This is a port of third_party/FFA-Disassembly/src/bank0F_soundengine.asm, which
-- scripts/build-rom.sh proves is byte-identical to the supplied ROM:
--
--   initSoundEngineReal      0f:4048  rNR52, musicInitChannels, the four ended flags, the four DAC
--                                    volumes, muteSoundEngine, NR50, NR51, $ff90..$ff9f
--   musicInitChannels        0f:4084  $ff and $3c, then musicChannelInitData copied three times
--   musicChannelInitData     0f:417a  the twenty-four byte per-channel block
--   muteSoundEngine          0f:40d1  NR10, NR13, NR23, NR31, NR33, NR14, NR24, NR34, NR42, NR44
--   musicSongPlay            0f:40a7  musicInitChannels, then the three track pointers
--   musicSongInit            0f:409e  a song number of zero is silence, not a song
--
-- What lives here is memory, not behaviour: the WRAM span the guest producer's cycle key covers,
-- the HRAM span inside it, the APU register file, the three identical twenty-four byte channel
-- blocks twenty-six bytes apart, the register filter the guest producer observes, and the init the
-- engine starts from. love/game/music_player.lua owns the frame -- musicPlayStep, the tempo step,
-- the envelope stages and the thirty-three opcode handlers -- and writes through this module, so
-- there is one state authority rather than two.
--
-- The cycle key the guest producer compares is the WRAM span wMusicTempoTimeCounter..
-- wSoundsMusicRestorePitchChannel1.high, the HRAM span hVibratoVolumeChannelSelection..
-- hWaveTablePointer.high, and NR51, which the pan opcodes read before they update it. Bytes
-- inside these spans that the engine never writes are constants, so their value cannot change
-- whether two keys are equal; they are zeroed here so cycle_key() can read the span whole.
--
-- Registers are recorded exactly as the CPU writes them. The source's byte is the observation;
-- SameBoy's per-register write masks are applied afterwards by the APU, so a value like NR12 = $64
-- (bit 1 is read-only) is recorded as $64.

local MusicProgram = require("love.assets.music_program")

local MusicState = {}
MusicState.__index = MusicState

-- wMusicEndedOnChannelX once that channel's $ff terminator has run, and the value
-- initSoundEngineReal seeds every channel with.
local TERMINATED = 0xFF

MusicState.TERMINATED = TERMINATED

-- The register filter the guest producer observes (music_register_oracle_main.cpp's
-- register_name): the three music channels' writable registers, NR51, and the wave RAM.
MusicState.OBSERVED_REGISTERS = {
    { address = 0xFF11, name = "channel_1_duty" },
    { address = 0xFF12, name = "channel_1_volume" },
    { address = 0xFF13, name = "channel_1_frequency_low" },
    { address = 0xFF14, name = "channel_1_frequency_high" },
    { address = 0xFF16, name = "channel_2_duty" },
    { address = 0xFF17, name = "channel_2_volume" },
    { address = 0xFF18, name = "channel_2_frequency_low" },
    { address = 0xFF19, name = "channel_2_frequency_high" },
    { address = 0xFF1A, name = "channel_3_enable" },
    { address = 0xFF1C, name = "channel_3_volume" },
    { address = 0xFF1D, name = "channel_3_frequency_low" },
    { address = 0xFF1E, name = "channel_3_frequency_high" },
    { address = 0xFF25, name = "stereo_pan" },
    { address = 0xFF30, name = "wave_00" },
    { address = 0xFF31, name = "wave_01" },
    { address = 0xFF32, name = "wave_02" },
    { address = 0xFF33, name = "wave_03" },
    { address = 0xFF34, name = "wave_04" },
    { address = 0xFF35, name = "wave_05" },
    { address = 0xFF36, name = "wave_06" },
    { address = 0xFF37, name = "wave_07" },
    { address = 0xFF38, name = "wave_08" },
    { address = 0xFF39, name = "wave_09" },
    { address = 0xFF3A, name = "wave_10" },
    { address = 0xFF3B, name = "wave_11" },
    { address = 0xFF3C, name = "wave_12" },
    { address = 0xFF3D, name = "wave_13" },
    { address = 0xFF3E, name = "wave_14" },
    { address = 0xFF3F, name = "wave_15" },
}

local OBSERVED_INDEX = {}
for index, register in ipairs(MusicState.OBSERVED_REGISTERS) do
    OBSERVED_INDEX[register.address] = index
end

-- Registers the source writes that the guest producer does not observe. Playback needs them, so
-- they are modelled and simply not recorded.
local NR52_POWER = 0xFF26 -- rNR52, written once by initSoundEngineReal
local NR50_MASTER_VOLUME = 0xFF24 -- rNR50
local NR10_SWEEP = 0xFF10 -- rNR10, muteSoundEngine and soundEffectRestoreChannel1
local NR31_WAVE_LENGTH = 0xFF1B -- rNR31
local NR42_NOISE_VOLUME = 0xFF21 -- rNR42, rNR43 and rNR44
local NR43_NOISE_FREQUENCY = 0xFF22
local NR44_NOISE_CONTROL = 0xFF23
local NR51_PAN = 0xFF25
local NR30_WAVE_POWER = 0xFF1A -- rNR30
local NR32_WAVE_VOLUME = 0xFF1C -- rNR32
local NR34_WAVE_FREQUENCY = 0xFF1E -- rNR34

-- The cycle key the guest producer compares: the WRAM span wMusicTempoTimeCounter..
-- wSoundsMusicRestorePitchChannel1.high, the HRAM span hVibratoVolumeChannelSelection..
-- hWaveTablePointer.high, and NR51, which the pan opcodes read before they update it. Bytes
-- inside these spans that the engine never writes are constants, so they cannot change whether
-- two keys are equal.
local STATE_FIRST = 0xC100
local STATE_LAST = 0xC1CA
local HRAM_FIRST = 0xFF94
local HRAM_LAST = 0xFF9B
local WRAM_BYTES = STATE_LAST - STATE_FIRST + 1
local HRAM_BYTES = HRAM_LAST - HRAM_FIRST + 1
local STATE_BYTES = WRAM_BYTES + HRAM_BYTES + 1
local NR51_STATE_INDEX = WRAM_BYTES + HRAM_BYTES + 1

-- musicChannelInitData (0f:417a), the twenty-four byte block musicInitChannels copies three times.
local CHANNEL_INIT_DATA_CPU_ADDRESS = 0x417A
local CHANNEL_INIT_DATA_BYTES = 24

-- musicChannelInitData's own layout: the block musicInitChannels writes, which is the same
-- twenty-four byte layout the engine reads and writes per channel.
local FIELD = {
    sound_effect_duration = 0, -- wSoundEffectDurationChannelX
    note_duration = 1, -- wMusicNoteDurationChannelX
    instruction_pointer = 2, -- wMusicInstructionPointerChannelX, low then high
    vibrato_duration = 4, -- wMusicVibratoDurationChannelX
    vibrato_envelope = 5, -- wMusicVibratoEnvelopeChannelX, the address the opcode stored
    vibrato_pointer = 7, -- wMusicVibratoEnvelopePointerChannelX, the walking cursor
    octave = 9, -- wMusicOctaveChannelX
    duty = 10, -- wMusicNR11DutyCycleChannel1 / wMusicNR21DutyCycleChannel2
    current_pitch = 11, -- wMusicCurrentPitchChannelX, low then high
    loop_counter1 = 13, -- wMusicLoopCounter1ChannelX
    volume = 14, -- wMusicNR12DefaultVolumeChannel1 / wMusicNR22DefaultVolumeChannel2 /
                 -- wMusicVolumeChannel3
    note_pitch = 15, -- wMusicNotePitchChannelX
    stereo_pan = 16, -- wMusicStereoPanChannel1, channel 1 only
    ended = 17, -- wMusicEndedOnChannelX
    volume_duration = 18, -- wMusicVolumeDurationChannelX
    volume_envelope = 19, -- wMusicVolumeEnvelopeChannelX
    volume_pointer = 21, -- wMusicVolumeEnvelopePointerChannelX
    loop_counter2 = 23, -- wMusicLoopCounter2ChannelX
}

local HRAM = {
    vibrato_channel_selection = 0xFF94, -- hVibratoVolumeChannelSelection
    note_duration_copy_channel_2 = 0xFF95, -- hMusicNoteDurationChannel2Copy
    note_duration_copy_channel_1 = 0xFF96, -- hMusicNoteDurationChannel1Copy
    note_duration_copy_channel_3 = 0xFF97, -- hMusicNoteDurationChannel3Copy
    wave_table_pointer = 0xFF9A, -- hWaveTablePointer, low then high
}

-- wMusicEndedOnChannel4 ($c15b) and wSoundsMusicRestorePitchChannel1 (.high) ($c1c9) sit inside
-- the cycle key's WRAM span but outside the three channel blocks.
local ENDED_CHANNEL_4 = 0xC15B
local SOUND_RESTORE_PITCH_CHANNEL_1 = 0xC1C9
local BROKEN_DOUBLE_TIME = 0xC1C8 -- wMusicBrokenDoubleTimeMode
local TEMPO_TIME_COUNTER = 0xC100
local TEMPO = 0xC101
local INITIAL_TEMPO_TIME_COUNTER = 0xFF
local INITIAL_TICKS_PER_FRAME = 0x3C

-- musicTempoPlayNotes visits channel 2, then channel 1, then channel 3 (0f:428b, 0f:44e2,
-- 0f:4668). musicPlayStep's envelope stage reads hVibratoVolumeChannelSelection the other way
-- round: 0 runs channel 2's stage (0f:4279), 1 runs channel 1's (0f:4280), 2 runs channel 3's
-- (0f:4287).
local TEMPO_ORDER = { "channel_2", "channel_1", "channel_3" }
local STAGE_FOR_SELECTION = { "channel_2", "channel_1", "channel_3" }

local CHANNEL_SPECS = {
    channel_2 = {
        name = "channel_2",
        block = 0xC102,
        note_duration_copy = HRAM.note_duration_copy_channel_2,
        register_duty = 0xFF16, -- rNR21
        register_volume = 0xFF17, -- rNR22
        register_frequency_low = 0xFF18, -- rNR23
        register_frequency_high = 0xFF19, -- rNR24
        pan_mask = 0xDD, -- 0f:44d1
        volume_envelope_stage = true, -- 0f:483d
        rest_registers = { 0xFF18, 0xFF19 }, -- 0f:42c5
        rest_values = { 0xFF, 0x07 },
        rest_remembers_pitch = false,
        end_registers = { 0xFF18, 0xFF19 }, -- 0f:4315
        end_values = { 0xFF, 0x07 },
        rest_gated_by_sound_effect = false,
        note_masks_frequency_high = false,
    },
    channel_1 = {
        name = "channel_1",
        block = 0xC11A,
        note_duration_copy = HRAM.note_duration_copy_channel_1,
        register_duty = 0xFF11, -- rNR11
        register_volume = 0xFF12, -- rNR12
        register_frequency_low = 0xFF13, -- rNR13
        register_frequency_high = 0xFF14, -- rNR14
        pan_mask = 0xEE, -- 0f:465e
        pan_stores_shadow = true, -- 0f:4654 stores wMusicStereoPanChannel1
        volume_envelope_stage = true, -- 0f:48b7
        rest_registers = { 0xFF13, 0xFF14 }, -- 0f:4525
        rest_values = { 0xFF, 0x07 },
        rest_remembers_pitch = true, -- 0f:4529, 0f:4530
        end_registers = { 0xFF18, 0xFF19 }, -- 0f:457b: channel 2's registers, as the source has it
        end_values = { 0xFF, 0x07 },
        rest_gated_by_sound_effect = true, -- 0f:4519
        note_masks_frequency_high = false,
    },
    channel_3 = {
        name = "channel_3",
        block = 0xC132,
        note_duration_copy = HRAM.note_duration_copy_channel_3,
        register_duty = nil,
        register_volume = NR32_WAVE_VOLUME, -- rNR32
        register_frequency_low = 0xFF1D, -- rNR33
        register_frequency_high = NR34_WAVE_FREQUENCY, -- rNR34
        pan_mask = 0xBB, -- 0f:478e
        volume_envelope_stage = false, -- musicVibratoAndVolumeChannel3 returns after vibrato
        rest_registers = { NR32_WAVE_VOLUME }, -- 0f:46a2
        rest_values = { 0x00 },
        rest_remembers_pitch = false,
        end_registers = { 0xFF1D, 0xFF1E }, -- 0f:46d6
        end_values = { 0xFF, 0x07 },
        rest_gated_by_sound_effect = false,
        note_masks_frequency_high = true, -- 0f:46c2
    },
}

-- The addresses love/game/music_player.lua writes through this module's accessors.
MusicState.HRAM = HRAM
MusicState.NR51_PAN = NR51_PAN
MusicState.NR32_WAVE_VOLUME = NR32_WAVE_VOLUME
MusicState.NR34_WAVE_FREQUENCY = NR34_WAVE_FREQUENCY
MusicState.NR30_WAVE_POWER = NR30_WAVE_POWER
MusicState.SOUND_RESTORE_PITCH_CHANNEL_1 = SOUND_RESTORE_PITCH_CHANNEL_1

MusicState.CHANNELS = CHANNEL_SPECS
MusicState.TEMPO_ORDER = TEMPO_ORDER
MusicState.STAGE_FOR_SELECTION = STAGE_FOR_SELECTION
MusicState.FIELD = FIELD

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

-- musicSongInit (0f:409e): a song number of zero is not a song, it is silence. The source
-- re-initialises the engine and returns without touching a track pointer.
function MusicState.is_silence_request(request_id)
    return request_id == 0
end

-- The state musicSongPlay leaves behind: initSoundEngineReal, then musicSongPlay again. Both are
-- the source's own sequence -- musicSongPlay calls musicInitChannels once more -- so they are run
-- in that order here rather than collapsed into one pass.
function MusicState.new(program, options)
    options = options or {}
    if type(program) ~= "table" or type(program.channel_1) ~= "table"
        or type(program.channel_2) ~= "table" or type(program.channel_3) ~= "table" then
        return failure("music playback needs all three decoded tracks")
    end
    if type(options.rom) ~= "string" or #options.rom == 0 then
        return failure("music playback needs the FFA ROM bytes for its note and envelope tables")
    end
    local state = {}
    for index = 1, STATE_BYTES do state[index] = 0x00 end
    local instance = setmetatable({
        rom = options.rom,
        program = program,
        request_id = program.request_id,
        state = state,
        apu = {},
        writes = {},
    }, MusicState)
    local init_error = instance:_init_sound_engine_real()
    if init_error ~= nil then
        return failure(init_error)
    end
    local play_error = instance:_music_song_play()
    if play_error ~= nil then
        return failure(play_error)
    end
    return instance
end

-- ------------------------------------------------------------------ state access

-- Lua tables are one-based and cycle_key() reads the span whole, so both spans are indexed
-- from one: $c100 is state[1] and NR51 is state[STATE_BYTES].
function MusicState:ram_index(cpu_address)
    return cpu_address - STATE_FIRST + 1
end

function MusicState:hram_index(cpu_address)
    return WRAM_BYTES + (cpu_address - HRAM_FIRST) + 1
end

function MusicState:_read_state(index)
    return self.state[index] or 0
end

function MusicState:_write_state(index, value)
    self.state[index] = byte(value)
end

function MusicState:_read_word(low_index)
    return self:_read_state(low_index) + self:_read_state(low_index + 1) * 0x100
end

function MusicState:_write_word(low_index, value)
    self:_write_state(low_index, value % 0x100)
    self:_write_state(low_index + 1, math.floor(value / 0x100) % 0x100)
end

function MusicState:get(spec, offset)
    return self:_read_state(self:ram_index(spec.block + offset))
end

function MusicState:set(spec, offset, value)
    self:_write_state(self:ram_index(spec.block + offset), value)
end

function MusicState:get_word(spec, offset)
    return self:_read_word(self:ram_index(spec.block + offset))
end

function MusicState:set_word(spec, offset, value)
    self:_write_word(self:ram_index(spec.block + offset), value)
end

-- The WRAM bytes the engine writes that sit outside the three channel blocks:
-- wMusicTempoTimeCounter, wMusicTempo, wMusicEndedOnChannel4, wMusicBrokenDoubleTimeMode and
-- wSoundsMusicRestorePitchChannel1.
function MusicState:raw(cpu_address)
    return self:_read_state(self:ram_index(cpu_address))
end

function MusicState:set_raw(cpu_address, value)
    self:_write_state(self:ram_index(cpu_address), value)
end

function MusicState:hram(cpu_address)
    return self:_read_state(self:hram_index(cpu_address))
end

function MusicState:set_hram(cpu_address, value)
    self:_write_state(self:hram_index(cpu_address), value)
end

-- soundEffectPlay (0f:493c) loads channel 1's and channel 4's duration counters with 1. Only
-- channel 1's counter is inside the music engine's view of the sound-effect state; channels 2
-- and 3 are read by the envelope stages but never written by anything in the ROM, so they stay
-- at the zero musicInitChannels put there.
function MusicState:set_sound_effect_duration(channel, value)
    local spec = CHANNEL_SPECS[channel]
    if spec == nil then
        return failure(failure_message("music has no sound-effect state for %s", tostring(channel)))
    end
    self:set(spec, FIELD.sound_effect_duration, value)
    return { ok = true }
end

-- ------------------------------------------------------------- register recording

function MusicState:write_register(address, value)
    local byte_value = byte(value)
    self.apu[address] = byte_value
    local index = OBSERVED_INDEX[address]
    if index ~= nil then
        -- Packed as index * $100 + value so a frame's writes are one flat array.
        self.writes[#self.writes + 1] = index * 0x100 + byte_value
    end
    if address == NR51_PAN then
        self:_write_state(NR51_STATE_INDEX, byte_value)
    end
end

function MusicState:register(address)
    return self.apu[address] or 0
end

-- The frame's register writes, packed as index * $100 + value in the order the CPU issued them.
-- clear_writes() starts the next frame's list; the guest producer observes exactly this stream.
function MusicState:clear_writes()
    self.writes = {}
end

-- The name of one of the OBSERVED_REGISTERS, by its index in that list.
function MusicState.register_name(index)
    local register = MusicState.OBSERVED_REGISTERS[index]
    if register == nil then
        return nil, string.format("music has no observed register %s", tostring(index))
    end
    return register.name
end

-- -------------------------------------------------------------- ROM data access

function MusicState:rom_byte(cpu_address)
    return MusicProgram.read_bank_byte(self.rom, cpu_address)
end

function MusicState:rom_word(cpu_address)
    local low = self:rom_byte(cpu_address)
    local high = self:rom_byte(cpu_address + 1)
    if low == nil or high == nil then return nil end
    return low + high * 0x100
end

-- Every address the engine walks as data -- volume and vibrato envelopes, wave tables, the note
-- frequency table, the stereo pan tables -- is in the sound bank for these programs. One that is
-- not would need memory this module does not model, so it is refused by address rather than read
-- from somewhere else.
function MusicState:require_bank(cpu_address, what)
    if MusicProgram.bank_pointer(cpu_address) == nil then
        return failure(failure_message("music request $%02x %s addresses $%04x, outside bank $%02x",
            self.request_id or 0, what, cpu_address or -1, MusicProgram.SOUND_BANK))
    end
    return { ok = true }
end

function MusicState:require_bank_byte(cpu_address, what)
    local bank, bank_error = self:require_bank(cpu_address, what)
    if bank == nil then
        return failure(bank_error)
    end
    local value = self:rom_byte(cpu_address)
    if value == nil then
        return failure(failure_message("music request $%02x %s has no byte at $%04x",
            self.request_id or 0, what, cpu_address))
    end
    return value
end

-- ---------------------------------------------------------- initSoundEngineReal

-- 0f:4084 musicInitChannels writes $ff then $3c, then copies musicChannelInitData (0f:417a)
-- into $c102, $c11a and $c132.
function MusicState:_music_init_channels()
    local block = {}
    for offset = 0, CHANNEL_INIT_DATA_BYTES - 1 do
        local value, value_error = self:require_bank_byte(CHANNEL_INIT_DATA_CPU_ADDRESS + offset,
            "channel init data")
        if value == nil then
            return failure(value_error)
        end
        block[offset + 1] = value
    end
    self:set_raw(TEMPO_TIME_COUNTER, INITIAL_TEMPO_TIME_COUNTER)
    self:set_raw(TEMPO, INITIAL_TICKS_PER_FRAME)
    for _, channel in ipairs(TEMPO_ORDER) do
        local spec = CHANNEL_SPECS[channel]
        for offset = 0, CHANNEL_INIT_DATA_BYTES - 1 do
            self:_write_state(self:ram_index(spec.block + offset), block[offset + 1])
        end
    end
    return { ok = true }
end

-- 0f:40d1 muteSoundEngine
function MusicState:_mute_sound_engine()
    self:write_register(NR10_SWEEP, 0x00)
    self:write_register(0xFF13, 0xFF)
    self:write_register(0xFF18, 0xFF)
    self:write_register(NR31_WAVE_LENGTH, 0xFF)
    self:write_register(0xFF1D, 0xFF)
    self:write_register(0xFF14, 0x07)
    self:write_register(0xFF19, 0x07)
    self:write_register(0xFF1E, 0x07)
    self:write_register(NR42_NOISE_VOLUME, 0x00)
    self:write_register(NR43_NOISE_FREQUENCY, 0x00)
    self:write_register(NR44_NOISE_CONTROL, 0x80)
end

-- 0f:4048 initSoundEngineReal. Its `ld HL, hCurrentMusic; ld C, $10` loop clears sixteen HRAM
-- bytes from $ff90; the music engine owns the eight of them from $ff94 to $ff9b, and those are
-- cleared here. The other eight are the request flags runSoundEngineReal owns and the sound
-- effect loop counters the sound-effect voice owns, so neither belongs to this state.
function MusicState:_init_sound_engine_real()
    self:write_register(NR52_POWER, 0xFF)
    local initialised = self:_music_init_channels()
    if initialised == nil then
        return initialised
    end
    for _, channel in ipairs(TEMPO_ORDER) do
        self:set(CHANNEL_SPECS[channel], FIELD.ended, TERMINATED)
    end
    self:set_raw(ENDED_CHANNEL_4, TERMINATED)
    self:write_register(0xFF12, 0x10)
    self:write_register(0xFF17, 0x10)
    self:write_register(NR32_WAVE_VOLUME, 0x10)
    self:write_register(NR42_NOISE_VOLUME, 0x10)
    self:_mute_sound_engine()
    self:set(CHANNEL_SPECS.channel_1, FIELD.sound_effect_duration, 0x00)
    self:write_register(NR50_MASTER_VOLUME, 0x77)
    self:write_register(NR51_PAN, 0xFF)
    for offset = 0, HRAM_BYTES - 1 do
        self:_write_state(self:hram_index(HRAM_FIRST + offset), 0x00)
    end
    self:set_raw(BROKEN_DOUBLE_TIME, 0x00)
    return nil
end

-- 0f:40a7 musicSongPlay: musicInitChannels, then three track pointers out of
-- musicSongChannelPointers in the order channel 2, channel 1, channel 3.
function MusicState:_music_song_play()
    local initialised = self:_music_init_channels()
    if initialised == nil then
        return initialised
    end
    for _, channel in ipairs(MusicProgram.CHANNEL_ORDER) do
        self:set_word(CHANNEL_SPECS[channel], FIELD.instruction_pointer,
            self.program[channel].start_cpu_address)
    end
    return nil
end

-- The guest producer's cycle key: the WRAM span wMusicTempoTimeCounter..
-- wSoundsMusicRestorePitchChannel1.high, the HRAM span hVibratoVolumeChannelSelection..
-- hWaveTablePointer.high, and NR51. Two equal keys mean the sequencer's whole state recurred,
-- which is how a request is classified as a repeat.
function MusicState:cycle_key()
    return string.char(table.unpack(self.state, 1, STATE_BYTES))
end

return MusicState
