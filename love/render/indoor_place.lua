-- Where a sprite is drawn beside a wall. FFA lets its 16 px objects stand 8 px inside a wall's tile and draws them over it; in a
-- hand-designed room the wall has a body, which would hide that half. There the sprite is drawn against the wall instead.
local MapArt = require("love.assets.map_art")

local IndoorPlace = {}

local ROOM_WIDTH, ROOM_DEPTH = 10, 8
local HALF = 0.5
local SIDE = 0.5625 -- half a sprite and a pixel of air
-- Kit pieces (love/world/kit_tiles.lua) as tall as a sprite.
local TALL = { wall = true, shut = true, pillar = true, statue = true, obelisk = true, boulder = true, rockpile = true,
    stalagmite = true, diamond = true, idol = true, orb = true }

local function stands(stage, art, column, row)
    local kit = stage.kit
    if not kit then
        local area = stage:area_at(column, row)
        return not area or area.kind ~= "walk"
    end
    local tiles = MapArt.room(art, kit.x, kit.z)
    local x, z = column - kit.x * ROOM_WIDTH, row - kit.z * ROOM_DEPTH
    if not tiles or x < 0 or x >= ROOM_WIDTH or z < 0 or z >= ROOM_DEPTH then return false end
    return TALL[kit.tiles[tiles[z * ROOM_WIDTH + x + 1]]] or false
end

-- How far a sprite with its feet on `row` moves aside.
local function aside(stands_at, x, row)
    local left, right = math.floor(x - SIDE), math.ceil(x + SIDE) - 1
    if left == right then return 0 end
    local west, east = stands_at(left, row), stands_at(right, row)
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

function IndoorPlace.x(stage, art, position)
    return IndoorPlace.beside(function(column, row) return stands(stage, art, column, row) end, position)
end

return IndoorPlace
