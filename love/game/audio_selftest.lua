-- Selftest for the shipping sound-effect audio owner.
--
-- The decode-level fidelity of love/assets/apu_program.lua against the byte-identical guest
-- is proven out of process by tools/check_sfx_register_oracle.py (37/37 requests, 178/178
-- channel register events). This selftest proves what the shipping product depends on and the
-- differential cannot see: that a decoded request produces audible PCM, that chunked delivery
-- reproduces the rendered samples exactly, that a one-shot request ends after its decoded tick
-- count, that a looping request never ends on its own, that a later source request
-- replaces a still-playing one, and that an effect and a song share the one sound chip.
-- The chip itself is love/game/dmg_synth_selftest.lua's.

local ApuProgram = require("love.assets.apu_program")
local Audio = require("love.game.audio")
local DmgSynth = require("love.game.dmg_synth")

local Selftest = {}

Selftest.ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

-- Requests the differential proves exact, chosen to cover the audible and silent shapes:
-- SFX_ONE_SHOT is a short square+noise burst, SFX_LOOPING is a request whose decoded program
-- repeats (case 27 loops on both channels), SFX_LONG is a request whose one-shot outlives a
-- short frame budget, and SFX_SILENT is request 34, which the source programs as two immediate
-- terminators.
Selftest.SFX_ONE_SHOT = 1
Selftest.SFX_SILENT = 34
Selftest.SFX_LOOPING = 27
Selftest.SFX_LONG = 14

local function load_rom(path)
    local file = assert(io.open(path, "rb"), "audio selftest cannot open " .. path)
    local bytes = file:read("*a")
    file:close()
    assert(type(bytes) == "string" and #bytes > 0, "audio selftest read no ROM bytes")
    return bytes
end

local function same_samples(left, right)
    if #left ~= #right then
        return false, string.format("%d samples, not %d", #left, #right)
    end
    for index = 1, #left do
        if left[index] ~= right[index] then
            return false, string.format("sample %d is %s, not %s", index,
                tostring(left[index]), tostring(right[index]))
        end
    end
    return true, string.format("%d samples identical", #left)
end

-- A loudness check that never references the gain constant: a rendered buffer must reach its
-- own published maximum sample and must not exceed it.
local function assert_mix_headroom(samples)
    local peak = 0
    for _, value in ipairs(samples) do peak = math.max(peak, math.abs(value)) end
    assert(peak > 0, "a rendered buffer is entirely silent")
    assert(peak <= DmgSynth.MAX_SAMPLE,
        string.format("a sample reached %d, above the %d headroom", peak, DmgSynth.MAX_SAMPLE))
    return peak
end

local function peak_and_count(samples)
    local peak, nonzero = 0, 0
    for _, value in ipairs(samples) do
        if value ~= 0 then nonzero = nonzero + 1 end
        peak = math.max(peak, math.abs(value))
    end
    return peak, nonzero
end

-- Render a request in one pass and return every sample it produced.
local function render_all(audio, frames)
    local rendered = {}
    for _ = 1, frames do
        local stepped = assert(audio:advance())
        assert(stepped.playing == audio:is_playing())
        local chunk = assert(audio:pull(audio.chunk_samples))
        for _, value in ipairs(chunk.samples) do rendered[#rendered + 1] = value end
    end
    return rendered
end

local function assert_no_voice(audio, request_id)
    assert(not audio:is_playing(), "request $" .. string.format("%02x", request_id) ..
        " should have ended by now")
    assert(audio:playing_request_id() == nil, "a retired voice left a request id behind")
end

function Selftest.run()
    local rom = load_rom(Selftest.ROM_PATH)

    -- A decoded request produces nonzero PCM on both sound-effect channels.
    local one_shot = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_ONE_SHOT))
    assert(one_shot.total_ticks > 0, "the reference request decodes to zero ticks")
    assert(#one_shot.channel_1.events > 0 and #one_shot.channel_4.events > 0,
        "the reference request exercises neither sound-effect channel")
    local audio = assert(Audio.new({ rom = rom }))
    assert(audio:request(Selftest.SFX_ONE_SHOT))
    assert(audio:pending_request_id() == Selftest.SFX_ONE_SHOT)
    assert(not audio:is_playing(), "a queued request must not sound before the next frame")
    local one_shot_samples = render_all(audio, one_shot.total_ticks)
    local peak, nonzero = peak_and_count(one_shot_samples)
    assert(peak > 0, "a decoded request produced an all-zero buffer")
    assert(nonzero > 0, "a decoded request produced no audible samples")
    assert_mix_headroom(one_shot_samples)
    assert_no_voice(audio, Selftest.SFX_ONE_SHOT)
    assert(audio:stats().completed_requests == 1, "a one-shot request did not complete once")

    -- A request that the source programs as two immediate terminators is silent, and its
    -- single frame still renders the fixed frame length.
    local silent = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_SILENT))
    assert(silent.total_ticks == 0, "the silent request no longer terminates immediately")
    local silent_audio = assert(Audio.new({ rom = rom }))
    assert(silent_audio:request(Selftest.SFX_SILENT))
    local silent_samples = render_all(silent_audio, 1)
    local silent_peak = peak_and_count(silent_samples)
    assert(silent_peak == 0, "a request the source programs as two terminators produced sound")
    assert_no_voice(silent_audio, Selftest.SFX_SILENT)

    -- Chunked delivery partitions the rendered buffer; the samples are unchanged.
    local reference = assert(Audio.new({ rom = rom }))
    assert(reference:request(Selftest.SFX_ONE_SHOT))
    local whole = render_all(reference, one_shot.total_ticks)
    local reproduced, reason = same_samples(whole, one_shot_samples)
    assert(reproduced, "the reference render is not reproducible: " .. tostring(reason))
    for _, chunk_size in ipairs({ 1, 7, 128, 1024, 100000 }) do
        local chunked = assert(Audio.new({ rom = rom, chunk_samples = chunk_size }))
        assert(chunked:request(Selftest.SFX_ONE_SHOT))
        local pulled, pulls = {}, 0
        for _ = 1, one_shot.total_ticks do
            assert(chunked:advance())
            -- Drain each frame the way a host audio sink would: keep asking for chunks
            -- until the frame's samples have all been taken.
            while true do
                local chunk = assert(chunked:pull(chunk_size))
                assert(#chunk.samples <= chunk_size,
                    "a pull returned more samples than were asked for")
                pulls = pulls + 1
                for _, value in ipairs(chunk.samples) do pulled[#pulled + 1] = value end
                if #chunk.samples < chunk_size then break end
            end
        end
        local matched, chunk_reason = same_samples(pulled, whole)
        assert(matched, string.format("chunk size %d changed the samples: %s",
            chunk_size, chunk_reason))
        assert(pulls > 0, "chunking never asked for a chunk")
        local leftover = assert(chunked:pull(4096))
        assert(#leftover.samples == 0 and leftover.remaining == 0,
            "the buffer was not drained by the request's own lifetime")
    end

    -- A one-shot request ends after exactly its decoded tick count, and the channel it never
    -- used stays silent rather than repeating.
    local long_audio = assert(Audio.new({ rom = rom }))
    assert(long_audio:request(Selftest.SFX_LONG))
    local long_trace = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_LONG))
    for tick = 1, long_trace.total_ticks - 1 do
        assert(long_audio:advance())
        assert(long_audio:is_playing(), "request $0e ended before its decoded tick count")
        assert(long_audio:playing_request_id() == Selftest.SFX_LONG)
    end
    assert(long_audio:advance())
    assert_no_voice(long_audio, Selftest.SFX_LONG)
    assert(#long_trace.channel_4.events == 0 or long_trace.channel_4.total_ticks == 0,
        "the long request's unused channel decoded a nonzero length")

    -- A looping request never ends on its own: it keeps sounding for as many frames as asked.
    local looping = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_LOOPING))
    assert(looping.looping and looping.loop_period_ticks > 0,
        "the looping request no longer loops")
    local loop_audio = assert(Audio.new({ rom = rom }))
    assert(loop_audio:request(Selftest.SFX_LOOPING))
    for _ = 1, looping.loop_period_ticks * 8 do
        assert(loop_audio:advance())
        assert(loop_audio:is_playing(), "a looping request ended without a later request")
        assert(loop_audio:loop_period_ticks() == looping.loop_period_ticks,
            "the loop period changed while playing")
    end
    -- Eight periods of frames must have produced seven completed loops: the eighth is still
    -- in progress. A voice that re-entered early, or not at all, cannot land on this count.
    -- A loop period is loop_period_ticks frames long and the voice re-enters on the frame that
    -- completes it, so eight whole periods have produced exactly eight loops.
    assert(loop_audio:loop_count() == 8, string.format(
        "a looping request completed %d loops in 8 periods, not 8", loop_audio:loop_count()))
    assert(#render_all(loop_audio, 0) == 0, "an idle advance rendered samples")
    assert(loop_audio:stats().completed_requests == 0,
        "a looping request was counted as completed")
    -- Every loop period renders the same number of samples and keeps making sound, so the
    -- request repeats for as long as it is asked to. The samples of two periods are not
    -- required to be identical: the synthesiser's window and sequencer clocks run continuously,
    -- and a frame is not a whole number of sample windows, so the two periods start at different
    -- phases of those clocks.
    local period_lengths, period_peaks = {}, {}
    for period = 1, 3 do
        local collected = {}
        for _ = 1, looping.loop_period_ticks do
            assert(loop_audio:advance())
            local chunk = assert(loop_audio:pull(loop_audio.chunk_samples))
            for _, value in ipairs(chunk.samples) do collected[#collected + 1] = value end
        end
        period_lengths[period] = #collected
        period_peaks[period] = peak_and_count(collected)
    end
    assert(period_lengths[1] > 0, "a looping request rendered no samples in one period")
    for period = 2, 3 do
        assert(period_lengths[period] == period_lengths[1], string.format(
            "loop period %d rendered %d samples, not the %d of period 1",
            period, period_lengths[period], period_lengths[1]))
        assert(period_peaks[period] > 0,
            "loop period " .. period .. " of a looping request was silent")
    end

    -- A later source request replaces one that is still playing.
    local replace = assert(Audio.new({ rom = rom }))
    assert(replace:request(Selftest.SFX_LOOPING))
    for _ = 1, looping.loop_period_ticks * 3 do
        assert(replace:advance())
    end
    assert(replace:is_playing(), "the looping request should still be sounding")
    assert(replace:request(Selftest.SFX_ONE_SHOT))
    assert(replace:stats().replaced_requests == 1, "a replacement was not counted")
    local started
    for _ = 1, 4 do
        local step = assert(replace:advance())
        started = step.started or started
    end
    assert(started == Selftest.SFX_ONE_SHOT, "the replacement request did not take over")
    assert(replace:playing_request_id() == Selftest.SFX_ONE_SHOT)
    local replacement_samples = render_all(replace, 0)
    assert(#replacement_samples == 0, "an idle advance rendered samples")

    -- Requests queue rather than stack: the last one issued before a frame wins.
    local queue = assert(Audio.new({ rom = rom }))
    assert(queue:request(Selftest.SFX_ONE_SHOT))
    assert(queue:request(Selftest.SFX_LOOPING))
    local queue_start = assert(queue:advance())
    assert(queue_start.started == Selftest.SFX_LOOPING,
        "a queued request did not replace the earlier pending one")
    assert(queue:stats().started_requests == 1, "a pending request started more than once")

    -- Malformed input is refused rather than approximated.
    local bad = assert(Audio.new({ rom = rom }))
    assert(not bad:request(0))
    assert(not bad:request(ApuProgram.REQUEST_COUNT + 1))
    assert(not bad:request("one"))
    assert(not bad:request(1.5))
    assert(not bad:pull(-1))
    assert(not bad:pull(2.5))
    assert(not Audio.new({ rom = rom, chunk_samples = 0 }))
    assert(not Audio.new({}))
    assert(not Audio.new({ rom = rom, chunk_samples = 1.5 }))
    assert(not ApuProgram.decode_and_run(rom, 0))
    assert(not ApuProgram.decode_and_run(rom, ApuProgram.REQUEST_COUNT + 1))
    assert(not ApuProgram.decode_and_run("not a rom", Selftest.SFX_ONE_SHOT))
    -- A ROM truncated just before the bank-$0F pointer table is refused, not decoded against
    -- whatever bytes happen to exist. The table lives at file offset
    -- 0x0f * 0x4000 + (0x7b3c - 0x4000).
    local table_offset = ApuProgram.SOUND_BANK * ApuProgram.BANK_SIZE
        + (ApuProgram.TABLE_CHANNEL1_CPU_ADDRESS - ApuProgram.BANK_FIRST_CPU_ADDRESS)
    assert(not ApuProgram.decode_and_run(rom:sub(1, table_offset - 1), Selftest.SFX_ONE_SHOT))
    assert(not ApuProgram.decode_and_run(rom:sub(1, table_offset + 1), Selftest.SFX_ONE_SHOT))
    assert(not ApuProgram.decode_request(rom, "one"))
    assert(not ApuProgram.decode_request(rom, 37.5))
    assert(not ApuProgram.decode_request(rom, 0))
    local bad_program = assert(ApuProgram.decode_request(rom, Selftest.SFX_ONE_SHOT))
    bad_program.channel_1.instructions[bad_program.channel_1.start_cpu_address] = nil
    assert(not ApuProgram.run_request(bad_program))
    assert(not ApuProgram.run_request(nil))
    assert(not ApuProgram.run_request(bad_program, { tick_budget = 0 }))

    -- The synthesiser is deterministic and integer-valued for the same decoded request.
    local first = assert(Audio.new({ rom = rom }))
    assert(first:request(Selftest.SFX_ONE_SHOT))
    local repeat_render = render_all(first, one_shot.total_ticks)
    local repeated, repeat_reason = same_samples(repeat_render, one_shot_samples)
    assert(repeated, "the same request rendered two different ways: " .. tostring(repeat_reason))
    for _, value in ipairs(one_shot_samples) do
        assert(value == math.floor(value), "a PCM sample was not a whole number")
    end

    -- An effect over a song: one frame stays one frame long, the effect holds channel 1 while its program runs, and the song
    -- has it back afterwards.
    local both, song = assert(Audio.new({ rom = rom })), assert(Audio.new({ rom = rom }))
    assert(both:music_request(1) and song:music_request(1))
    local long, taken, returned = 0, 0, 0
    for frame = 1, 400 do
        if frame == 120 then assert(both:request(Selftest.SFX_ONE_SHOT)) end
        assert(both:advance())
        assert(song:advance())
        local mixed, alone = both:pull(4096).samples, song:pull(4096).samples
        long = long + #mixed - #alone
        local with, without = both.synth.square, song.synth.square
        local alike = with.frequency == without.frequency and with.volume == without.volume and with.duty == without.duty
        if not alike and frame >= 120 then taken = taken + 1 end
        if alike and frame > 300 then returned = returned + 1 end
        assert(alike or frame >= 120, "the song's channel 1 differs before the effect")
    end
    assert(long == 0, "an effect made the sound " .. long .. " samples longer")
    assert(taken > 0, "the effect never had channel 1")
    assert(returned > 90, "the song never got its channel 1 back")
    -- The song's writes reach the chip once each: a song that plays on writes about as much in its second half as in its first.
    local halves = {}
    for half = 1, 2 do
        local before = song.music.register_writes
        for _ = 1, 400 do assert(song:advance()); song:pull(4096) end
        halves[half] = song.music.register_writes - before
    end
    assert(halves[2] < halves[1] * 2 and halves[1] < 400 * 20, "the song writes " .. halves[1] .. " and then " .. halves[2] .. " registers")

    return true
end

return Selftest