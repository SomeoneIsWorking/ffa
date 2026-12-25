-- Where a sprite is drawn beside a wall. FFA lets its 16 px objects stand 8 px inside a wall's tile and draws them over it; in a
-- hand-designed room the wall has a body, which would hide that half. There the sprite is drawn against the wall instead.
local MapArt = require("love.assets.map_art")

local IndoorPlace = {}

local ROOM_WIDTH, ROOM_DEPTH = 10, 8
local HALF = 0.5
-- The ground the low near wall of a room hides behind it, seen by the camera.
local HIDDEN = 0.32
-- What hangs on a far wall comes this far out of it.
local CLEAR = 0.34
local SIDE = 0.5625 -- half a sprite and a pixel of air
-- Kit pieces (love/world/kit_tiles.lua) as tall as a sprite.
local TALL = { wall = true, shut = true, pillar = true, statue = true, obelisk = true, boulder = true, bigleaf = true,
    outcrop = true, idol = true, orb = true }

local WALLS = { wall = true, shut = true }
-- What stands in the far wall's row where a way leads out through it (love/render/kit_doors.lua). It is painted dark on the wall, not
-- dug into it, so who walks in stays before it: the last steps up are drawn as short ones.
local AWAY = { open = true, rail = true, ice = true }
local DEEP, SHORT = 1.6, 0.26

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

-- How much of a sprite at `x` has a wall in `row`, from 0 to 1, whole from a half on.
local function walled(stage, art, x, row, kinds)
    local column = math.floor(x - HALF)
    local east = x - HALF - column
    return math.max(stands(stage, art, column, row, kinds or WALLS) and math.min(1, 2 * (1 - east)) or 0,
        east > 0 and stands(stage, art, column + 1, row, kinds or WALLS) and math.min(1, 2 * east) or 0)
end

-- Where a sprite is drawn in a room: beside its walls, clear of the near one, which hides a strip of floor, and of the far one's
-- dressing, which would hide the sprite.
function IndoorPlace.position(stage, art, position)
    local x = IndoorPlace.beside(function(column, row) return stands(stage, art, column, row) end, position)
    local line, behind = math.ceil(position.z - 1 / 64), math.floor(position.z - CLEAR)
    local back, forth = math.max(0, HIDDEN - (line - position.z)), behind + 1 + CLEAR - position.z
    local shift, out = walled(stage, art, x, line), walled(stage, art, x, behind)
    local far = stage.kit and stage.kit.z * ROOM_DEPTH
    if far and position.z >= far and position.z < far + DEEP then
        local away = walled(stage, art, x, far, AWAY)
        local before = far + 1 + CLEAR
        local wall = walled(stage, art, x, far) > 0 and math.max(position.z, before) or position.z
        local passed = before + SHORT * (position.z - far) / DEEP
        back, forth, out = 0, wall + away * (passed - wall) - position.z, 1
    end
    -- It stays in its room, whose stage ends at the doorway's line: beyond it there is nothing to stand on.
    local west = math.floor(position.x / ROOM_WIDTH) * ROOM_WIDTH
    return { x = math.max(west, math.min(west + ROOM_WIDTH - 1 / 64, x)), y = position.y,
        z = math.max(math.floor(position.z / ROOM_DEPTH) * ROOM_DEPTH, position.z - back * shift + forth * out) }
end

return IndoorPlace
