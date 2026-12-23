local Simulation = require("love.game.simulation")

local PlayerStep = {}
PlayerStep.__index = PlayerStep

local function failure(message)
    return { ok = false, error = message }
end

local ACTIONS = {
    [Simulation.FACING.east] = { right = true },
    [Simulation.FACING.west] = { left = true },
    [Simulation.FACING.north] = { up = true },
    [Simulation.FACING.south] = { down = true },
}

local BACK = { east = { left = true }, west = { right = true }, north = { down = true }, south = { up = true } }

local function aligned(source, axis)
    return source[axis] % 8 == 0
end

function PlayerStep.new(simulation, world)
    if not simulation or type(simulation.tick) ~= "function"
        or type(simulation.facing) ~= "string" or not world
        or type(world.source_pixel_position) ~= "function" then
        return nil, "room story player step requires simulation and source projection owners"
    end
    return setmetatable({ simulation = simulation, world = world, active = nil }, PlayerStep)
end

-- `backward` is scriptOpCodePlayerStepBackwards 00:15B7: the move goes the other way and the facing stays.
function PlayerStep:start(backward)
    if self.active then return failure("room story player step is already active") end
    local facing = self.simulation.facing
    if not ACTIONS[facing] then return failure("room story player step has an unsupported player facing") end
    local axis = (facing == Simulation.FACING.east or facing == Simulation.FACING.west) and "x" or "y"
    self.active = { facing = facing, axis = axis, backward = backward == true }
    return { ok = true, complete = false, movement = "started", facing = facing }
end

function PlayerStep:tick()
    if not self.active then return failure("room story player step is not active") end
    local facing, backward = self.active.facing, self.active.backward
    local moved = self.simulation:tick((backward and BACK or ACTIONS)[facing])
    self.simulation.facing = facing
    local source = self.world:source_pixel_position(self.simulation.position)
    if not source then
        self.active = nil
        return failure("room story player step has no source projection")
    end
    local complete = not moved or aligned(source, self.active.axis)
    local result = { ok = true, complete = complete, moved = moved, source = source,
        movement = moved and (backward and "backward" or "forward") or "blocked", facing = self.active.facing }
    if complete then self.active = nil end
    return result
end

return PlayerStep
