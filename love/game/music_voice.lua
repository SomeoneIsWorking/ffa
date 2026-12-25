-- One song playing: love/game/music_player.lua steps FFA's three tracks (love/assets/music_program.lua decodes them, with the 0f:
-- address of every rule), and this hands each frame's register writes to the sound chip that love/game/audio.lua gave it.
--
--   * A song number of zero is silence (musicSongInit, 0f:409e), so songs here are 1 to $1e.
--   * A song ends when all three of its tracks have ended (0f:411d). A song that repeats goes on for ever.
--   * The four WRAM bytes soundEffectRestoreChannel1 (0f:414d) reads are the music engine's own, so they are answered here
--     (channel_1_restore_snapshot); love/game/channel1_restore.lua has the rule.

local MusicProgram = require("love.assets.music_program")
local MusicPlayer = require("love.game.music_player")
local MusicState = require("love.game.music_state")
local MusicVoice = {}
MusicVoice.__index = MusicVoice

-- Where the sequencer's observed registers go: the synth's channel, and that channel's register counted from NRx0.
local TARGETS = {
    { "square", 2 }, { "square", 3 }, { "square", 4 }, { "square", 5 }, -- NR11 to NR14
    { "square2", 2 }, { "square2", 3 }, { "square2", 4 }, { "square2", 5 }, -- NR21 to NR24
    { "wave", 1 }, { "wave", 3 }, { "wave", 4 }, { "wave", 5 }, -- NR30, NR32, NR33, NR34
}
local WAVE_RAM_BASE = MusicState.OBSERVED_REGISTERS[14].address

local function failure(message)
    return nil, message
end

local function whole(value)
    return type(value) == "number" and value == math.floor(value)
end

-- `synth` is the one sound chip, a DmgSynth, which sound effects write to as well.
function MusicVoice.new(rom, request_id, synth)
    if type(rom) ~= "string" or #rom == 0 then
        return failure("music playback needs the FFA ROM bytes to decode requests")
    end
    if not whole(request_id) or request_id < MusicProgram.REQUEST_FIRST_ID
        or request_id > MusicProgram.REQUEST_COUNT then
        return failure(string.format("music request $%s is outside the source's $%02x..$%02x range",
            tostring(request_id), MusicProgram.REQUEST_FIRST_ID, MusicProgram.REQUEST_COUNT))
    end
    local program, program_error = MusicProgram.decode_request(rom, request_id)
    if program == nil then
        return failure(program_error)
    end
    local player, player_error = MusicPlayer.new(program, { rom = rom })
    if player == nil then
        return failure(player_error)
    end
    -- The pitch an effect gives channel 1 back at stays in memory from song to song, and the only thing ever written there is a
    -- rest's $07ff (0f:4525), above hearing. Only before the first rest of all would it be 0, a hum.
    player.state:set_raw(MusicState.SOUND_RESTORE_PITCH_CHANNEL_1, 0xFF)
    player.state:set_raw(MusicState.SOUND_RESTORE_PITCH_CHANNEL_1 + 1, 0x07)
    -- musicSongPlay (0f:40a7) writes no register: a new song leaves the chip as it is until its first note.
    player.state:clear_writes()
    return setmetatable({
        request_id = request_id,
        player = player,
        synth = synth,
        frames = 0,
        finished = false,
        register_writes = 0,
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

-- The chip's channel 1, NR10 to NR14.
function MusicVoice:channel_1_registers() return { unpack(self.synth.square.nr) } end

-- The pan soundEffectRestoreChannel1 leaves in NR51 (0f:416d), which the pan opcodes read back.
function MusicVoice:restore_pan(value) self.player.state:write_register(MusicState.NR51_PAN, value) end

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
    self.player.state:clear_writes()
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
        local index, value = math.floor(writes[position] / 0x100), writes[position] % 0x100
        local target, address = TARGETS[index], MusicState.OBSERVED_REGISTERS[index].address
        local written, problem = true, nil
        if target then written, problem = self.synth[target[1]]:write_register(target[2], value)
        elseif address >= WAVE_RAM_BASE and address <= WAVE_RAM_BASE + 15 then
            written, problem = self.synth.wave:write_wave_ram(address - WAVE_RAM_BASE, value)
        end
        if not written then error(string.format("music request $%02x cannot write r%04x: %s", self.request_id, address, problem), 0) end
        self.register_writes = self.register_writes + 1
    end
end

return MusicVoice
