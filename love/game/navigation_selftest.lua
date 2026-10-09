local Simulation = require("love.game.simulation")
local PropCollision = require("love.world.prop_collision")

local Selftest = {}

function Selftest.run(world)
    assert(world:floor_at({ x = 1, y = 0, z = 1 }) == 0)
    local simulation = Simulation.new({ x = 1, y = 0, z = 1 }, world)
    assert(simulation:tick({ right = true, left = true, up = true, down = true }))
    assert(simulation.position.x == 1 + Simulation.STEP)
    assert(simulation.facing == Simulation.FACING.east)
    local blocking_model = { size = { x = 1, y = 1, z = 1 },
        voxels = { { x = 0, y = 0, z = 0 } } }
    local player_blocker = PropCollision.new({ entries = { {
        model = blocking_model, position = { x = 1.03125, y = 0, z = 1.03125 },
    } } })
    assert(player_blocker:occupied_footprint_count() == 1
        and player_blocker:blocks_step({ x = 1, y = 0, z = 1 }, 0)
        and not player_blocker:blocks_step({ x = 1, y = 0, z = 2 }, 0))
    local blocked_simulation = Simulation.new({ x = 0.9375, y = 0, z = 1 }, world, player_blocker)
    assert(not blocked_simulation:tick({ right = true }))
    return blocking_model
end

return Selftest
