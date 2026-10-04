-- Selftest for the channel-1 register restore: soundEffectRestoreChannel1 (0f:414d).
--
-- What is proven here and where it comes from:
--
--   * The routine's own facts -- which registers it writes, which WRAM bytes it reads and how it
--     merges the pan byte -- are checked against the addresses the disassembly names, and the pan
--     merge is measured bit by bit rather than against a stored expected value.
--   * That the music voice publishes those five WRAM bytes is checked against the registers the
--     music engine itself wrote: $00:c124 is the byte musicChannel1SetDutyCycle (0f:463c) carried
--     to NR11, $00:c1c9/$00:c1ca are the bytes the channel-1 rest note (0f:4529, 0f:4530) carried
--     to NR13/NR14, and $00:c12a is the byte musicOpCodeSetChannel1StereoPan (0f:4660) ORed into
--     NR51. rNR11 is written in exactly two places in the whole ROM (0f:4153 and 0f:4646), so the
--     duty byte and NR11 must agree whenever only the music is sounding. $00:c128 is written by
--     nothing after musicInitChannels copies musicChannelInitData, so the volume byte must not
--     move while a song plays.
--   * That a sound effect ending while music plays writes those bytes back into channel 1 -- once,
--     on the frame the channel-1 program consumed its terminator, and not a frame earlier or
--     later -- is checked against the decoded restore frame. tools/check_sfx_register_oracle.py
--     proves that same frame against the guest for all 36 requests whose channel-1 program
--     terminates; this selftest proves the shipping playback owner acts on it.
--   * That a sound effect ending with no music playing restores nothing is checked by the same
--     frame walk, because the WRAM the routine reads belongs to the music engine.

local ApuProgram = require("love.assets.apu_program")
local Audio = require("love.game.audio")
local Channel1Restore = require("love.game.channel1_restore")

local Selftest = {}

Selftest.ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

-- Song 1 of musicSongChannelPointers (0f:4a12). Its channel 1 sets a duty, a pan and a rest
-- pitch inside its opening tempo window, which is what makes the snapshot comparisons below
-- non-vacuous.
Selftest.SONG = 1
-- Long enough to watch the published volume byte hold still for a whole stretch of the song, which
-- is the property $00:c128 has.
Selftest.MUSIC_FRAMES = 300
-- Long enough for song 1's channel 1 to have written its duty, pan and rest pitch, which it does
-- inside its opening tempo window. Every restore walk below wants the music's shadow bytes filled
-- in, not a song measured end to end.
Selftest.RESTORE_WARMUP = 16

-- Request $03 of soundEffectDataChannel1: its channel-1 program is an immediate terminator, so the
-- restore is on the voice's first frame and the voice then lives on for the channel-4 program's
-- length. Request $01's channel 1 runs to its terminator on the last frame of the voice, so the
-- restore lands on the frame after it. Request $17's channel 1 terminates immediately while its
-- channel 4 loops, so the restore must happen exactly once across many loop periods. Request $1b
-- loops on channel 1 and never reaches a terminator, so it must never restore at all.
Selftest.SFX_EARLY_TERMINATOR = 3
Selftest.SFX_LATE_TERMINATOR = 1
Selftest.SFX_CHANNEL1_TERMINATES_LOOPING = 23
Selftest.SFX_CHANNEL1_LOOPS = 27

local function load_rom(path)
    local file = assert(io.open(path, "rb"), "channel-1 restore selftest cannot open " .. path)
    local bytes = file:read("*a")
    file:close()
    assert(type(bytes) == "string" and #bytes > 0, "channel-1 restore selftest read no ROM bytes")
    return bytes
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

-- Eight-bit band, for measuring what the routine's mask keeps. It is written here rather than read
-- from love/game/channel1_restore.lua so a mask that drifts cannot agree with itself.
local function band(value, mask)
    local result, bit, remaining, remaining_mask = 0, 1, value, mask
    for _ = 0, 7 do
        if remaining % 2 == 1 and remaining_mask % 2 == 1 then result = result + bit end
        remaining = math.floor(remaining / 2)
        remaining_mask = math.floor(remaining_mask / 2)
        bit = bit * 2
    end
    return result
end

local function registers_equal(left, right)
    if #left ~= #right then
        return false, string.format("%d registers, not %d", #left, #right)
    end
    for index = 1, #left do
        if left[index] ~= right[index] then
            return false, string.format("register %d is %s, not %s", index,
                tostring(left[index]), tostring(right[index]))
        end
    end
    return true, string.format("%d registers identical", #left)
end

-- Run one request with a song playing and report every frame the sound-effect voice is alive for, so
-- the restore's frame can be located rather than assumed. `music_frames` is how long the music is
-- given to write its shadow bytes before the sound effect is fired; the frames that follow are
-- numbered from the voice's own first frame, which is the frame soundEffectPlay's counters are
-- waiting in.
local function play_with_music(rom, song, request_id, music_frames, extra_frames)
    local audio = assert(Audio.new({ rom = rom }))
    assert(audio:music_request(song))
    for _ = 1, music_frames do
        assert(audio:advance())
    end
    assert(audio.music ~= nil, "the music voice did not start")
    assert(audio:request(request_id))
    local frames = {}
    for voice_frame = 0, extra_frames do
        local before = { unpack(audio.synth.square.nr) }
        local step = assert(audio:advance())
        frames[#frames + 1] = {
            voice_frame = voice_frame,
            before = before,
            after = { unpack(audio.synth.square.nr) },
            restored = step.restored_channel_1,
            music_registers = audio.music and audio.music:channel_1_registers() or nil,
            snapshot = audio.music and audio.music:channel_1_restore_snapshot() or nil,
        }
    end
    return audio, frames
end

local function frames_that_restored(frames)
    local restored = {}
    for _, frame in ipairs(frames) do
        if frame.restored then restored[#restored + 1] = frame end
    end
    return restored
end

-- The five WRAM bytes soundEffectRestoreChannel1 reads, checked against the 0f: addresses the
-- disassembly gives each read. The routine reads five WRAM bytes, not three: $00:c124 and $00:c128
-- are the duty and volume, $00:c1c9 and $00:c1ca are the two halves of the restore pitch, and
-- $00:c12a is the pan byte.
local function assert_routine_facts()
    local expected_registers = { 0xFF10, 0xFF11, 0xFF12, 0xFF13, 0xFF14 }
    assert(#Channel1Restore.REGISTER_ADDRESSES == #expected_registers,
        "the restore writes " .. #Channel1Restore.REGISTER_ADDRESSES .. " registers, not 5")
    for index, address in ipairs(expected_registers) do
        assert(Channel1Restore.REGISTER_ADDRESSES[index] == address, string.format(
            "the restore's register %d is $%04x, not r%04x", index,
            Channel1Restore.REGISTER_ADDRESSES[index], address))
    end
    assert(Channel1Restore.SWEEP_VALUE == 0x00,
        "the restore's NR10 write is $" .. string.format("%02x", Channel1Restore.SWEEP_VALUE)
        .. ", not $00; 0f:414e zeroes the sweep register")
    assert(Channel1Restore.PAN_REGISTER == 0xFF25,
        string.format("the restore merges $%04x, not rNR51 at $ff25", Channel1Restore.PAN_REGISTER))
    assert(Channel1Restore.PAN_CHANNEL_1_CLEAR_MASK == 0xEE, string.format(
        "the restore's NR51 mask is $%02x, not $ee (0f:416a)", Channel1Restore.PAN_CHANNEL_1_CLEAR_MASK))
    local expected_sources = {
        { name = "wMusicNR11DutyCycleChannel1", cpu_address = 0xC124, address = 0xFF11 },
        { name = "wMusicNR12DefaultVolumeChannel1", cpu_address = 0xC128, address = 0xFF12 },
        { name = "wSoundsMusicRestorePitchChannel1", cpu_address = 0xC1C9, address = 0xFF13 },
        { name = "wSoundsMusicRestorePitchChannel1.high", cpu_address = 0xC1CA, address = 0xFF14 },
        { name = "wMusicStereoPanChannel1", cpu_address = 0xC12A, address = 0xFF25 },
    }
    assert(#Channel1Restore.WRAM_SOURCES == #expected_sources, string.format(
        "the restore reads %d WRAM bytes, not %d", #Channel1Restore.WRAM_SOURCES, #expected_sources))
    for index, source in ipairs(expected_sources) do
        local published = Channel1Restore.WRAM_SOURCES[index]
        assert(published.name == source.name and published.cpu_address == source.cpu_address
            and published.address == source.address, string.format(
            "WRAM source %d is %s at $%04x, not %s at $%04x", index, published.name,
            published.cpu_address, source.name, source.cpu_address))
    end
end

-- The pan merge, measured bit by bit. 0f:416a clears bits 0 and 4 -- the sound effect's own
-- channel-1 pan bits -- and 0f:416c ORs the whole of the music's pan byte in, unmasked.
local function assert_pan_merge()
    local base = { duty = 0x00, volume = 0x00, pitch_low = 0x00, pitch_high = 0x00, stereo_pan = 0x00 }
    for position = 0, 7 do
        local bit = 2 ^ position
        local snapshot = {}
        for field, value in pairs(base) do snapshot[field] = value end
        snapshot.nr51 = bit
        snapshot.stereo_pan = 0x00
        local cleared = assert(Channel1Restore.apply(snapshot))
        local kept = cleared.stereo_pan ~= 0
        local expected_kept = position ~= 0 and position ~= 4
        assert(kept == expected_kept, string.format(
            "rNR51 bit %d survives the restore's mask as %s, not %s (0f:416a clears bits 0 and 4)",
            position, tostring(kept), tostring(expected_kept)))
    end
    -- The music's pan byte is ORed whole: a masked merge would drop the high bits it selects.
    for pan = 0, 0xFF do
        local snapshot = {}
        for field, value in pairs(base) do snapshot[field] = value end
        snapshot.nr51 = 0x00
        snapshot.stereo_pan = pan
        local merged = assert(Channel1Restore.apply(snapshot))
        assert(merged.stereo_pan == pan, string.format(
            "a pan byte of $%02x merged to $%02x, not the byte itself (0f:416c ORs it whole)", pan,
            merged.stereo_pan))
    end
    -- The restore writes the sweep register to zero and the other four to the snapshot, in order.
    local snapshot = {
        duty = 0x11, volume = 0x22, pitch_low = 0x33, pitch_high = 0x44, stereo_pan = 0x00, nr51 = 0x00,
    }
    local restore = assert(Channel1Restore.apply(snapshot))
    local expected = { 0x00, 0x11, 0x22, 0x33, 0x44 }
    local matched, reason = registers_equal(restore.registers, expected)
    assert(matched, "the restore wrote " .. reason)
    -- A snapshot the music engine has not filled in is refused, not filled with a default.
    for _, field in ipairs(Channel1Restore.SNAPSHOT_FIELDS) do
        local incomplete = {}
        for key, value in pairs(snapshot) do incomplete[key] = value end
        incomplete[field] = nil
        assert(not Channel1Restore.apply(incomplete), "a snapshot with no " .. field
            .. " was accepted")
    end
    assert(not Channel1Restore.apply(nil))
    assert(not Channel1Restore.apply("music"))
    local out_of_range = {}
    for key, value in pairs(snapshot) do out_of_range[key] = value end
    out_of_range.duty = 0x100
    assert(not Channel1Restore.apply(out_of_range), "a snapshot byte of $100 was accepted")
end

-- The music voice publishes the five WRAM bytes, each cross-checked against the register the music
-- engine itself wrote. Returns the counts of each byte that moved, so the caller can insist the
-- comparisons were not vacuous.
local function assert_music_publishes(rom)
    local audio = assert(Audio.new({ rom = rom }))
    assert(audio:music_request(Selftest.SONG))
    local previous, moved = nil, { duty = 0, volume = 0, pitch = 0, stereo_pan = 0 }
    for _ = 1, Selftest.MUSIC_FRAMES do
        assert(audio:advance())
        assert(audio.music ~= nil, "the music voice stopped before the song was measured")
        local snapshot = audio.music:channel_1_restore_snapshot()
        for _, field in ipairs(Channel1Restore.SNAPSHOT_FIELDS) do
            assert(is_byte(snapshot[field]), string.format("the published %s is %s, not a byte", field,
                tostring(snapshot[field])))
        end
        -- $00:c124 is what musicChannel1SetDutyCycle (0f:463c) stored and 0f:4646 wrote to NR11,
        -- and rNR11 has no other writer in the ROM, so the two must agree.
        local nr11 = audio.music:channel_1_registers()[2]
        assert(snapshot.duty == nr11, string.format(
            "the published duty byte is $%02x but the music engine's NR11 is $%02x", snapshot.duty,
            nr11))
        if previous ~= nil then
            if snapshot.duty ~= previous.duty then moved.duty = moved.duty + 1 end
            if snapshot.volume ~= previous.volume then moved.volume = moved.volume + 1 end
            if snapshot.stereo_pan ~= previous.stereo_pan then
                moved.stereo_pan = moved.stereo_pan + 1
                -- 0f:4660 ORs the same table byte the pan opcode stored into NR51, so on the
                -- frame the pan byte moves, NR51's channel-1 bits are that byte. The sound
                -- effect's own `or A, $11` cannot be involved: no sound effect is sounding, and
                -- 0f:465e clears those two bits before it writes.
                local nr51 = audio.music:register(Channel1Restore.PAN_REGISTER)
                assert(band(nr51, 0x11) == snapshot.stereo_pan, string.format(
                    "the published pan byte moved to $%02x but NR51's channel-1 bits are $%02x",
                    snapshot.stereo_pan, band(nr51, 0x11)))
            end
            if snapshot.pitch_low ~= previous.pitch_low or snapshot.pitch_high ~= previous.pitch_high then
                moved.pitch = moved.pitch + 1
                -- 0f:4525..0f:4530 write NR13 and NR14 and then store both halves, so on the
                -- frame the restore pitch moves the music engine's own registers carry it.
                local registers = audio.music:channel_1_registers()
                assert(snapshot.pitch_low == registers[4] and snapshot.pitch_high == registers[5],
                    string.format("the restore pitch moved to $%02x%02x, not the NR13/NR14 the music"
                        .. " engine wrote ($%02x%02x)", snapshot.pitch_high, snapshot.pitch_low,
                        registers[5], registers[4]))
            end
        end
        previous = snapshot
    end
    -- wMusicNR12DefaultVolumeChannel1 is read at 0f:4155 and written nowhere in the ROM, so it can
    -- only hold what musicInitChannels copied out of musicChannelInitData.
    assert(moved.volume == 0, "the published volume byte moved " .. moved.volume
        .. " times; nothing in the ROM writes $00:c128 after the engine initialises")
    assert(moved.duty > 0, "the published duty byte never moved, so the duty check was vacuous")
    assert(moved.pitch > 0, "the restore pitch never moved, so its check was vacuous")
    assert(moved.stereo_pan > 0, "the published pan byte never moved, so the pan check was vacuous")
    return audio, previous, moved
end

-- A sound effect that ends while music plays hands channel 1 back to the music. The bytes written
-- are the ones the music voice published on that frame, the sweep register is silenced, and both
-- views of the one hardware channel receive them.
local function assert_restores_while_music_plays(rom)
    local trace = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_LATE_TERMINATOR))
    local restore_tick = ApuProgram.restore_tick(trace)
    assert(restore_tick ~= nil, "the reference request has no decoded restore frame")
    local audio, frames = play_with_music(rom, Selftest.SONG, Selftest.SFX_LATE_TERMINATOR,
        Selftest.RESTORE_WARMUP, restore_tick + 2)
    local restored = frames_that_restored(frames)
    assert(#restored == 1, "the sound effect restored channel 1 " .. #restored
        .. " times, not once")
    local frame = restored[1]
    assert(frame.snapshot ~= nil, "the restore ran with no music voice to read")
    local expected = {
        Channel1Restore.SWEEP_VALUE,
        frame.snapshot.duty,
        frame.snapshot.volume,
        frame.snapshot.pitch_low,
        frame.snapshot.pitch_high,
    }
    local matched, reason = registers_equal(frame.after, expected)
    assert(matched, "the restore wrote " .. reason)
    assert(frame.after[1] == 0x00, string.format(
        "the restore left NR10 at $%02x; 0f:414e silences the sweep rather than restoring it",
        frame.after[1]))
    local music_registers = assert(frame.music_registers)
    local music_matched, music_reason = registers_equal(music_registers, expected)
    assert(music_matched, "the music voice's channel 1 holds " .. music_reason
        .. "; the DMG has one channel 1 and the restore is one write to it")
    assert(audio:stats().channel_1_restores == 1, "the audio owner counted "
        .. audio:stats().channel_1_restores .. " restores, not 1")
end

-- With no music playing there is no WRAM for the routine to read, so nothing is written and the
-- sound effect's own channel-1 registers are left alone.
local function assert_no_restore_without_music(rom, request_id)
    local trace = assert(ApuProgram.decode_and_run(rom, request_id))
    local audio = assert(Audio.new({ rom = rom }))
    assert(audio:request(request_id))
    local restored = 0
    local last = nil
    for _ = 1, trace.playback_ticks + 4 do
        local step = assert(audio:advance())
        if step.restored_channel_1 then restored = restored + 1 end
        last = { unpack(audio.synth.square.nr) }
    end
    assert(restored == 0, string.format(
        "request $%02x restored channel 1 %d times with no music playing", request_id, restored))
    assert(audio:stats().channel_1_restores == 0,
        "the audio owner counted a restore with no music voice to read")
    assert(audio.music == nil, "the no-music walk started a music voice")
    -- The registers are still the sound effect program's own last play instruction, because
    -- nothing else wrote channel 1.
    local events = trace.channel_1.events
    if #events > 0 then
        local matched, reason = registers_equal(last, events[#events].registers)
        assert(matched, string.format("request $%02x left channel 1 holding %s", request_id, reason))
    end
end

-- The restore fires on the frame the channel-1 program consumed its terminator, exactly once. The
-- voice is walked from its first frame through the restore frame and two frames past it, so a
-- restore one frame early or one frame late cannot pass, and the registers written are compared
-- with the music voice's snapshot from that same frame. A channel 1 that loops never reaches a
-- terminator, so it is walked for three loop periods and must not restore at all.
local function assert_restore_frame(rom, request_id, music_frames)
    local trace = assert(ApuProgram.decode_and_run(rom, request_id))
    local restore_tick = ApuProgram.restore_tick(trace)
    local audio, frames = play_with_music(rom, Selftest.SONG, request_id, music_frames,
        restore_tick == nil and trace.loop_period_ticks * 3 or restore_tick + 2)
    local restored = frames_that_restored(frames)
    if restore_tick == nil then
        assert(#restored == 0, string.format(
            "request $%02x has no channel-1 terminator yet restored channel 1 %d times over three"
                .. " loop periods", request_id, #restored))
        assert(audio:stats().channel_1_restores == 0, string.format(
            "request $%02x restored channel 1 with a looping channel-1 program", request_id))
        return 0
    end
    assert(#restored == 1, string.format("request $%02x restored channel 1 %d times, not once",
        request_id, #restored))
    assert(restored[1].voice_frame == restore_tick, string.format(
        "request $%02x restored channel 1 on voice frame %d, not the decoded terminator frame %d",
        request_id, restored[1].voice_frame, restore_tick))
    -- The terminator cannot be consumed before the instruction before it has finished counting, so
    -- the restore frame is strictly after the last channel-1 register write.
    local events = trace.channel_1.events
    if #events > 0 then
        assert(restore_tick > events[#events].start_tick, string.format(
            "request $%02x consumed its terminator on frame %d, at or before its last register write"
                .. " on frame %d", request_id, restore_tick, events[#events].start_tick))
    end
    local expected = {
        Channel1Restore.SWEEP_VALUE,
        restored[1].snapshot.duty,
        restored[1].snapshot.volume,
        restored[1].snapshot.pitch_low,
        restored[1].snapshot.pitch_high,
    }
    local matched, reason = registers_equal(restored[1].after, expected)
    assert(matched, string.format("request $%02x's restore wrote %s", request_id, reason))
    return 1
end

-- Every source request, walked at its own restore frame.
local function assert_every_request(rom)
    local walked, restored = 0, 0
    for request_id = ApuProgram.REQUEST_FIRST_ID, ApuProgram.REQUEST_COUNT do
        restored = restored + assert_restore_frame(rom, request_id, Selftest.RESTORE_WARMUP)
        walked = walked + 1
    end
    assert(walked == ApuProgram.REQUEST_COUNT, string.format(
        "the restore walk covered %d of %d requests", walked, ApuProgram.REQUEST_COUNT))
    return walked, restored
end

function Selftest.run()
    local rom = load_rom(Selftest.ROM_PATH)

    assert_routine_facts()
    assert_pan_merge()

    local music_audio, snapshot, moved = assert_music_publishes(rom)
    assert(music_audio.music ~= nil, "the measured song stopped before the sound effects ran")
    assert(is_byte(snapshot.duty) and is_byte(snapshot.volume), "the published snapshot is not bytes")
    -- The snapshot is read live, so it is still what the voice holds after the song has run.
    local live = music_audio.music:channel_1_restore_snapshot()
    assert(live.duty == snapshot.duty and live.volume == snapshot.volume
        and live.pitch_low == snapshot.pitch_low and live.pitch_high == snapshot.pitch_high
        and live.stereo_pan == snapshot.stereo_pan and live.nr51 == snapshot.nr51,
        "two reads of the published snapshot disagree")

    assert_restores_while_music_plays(rom)
    assert_no_restore_without_music(rom, Selftest.SFX_EARLY_TERMINATOR)
    assert_no_restore_without_music(rom, Selftest.SFX_LATE_TERMINATOR)

    -- Two shapes of the same rule: a channel 1 that terminates on the voice's first frame, and one
    -- that terminates on the frame after the voice's last register write.
    for _, request_id in ipairs({ Selftest.SFX_EARLY_TERMINATOR, Selftest.SFX_LATE_TERMINATOR }) do
        local trace = assert(ApuProgram.decode_and_run(rom, request_id))
        assert(assert_restore_frame(rom, request_id, Selftest.RESTORE_WARMUP) == 1,
            string.format("request $%02x did not restore channel 1", request_id))
        local restore_tick = ApuProgram.restore_tick(trace)
        assert(restore_tick ~= nil, string.format("request $%02x has no decoded restore frame",
            request_id))
    end
    -- A channel 1 that terminates immediately while the voice loops restores once, not once per
    -- loop period; a channel 1 that loops itself never restores.
    local looping = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_CHANNEL1_TERMINATES_LOOPING))
    assert(looping.looping, "the looping reference request no longer loops")
    local loop_audio, loop_frames = play_with_music(rom, Selftest.SONG,
        Selftest.SFX_CHANNEL1_TERMINATES_LOOPING, Selftest.RESTORE_WARMUP,
        looping.loop_period_ticks * 3)
    assert(#frames_that_restored(loop_frames) == 1, "a looping request restored channel 1 "
        .. #frames_that_restored(loop_frames) .. " times over three loop periods, not once")
    assert(loop_audio:stats().channel_1_restores == 1, "the looping request's restore count is "
        .. loop_audio:stats().channel_1_restores .. ", not 1")
    assert(assert_restore_frame(rom, Selftest.SFX_CHANNEL1_LOOPS, Selftest.RESTORE_WARMUP) == 0,
        "a channel 1 that loops restored channel 1")

    local walked, restored = assert_every_request(rom)
    assert(restored > 0 and walked == ApuProgram.REQUEST_COUNT, string.format(
        "the walk restored %d of %d requests", restored, walked))

    -- A song number of zero is silence (musicSongInit, 0f:40a0), and silence owns no channel-1
    -- WRAM to restore from either.
    local silenced = assert(Audio.new({ rom = rom }))
    assert(silenced:music_request(0))
    assert(silenced:request(Selftest.SFX_LATE_TERMINATOR))
    local silenced_restores = 0
    for _ = 1, 64 do
        local step = assert(silenced:advance())
        if step.restored_channel_1 then silenced_restores = silenced_restores + 1 end
    end
    assert(silenced_restores == 0, "a sound effect restored channel 1 " .. silenced_restores
        .. " times with music silenced")
    assert(silenced:stats().channel_1_restores == 0, "a silenced music owner counted a restore")

    return true
end

return Selftest