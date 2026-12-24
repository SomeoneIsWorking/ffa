-- Where a sprite is drawn beside a wall. FFA lets its 16 px objects stand 8 px inside a wall's tile and draws them over it; in a
-- hand-designed room the wall has a body, which would hide that half. There the sprite is drawn against the wall instead.
local MapArt = require("love.assets.map_art")

local IndoorPlace = {}

local ROOM_WIDTH, ROOM_DEPTH = 10, 8
local HALF = 0.5
-- The ground the low near wall of a room hides behind it, seen by the camera.
local HIDDEN = 0.32
local SIDE = 0.5625 -- half a sprite and a pixel of air
-- Kit pieces (love/world/kit_tiles.lua) as tall as a sprite.
local TALL = { wall = true, shut = true, pillar = true, statue = true, obelisk = true, boulder = true, rockpile = true,
    stalagmite = true, diamond = true, idol = true, orb = true }

local WALLS = { wall = true, shut = true }

local function stands(stage, art, column, row, kinds)
    local kit = stage.kit
    if not kit then
        local area = stage:area_at(column, row)
        return not area or area.kind ~= "walk"
    end
    local tiles = MapArt.room(art, kit.x, kit.z)
    local x, z = column - kit.x * ROOM_WIDTH, row - kit.z * ROOM_DEPTH
    if not tiles or x < 0 or x >= ROOM_WIDTH or z < 0 or z >= ROOM_DEPTH then return false end
    return (kinds or TALL)[kit.tiles[tiles[z * ROOM_WIDTH + x + 1]]] or false
end

-- How far a sprite with its feet on `row` moves aside.
local function aside(stands_at, x, row)
    local left, right = math.floor(x - SIDE), math.ceil(x + SIDE) - 1
    if left == right then return 0 end
    local west, east = stands_at(left, row), stands_at(right, row)
    -- With a wall behind it across its whole width it stands in the row before that.
    if west and east then west, east = stands_at(left, row + 1), stands_at(right, row + 1) end
    if west == east then return 0 end
    return west and left + 1 + SIDE - x or right - SIDE - x
end

-- The x to draw at, where `stands_at(column, row)` tells the walls. From one row to the next, a doorway in the wall say, it changes
-- over half a cell.
function IndoorPlace.beside(stands_at, position)
    local feet = position.z - 0.25
    local edge = math.floor(feet + HALF)
    local below = math.max(0, math.min(1, (feet - edge) / HALF + HALF))
    local x = position.x
    return x + (1 - below) * aside(stands_at, x, edge - 1) + below * aside(stands_at, x, edge)
end

-- Where a sprite is drawn in a room: beside its walls, and clear of the near one, which hides a strip of floor.
function IndoorPlace.position(stage, art, position)
    local x = IndoorPlace.beside(function(column, row) return stands(stage, art, column, row) end, position)
    local line, column = math.ceil(position.z - 1 / 64), math.floor(x - HALF)
    local east, back = x - HALF - column, math.max(0, HIDDEN - (math.ceil(position.z - 1 / 64) - position.z))
    local shift = math.max(stands(stage, art, column, line, WALLS) and math.min(1, 2 * (1 - east)) or 0,
        east > 0 and stands(stage, art, column + 1, line, WALLS) and math.min(1, 2 * east) or 0)
    -- It stays in its room, whose stage ends at the doorway's line: beyond it there is nothing to stand on.
    local west = math.floor(position.x / ROOM_WIDTH) * ROOM_WIDTH
    return { x = math.max(west, math.min(west + ROOM_WIDTH - 1 / 64, x)), y = position.y,
        z = math.max(math.floor(position.z / ROOM_DEPTH) * ROOM_DEPTH, position.z - back * shift) }
end

return IndoorPlace
