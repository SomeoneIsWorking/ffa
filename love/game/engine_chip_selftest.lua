-- The engine's chip against the Lua one: songs and effects, every sample of theirs. Only an engine that has the chip can say.
local Audio = require("love.game.audio")
local DmgSynth = require("love.game.dmg_synth")
local EngineChip = require("love.game.engine_chip")

local Selftest = {}
local FRAMES = 240
-- Songs with each kind of voice, and effects over them: a slide, a noise, one that loops.
local HEARD = { { 1, 5 }, { 2, 0x0B }, { 4, 0x10 }, { 0x0C, 0x21 }, { 0x12, 0x17 } }

function Selftest.run(rom)
    if not EngineChip.available() then return false end
    local compared = 0
    for _, heard in ipairs(HEARD) do
        local ours, engines = assert(Audio.new({ rom = rom })), assert(Audio.new({ rom = rom, synth = EngineChip.new() }))
        for _, voice in ipairs({ ours, engines }) do assert(voice:music_request(heard[1])) end
        for frame = 1, FRAMES do
            if frame % 80 == 40 then for _, voice in ipairs({ ours, engines }) do assert(voice:request(heard[2])) end end
            assert(ours:advance())
            assert(engines:advance())
            local samples, at = ours:pull(4096).samples, 0
            for _, data in ipairs(engines.synth:take_frames()) do
                for index = 0, data:getSampleCount() - 1 do
                    at = at + 1
                    local engine = math.floor(data:getSample(index) * 32768 + 0.5)
                    assert(math.abs(engine - samples[at]) <= 1, string.format("song %d with effect %d, frame %d, sample %d: the engine says %d and the Lua chip %d",
                        heard[1], heard[2], frame, at, engine, samples[at]))
                end
            end
            assert(at == #samples, "both chips make the same number of samples")
            compared = compared + at
        end
        assert(ours.synth:is_quiet() == engines.synth:is_quiet())
    end
    print(string.format("engine chip: %d samples of songs and effects are the Lua chip's", compared))
    return true
end

return Selftest
