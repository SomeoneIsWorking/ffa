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

-- What an object moves over by its collision mode (checkTileCollision 00:190F), and what stands in its way there: a
-- swimmer has the water, a flyer the air, a walker the land, all others the ground.
function Walkability.medium(terrain, obstruction, flags)
    local medium = terrain and terrain.media and terrain.media[flags % 8]
    if medium then return medium, medium.grounded and obstruction or nil end
    return terrain, obstruction
end

-- A step query bound to one terrain and its props, for owners that take a floor-query callback.
function Walkability.step_query(terrain, obstruction)
    return function(from, destination)
        return Walkability.floor_for_step(terrain, obstruction, from, destination)
    end
end

-- The same for whatever object a step is asked for: `flags` are its collision flags.
function Walkability.object_query(terrain, obstruction)
    return function(from, destination, flags)
        local medium, blocks = Walkability.medium(terrain, obstruction, flags or 0)
        return Walkability.floor_for_step(medium, blocks, from, destination)
    end
end

return Walkability
