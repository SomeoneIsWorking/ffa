-- Where a sprite is drawn beside a wall outdoors. FFA lets its objects stand on the line of a wall's tile, or half in it, and draws
-- them whole; in a hand-designed stage the wall has a body, which would hide them. So they are drawn clear of it: before a wall in
-- the north, beside one in the west or east, and as far back from a low one in the south as it hides ground.
local IndoorPlace = require("love.render.indoor_place")

local OutdoorPlace = {}

local HALF = 0.5
-- The ground a wall one cell high hides behind it, seen by the camera (love/render/projection.lua).
local HIDDEN = 0.625
local FARTHEST_BACK = 0.5
-- Air before a wall's face, for what hangs on it.
local BEFORE = 0.25
-- Ground left between the feet and the water behind them.
local ASHORE = 0.15
-- What is lower than this over the feet hides nothing.
local LEAST = 0.2

-- Whether stairs, a vine, a trail or a bridge leads up or down this column of FFA's picture by the sprite's row.
local function way(stage, position, column)
    for row = math.floor(position.z) - 1, math.floor(position.z) + 1 do
        local walked = stage.walk and stage.walk[stage.key(column, row)]
        if walked and (walked.climb or walked.trail or walked.bridge or walked.drawbridge) then return true end
    end
    return false
end

-- Whether a cell holds a bridge laid level at the feet's height, from west to east.
local function decked(stage, anchor, column, row)
    return stage.decks[stage.key(column, row)] == anchor.y
end

-- How far a cell's rock, ledge or town house rises over the feet. A cell cut along its diagonal is half open, a slope and a way up all.
local function rises(stage, position, anchor, column, row)
    local storeys = stage.housed[stage.key(column, row)]
    if storeys then return storeys end
    local cell = stage.cells[stage.key(column, row)]
    local area = cell and not cell.corner and not cell.rises and cell.area
    local high = area and (area.kind == "rock" or area.kind == "walk") and area.level - anchor.y or 0
    return high >= LEAST and not way(stage, position, column) and high or 0
end

-- Whether the row before `edge` is water and the one behind it the ground stood on; or a bridge, with nothing before it.
local function brink(stage, anchor, column, edge)
    if decked(stage, anchor, column, edge - 1) then return false end
    if decked(stage, anchor, column, edge) then return true end
    local water, ground = stage:area_at(column, edge - 1), stage:area_at(column, edge)
    return water and water.kind == "water" and ground and ground.kind == "walk" and ground.level == anchor.y
end

-- Whether a cell is water beside the ground stood on: feet are not drawn over it.
local function wet(stage, position, anchor, column, row)
    local area = stage:area_at(column, row)
    return area ~= nil and area.kind == "water" and not decked(stage, anchor, column, row) and not way(stage, position, column)
end

-- `shift` for the wider of the two columns the sprite stands over, less where it only touches one.
local function over_columns(x, shift)
    local column = math.floor(x - HALF)
    local east = x - HALF - column
    return math.max(math.min(1, 2 * (1 - east)) * shift(column), east > 0 and math.min(1, 2 * east) * shift(column + 1) or 0)
end

-- `position` is the sprite's in FFA's picture, `anchor` that in the stage. `place` is where the sprite
-- stands for the game, for the camera, which stays with that.
function OutdoorPlace.anchor(stage, position, anchor)
    -- On stairs one is beside their walls too, but neither before nor behind any.
    if anchor.climbing and not anchor.on_stairs or not stage.cells then return anchor end
    local ground = stage:area_at(math.floor(anchor.x), math.floor(anchor.z))
    local ashore = ground ~= nil and ground.kind == "walk"
    local x = IndoorPlace.beside(function(column, row)
        return rises(stage, position, anchor, column, row) > 0 or ashore and wet(stage, position, anchor, column, row)
    end, anchor)
    if anchor.climbing then return x == anchor.x and anchor or { x = x, y = anchor.y, z = anchor.z, climbing = true, place = anchor } end
    local line = math.ceil(anchor.z - 1 / 64)
    local z = anchor.z - over_columns(x, function(column)
        return math.max(0, math.min(FARTHEST_BACK, HIDDEN * rises(stage, position, anchor, column, line) - (line - anchor.z)))
    end)
    local edge = math.floor(anchor.z + 1 / 64)
    z = z + over_columns(x, function(column)
        local before = rises(stage, position, anchor, column, edge - 1) > 0 and BEFORE or brink(stage, anchor, column, edge) and ASHORE
        return before and math.max(0, edge + before - z) or 0
    end)
    if x == anchor.x and z == anchor.z then return anchor end
    return { x = x, y = anchor.y, z = z, place = anchor }
end

return OutdoorPlace
