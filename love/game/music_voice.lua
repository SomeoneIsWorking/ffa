-- Playback owner for FFA's three-track music.
--
-- love/assets/music_program.lua decodes bank $0F's music programs and love/game/music_player.lua
-- is the sequencer; their headers carry the 0f: address of every rule. This module owns what
-- happens to a decoded song in the shipping product: the request lifecycle, the mapping from the
-- sequencer's ordered register writes onto love/game/dmg_synth.lua, and chunked PCM delivery. It
-- re-implements no rule of its own.
--
-- The lifecycle is the source's, not the differential's:
--
--   * musicSongInit (0f:409e) treats a song number of zero as silence: it re-initialises the
--     engine and returns without touching a track pointer. So `set_music(0)` stops the music
--     rather than starting a song, and 1..$1e are the thirty songs musicSongChannelPointers holds.
--   * A song REPLACES the previous one, the way runSoundEngineReal (0f:4031) re-initialises
--     whenever hCurrentMusic differs from hPlayingMusic.
--   * A song ends when all three music channels are ended (0f:411d), which is what
--     musicSpecialSongCheckFinished tests. Until then it keeps sounding, including across the
--     point where the sequencer's own state repeats; that repeat is the guest producer's
--     observation, not the source's, and this module does not treat it as an ending.
--   * The four WRAM bytes soundEffectRestoreChannel1 (0f:414d) reads belong to this voice, because
--     the music engine's opcodes are the only things in the ROM that write them. It publishes them
--     on request (channel_1_restore_snapshot) and applies the restore to its own channel 1
--     (apply_channel_1_restore); love/game/channel1_restore.lua owns the rule itself.
--
-- PCM comes from dmg_synth, one instance per square channel. Both instances are created together
-- and advanced one frame at a time, so their 512 Hz frame sequencers and 64 Hz envelope clocks
-- stay in the same phase, which is what the hardware's single shared sequencer gives.
--
-- What is NOT rendered: the wave channel. dmg_synth models a square channel and the noise
-- channel, and FFA's music uses channel 1, channel 2 and the wave channel, so channel 3's NR30,
-- NR32, NR33, NR34 and wave RAM writes are modelled and recorded by the sequencer but reach no
-- synthesiser. Rendering them would mean a second synthesiser for one channel, which is not this
-- module's to write; the register-level fidelity of channel 3 is proven out of process by
-- tools/check_music_register_oracle.py, and its audibility is a named gap, not a silent one.

local Channel1Restore = require("love.game.channel1_restore")
local DmgSynth = require("love.game.dmg_synth")
local MusicProgram = require("love.assets.music_program")
local MusicPlayer = require("love.game.music_player")
local MusicState = require("love.game.music_state")
local MusicVoice = {}
MusicVoice.__index = MusicVoice

MusicVoice.DEFAULT_CHUNK_SAMPLES = 1024

-- Where each of the sequencer's observed register writes lands in a dmg_synth instance:
-- { square = the instance, register = the 1-based NR10..NR14 index }. Channel 3's writes are
-- absent by design; see the header.
-- One DmgSynth mixes all three channels the music uses (pulse 1, pulse 2 and the wave channel), so
-- both pulse voices and the wave voice write into the same synth. `square` is 1 or 2 and selects
-- which pulse channel; `wave` is channel 3.
local SQUARE_WRITE_TARGETS = {
    [MusicState.OBSERVED_REGISTERS[1].address] = { square = 1, register = 2 }, -- rNR11
    [MusicState.OBSERVED_REGISTERS[2].address] = { square = 1, register = 3 }, -- rNR12
    [MusicState.OBSERVED_REGISTERS[3].address] = { square = 1, register = 4 }, -- rNR13
    [MusicState.OBSERVED_REGISTERS[4].address] = { square = 1, register = 5 }, -- rNR14
    [MusicState.OBSERVED_REGISTERS[5].address] = { square = 2, register = 2 }, -- rNR21
    [MusicState.OBSERVED_REGISTERS[6].address] = { square = 2, register = 3 }, -- rNR22
    [MusicState.OBSERVED_REGISTERS[7].address] = { square = 2, register = 4 }, -- rNR23
    [MusicState.OBSERVED_REGISTERS[8].address] = { square = 2, register = 5 }, -- rNR24
}
-- Channel 3 is the wave channel, whose registers are rNR30..rNR34 and whose wave RAM is the
-- sixteen-byte window rWR0..rWRF ($ff30..$ff3f). FFA's music uses it for the bass line, so it
-- reaches the same synthesiser the two pulse channels do rather than being recorded and discarded.
local WAVE_WRITE_TARGETS = {
    [MusicState.OBSERVED_REGISTERS[9].address] = 1,  -- rNR30: DAC enable and length
    [MusicState.OBSERVED_REGISTERS[10].address] = 3, -- rNR32: output level
    [MusicState.OBSERVED_REGISTERS[11].address] = 4, -- rNR33: frequency low
    [MusicState.OBSERVED_REGISTERS[12].address] = 5, -- rNR34: frequency high and trigger
}
local WAVE_RAM_BASE = MusicState.OBSERVED_REGISTERS[14].address
local function failure(message)
    return nil, message
end

local function whole(value)
    return type(value) == "number" and value == math.floor(value)
end

function MusicVoice.new(rom, request_id, options)
    options = options or {}
    if type(rom) ~= "string" or #rom == 0 then
        return failure("music playback needs the FFA ROM bytes to decode requests")
    end
    if not whole(request_id) or request_id < MusicProgram.REQUEST_FIRST_ID
        or request_id > MusicProgram.REQUEST_COUNT then
        return failure(string.format("music request $%s is outside the source's $%02x..$%02x range",
            tostring(request_id), MusicProgram.REQUEST_FIRST_ID, MusicProgram.REQUEST_COUNT))
    end
    local chunk_samples = options.chunk_samples or MusicVoice.DEFAULT_CHUNK_SAMPLES
    if not whole(chunk_samples) or chunk_samples < 1 then
        return failure("music chunk size must be a positive whole number of samples")
    end
    local program, program_error = MusicProgram.decode_request(rom, request_id)
    if program == nil then
        return failure(program_error)
    end
    local player, player_error = MusicPlayer.new(program, { rom = rom })
    if player == nil then
        return failure(player_error)
    end
    local synths = { DmgSynth.new() }
    -- rNR10, register 1, is muteSoundEngine's and soundEffectRestoreChannel1's. The guest
    -- producer does not observe it, so the sequencer never records it; the sweep register is set
    -- once here instead of being routed.
    for _, synth in ipairs(synths) do
        local written, write_error = synth.square:write_register(1, 0x00)
        if written == nil then
            return failure(write_error)
        end
    end
    return setmetatable({
        request_id = request_id,
        player = player,
        synths = synths,
        chunk_samples = chunk_samples,
        buffer = {},
        buffer_head = 1,
        buffer_tail = 0,
        frames = 0,
        finished = false,
        register_writes = 0,
        channel_1_restores = 0,
    }, MusicVoice)
end

function MusicVoice:is_playing()
    return self.finished == false
end

-- The APU register file the sequencer wrote. love/game/music_state.lua is the owner; the voice
-- exposes it because 0f:465c and 0f:4660 read rNR51 before rewriting it, so a reader that wants
-- the register the pan opcodes left has to ask the same place the opcodes ask.
function MusicVoice:register(address)
    return self.player.state:register(address)
end

-- soundEffectRestoreChannel1 (0f:414d) reads five WRAM bytes this voice's sequencer owns and
-- writes them into the hardware's channel-1 registers when a channel-1 sound effect ends. The
-- snapshot is read live out of the sequencer state rather than cached, because 0f:4150 reads the
-- WRAM byte at the moment it restores, so the value is whatever the music engine has written by
-- then -- musicChannel1SetDutyCycle (0f:463c) owns the duty byte, musicInitChannels' copy of
-- musicChannelInitData owns the volume byte, the channel-1 rest note (0f:4529, 0f:4530) owns the
-- restore pitch, and musicOpCodeSetChannel1StereoPan (0f:4654) owns the pan byte.
function MusicVoice:channel_1_restore_snapshot()
    local state = self.player.state
    local spec = MusicState.CHANNELS.channel_1
    local pitch_low = state:raw(MusicState.SOUND_RESTORE_PITCH_CHANNEL_1)
    return {
        duty = state:get(spec, MusicState.FIELD.duty),
        volume = state:get(spec, MusicState.FIELD.volume),
        pitch_low = pitch_low,
        pitch_high = state:raw(MusicState.SOUND_RESTORE_PITCH_CHANNEL_1 + 1),
        stereo_pan = state:get(spec, MusicState.FIELD.stereo_pan),
        nr51 = state:register(MusicState.NR51_PAN),
    }
end

-- This voice's channel-1 register file, as the synthesiser holds it. soundEffectRestoreChannel1
-- (0f:414d) is one write to one hardware channel 1, and apply_channel_1_restore() below puts it
-- here; a reader needs the same view to see that it arrived.
function MusicVoice:channel_1_registers()
    local registers = {}
    for index = 1, #self.synths[1].square.nr do
        registers[index] = self.synths[1].square.nr[index]
    end
    return registers
end

-- Apply a restore the caller got from Channel1Restore.apply() to this voice's channel-1 renderer.
-- The DMG has ONE hardware channel 1 and this product renders it from two synths, so the sound
-- effect's copy of the routine and this one are two views of the same register file. This
-- module does not compute the bytes: love/game/channel1_restore.lua owns that rule.
function MusicVoice:apply_channel_1_restore(restore)
    local written, write_error = self.synths[1]:write_square(restore.registers)
    if written == nil then
        return failure(write_error)
    end
    self.channel_1_restores = self.channel_1_restores + 1
    return { ok = true, stereo_pan = restore.stereo_pan }
end

-- The sound effect in progress is one shared WRAM byte: soundEffectPlay (0f:493c) loads
-- wSoundEffectDurationChannel1 with 1 and musicChannel1SetDutyCycle (0f:4640) and
-- musicOpCodeSetChannel1StereoPan (0f:4657) both skip their register while it is nonzero, so the
-- sound-effect voice reports its channel-1 duration here and the sequencer sees the source's own
-- byte rather than a guess.
function MusicVoice:advance(sound_effect_duration)
    if self.finished then return { ok = true, playing = false } end
    local set, set_error = self.player.state:set_sound_effect_duration("channel_1",
        whole(sound_effect_duration) and sound_effect_duration or 0)
    if set == nil then
        return failure(set_error)
    end
    local stepped, step_error = self.player:play_step()
    if stepped == nil then
        self.finished = true
        return failure(step_error)
    end
    self.frames = self.frames + 1
    self:_apply_writes(self.player.state.writes)
    for _, synth in ipairs(self.synths) do
        synth:advance_frame()
        local produced = synth:take_samples()
        for index = 1, #produced do
            self.buffer_tail = self.buffer_tail + 1
            self.buffer[self.buffer_tail] = produced[index]
        end
    end
    if self.player:is_finished() then
        self.finished = true
    end
    return { ok = true, playing = self:is_playing(), frames = self.frames }
end

-- The sequencer's ordered writes reach the synthesiser in the order the CPU issued them, because
-- a trigger on rNR14 reloads the envelope from whatever rNR12 currently holds and a reordering
-- would change what the channel starts at.
function MusicVoice:_apply_writes(writes)
    for position = 1, #writes do
        local packed = writes[position]
        local register_index = math.floor(packed / 0x100)
        local value = packed % 0x100
        self.register_writes = self.register_writes + 1
        local address = MusicState.OBSERVED_REGISTERS[register_index].address
        local target = SQUARE_WRITE_TARGETS[address]
        if target ~= nil then
            local written = self.synths[1][target.square == 2 and "square2" or "square"]
    :write_register(target.register, value)
            if written == nil then
                error(string.format("music request $%02x cannot write r%04x",
                    self.request_id, address), 0)
            end
        end
        local wave_register = WAVE_WRITE_TARGETS[address]
        if wave_register ~= nil then
            local written = self.synths[1].wave:write_register(wave_register, value)
            if written == nil then
                error(string.format("music request $%02x cannot write r%04x",
                    self.request_id, address), 0)
            end
        end
        if address >= WAVE_RAM_BASE and address <= WAVE_RAM_BASE + 15 then
            local written = self.synths[1].wave:write_wave_ram(address - WAVE_RAM_BASE, value)
            if written == nil then
                error(string.format("music request $%02x cannot write wave RAM r%04x",
                    self.request_id, address), 0)
            end
        end
    end
end

-- Hand out at most `count` samples (default: the configured chunk size). This partitions the
-- rendered buffer; it never resamples, filters, reorders or re-renders anything.
function MusicVoice:pull(count)
    count = count or self.chunk_samples
    if not whole(count) or count < 0 then
        return failure("music pull size must be a whole number of samples")
    end
    local chunk = {}
    while #chunk < count and self.buffer_head <= self.buffer_tail do
        chunk[#chunk + 1] = self.buffer[self.buffer_head]
        self.buffer[self.buffer_head] = nil
        self.buffer_head = self.buffer_head + 1
    end
    if self.buffer_head > self.buffer_tail then
        self.buffer_head, self.buffer_tail = 1, 0
    end
    return { ok = true, samples = chunk, remaining = self:pending_samples() }
end

function MusicVoice:pending_samples()
    return self.buffer_tail - self.buffer_head + 1
end

function MusicVoice:stats()
    return {
        request_id = self.request_id,
        frames = self.frames,
        register_writes = self.register_writes,
        channel_1_restores = self.channel_1_restores,
        finished = self.finished,
        pending_samples = self:pending_samples(),
    }
end

return MusicVoice