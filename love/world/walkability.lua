-- The one walkability query every actor uses: authored terrain ground, then the props on it.
local Walkability = {}

local function clear(obstruction, position, floor)
    return floor ~= nil and not (obstruction
        and obstruction:blocks_step({ x = position.x, y = floor, z = position.z }, floor))
end

-- The floor a step from `from` lands on, or nil when the step is refused.
function Walkability.floor_for_step(terrain, obstruction, from, destination)
    local floor = terrain:floor_for_step(from, destination)
    return clear(obstruction, destination, floor) and floor or nil
end

-- The ground level an actor may stand on at `position`, or nil.
function Walkability.ground_at(terrain, obstruction, position)
    local floor = terrain:ground_at(position)
    return clear(obstruction, position, floor) and floor or nil
end

-- A step query bound to one terrain and its props, for owners that take a floor-query callback.
function Walkability.step_query(terrain, obstruction)
    return function(from, destination)
        return Walkability.floor_for_step(terrain, obstruction, from, destination)
    end
end

return Walkability
