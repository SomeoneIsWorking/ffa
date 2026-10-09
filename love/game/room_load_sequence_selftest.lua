-- $F3/$F4's step sequence against the guest's jump tables: the shutter load is 67 calls with both VRAM
-- waits at their one-call minimum (the oracle's opening $F4 took 79, waiting 6 and 8), the instant one 6.
local Sequence = require("love.game.room_load_sequence")
local VisualEffects = require("love.game.room_story_visual_effects")

local Selftest = {}

local function run(op)
    local effects, placed, sounds = VisualEffects.new(), {}, {}
    local sequence = assert(Sequence.new(effects, function(command)
        placed[#placed + 1] = { command = command, closed = effects.shutter ~= nil and effects.active == nil }
        return { ok = true }
    end, function(request) sounds[#sounds + 1] = request; return { ok = true } end))
    local result = sequence:start({ op = op, map = 1, room_x = 4, room_y = 7, tile_x = 18, tile_y = 10 })
    local calls = 1
    while result.ok and not result.complete do
        result = sequence:tick()
        calls = calls + 1
    end
    assert(result.ok and result.calls == calls and #placed == 1 and placed[1].command.tile_x == 18)
    assert(not sequence:tick().ok, "a finished load runs no further step")
    return calls, sounds, placed[1], effects
end

function Selftest.run()
    local calls, sounds, placed, effects = run("load_room")
    assert(calls == 67, "the shutter load must take 67 guest calls, took " .. calls)
    assert(#sounds == 2 and sounds[1] == 0x24 and sounds[2] == 0x23)
    assert(placed.closed, "the final setup runs behind the closed shutter")
    assert(effects.shutter == nil and effects.active == nil, "the shutter is open again at LoadMapEnd")
    calls, sounds = run("load_room_instant")
    assert(calls == 6 and #sounds == 0, "the instant load takes 6 calls and plays nothing")
    assert(not Sequence.new(VisualEffects.new(), function() return { ok = true } end,
        function() return { ok = true } end):start({ op = "scroll_room" }).ok)
    return true
end

return Selftest
