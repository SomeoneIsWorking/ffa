-- Our sound for tools/check_sound.py: one song or effect or both, as mono 16-bit samples at 32768 Hz on standard output.
--   luajit love/oracle/sound.lua ROOT MUSIC EFFECT EFFECT_FRAME FRAMES
local root, music, effect, effect_frame, frames = arg[1], tonumber(arg[2]), tonumber(arg[3]), tonumber(arg[4]), tonumber(arg[5])
package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. package.path
local ffi = require("ffi")
local Audio = require("love.game.audio")
local DmgSynth = require("love.game.dmg_synth")

local file = assert(io.open(root .. "/third_party/FFA-Disassembly/rom.gb", "rb"))
local audio = assert(Audio.new({ rom = file:read("*a") }))
file:close()
if music > 0 then assert(audio:music_request(music)) end
local written = 0
for frame = 0, frames - 1 do
    if effect > 0 and frame == effect_frame then assert(audio:request(effect)) end
    assert(audio:advance())
    local samples = assert(audio:pull(100000)).samples
    -- Nothing is rendered while nothing sounds; the recording keeps the time.
    local due = math.floor((frame + 1) * DmgSynth.FRAME_CLOCKS / DmgSynth.CYCLES_PER_SAMPLE) - written
    for index = #samples + 1, due do samples[index] = 0 end
    written = written + #samples
    io.write(ffi.string(ffi.new("int16_t[?]", #samples, samples), #samples * 2))
end
