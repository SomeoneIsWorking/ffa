-- Breadth-first search over the half-cell positions the shipping movement owner can walk to.
local Simulation = require("love.game.simulation")

local Reach = {}

Reach.LATTICE_TICKS = 8 -- half a cell of 1/16 steps
Reach.DIRECTIONS = { "right", "left", "down", "up" }

function Reach.key(position)
    return string.format("%.4f,%.4f", position.x, position.z)
end

local function step(navigation, obstruction, position, direction)
    local probe = Simulation.new(position, navigation, obstruction)
    for _ = 1, Reach.LATTICE_TICKS do
        if not probe:tick({ [direction] = true }) then return nil end
    end
    return probe.position
end

-- `seen` maps position keys to { position, from, direction }; pass an existing table to extend a
-- search, and `on_step(from, reached)` observes every successful half-cell move.
function Reach.search(navigation, obstruction, start, seen, on_step)
    seen = seen or {}
    if seen[Reach.key(start)] then return seen end
    seen[Reach.key(start)] = { position = start }
    local queue, head = { start }, 1
    while head <= #queue do
        local position = queue[head]
        head = head + 1
        for _, direction in ipairs(Reach.DIRECTIONS) do
            local reached = step(navigation, obstruction, position, direction)
            if reached then
                if on_step then on_step(position, reached) end
                if not seen[Reach.key(reached)] then
                    seen[Reach.key(reached)] = { position = reached, from = Reach.key(position),
                        direction = direction }
                    queue[#queue + 1] = reached
                end
            end
        end
    end
    return seen
end

return Reach
