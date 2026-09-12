local PlayerStep = require("love.game.room_story_player_step")
local Simulation = require("love.game.simulation")

local Selftest = {}

local function world()
    return {
        source_pixel_position = function(_, position)
            return { x = math.floor(position.x * 16 + 0.5), y = math.floor(position.z * 16 + 0.5) }
        end,
    }
end

local function navigation(blocked)
    return { floor_for_step = function()
        if blocked then return nil end
        return 0
    end }
end

function Selftest.run()
    local simulation = Simulation.new({ x = 1, y = 0, z = 1 }, navigation(false))
    local step = assert(PlayerStep.new(simulation, world()))
    local started = step:start()
    assert(started.ok and not started.complete)
    for _ = 1, 7 do assert(not step:tick().complete) end
    local finished = step:tick()
    assert(finished.ok and finished.complete and finished.moved and simulation.position.z == 1.5)

    local blocked_simulation = Simulation.new({ x = 1, y = 0, z = 1 }, navigation(true))
    local blocked = assert(PlayerStep.new(blocked_simulation, world()))
    assert(blocked:start().ok)
    local blocked_result = blocked:tick()
    assert(blocked_result.ok and blocked_result.complete and not blocked_result.moved)
    assert(blocked_simulation.position.z == 1)
    return true
end

return Selftest
