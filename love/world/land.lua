-- What a creature on foot crosses (collision mode 1, checkTileCollision .land 00:1983): the hand-designed ground, and of it only
-- what FFA's live tiles leave open. The hero's feet are a point there, which lets him brush past a corner; a creature that did so
-- would leave the cage of trees it is meant to stand in. It answers the walk's own queries, as the water does (love/world/water.lua).
local Land = {}
Land.__index = Land

local TILE = 8

-- `water` reads the live tiles of the map.
function Land.new(terrain, water)
    return setmetatable({ terrain = terrain, water = water, grounded = true }, Land)
end

-- call_00_1a0b: bits 5 and 4 together are open ground; one alone opens only a corner of the metatile.
local function walked(first, second, tile_x, tile_y)
    local function both(bit) return math.floor(first / bit) % 2 == 1 and math.floor(second / bit) % 2 == 1 end
    local upper, lower = both(0x20), both(0x10)
    if upper and lower then return true end
    return tile_x % 2 == 1 and (upper and tile_y % 2 == 0 or lower and tile_y % 2 == 1)
end

-- checkObjectTileCollisions 00:18C0 at a place of the 8px grid: both columns of the object's lower row.
function Land:open_at(position)
    local tile_x, tile_y = math.floor(position.x * 16 / TILE + 0.5) - 1, math.floor(position.z * 16 / TILE + 0.5) - 1
    local first, second = self.water:word(tile_x, tile_y), self.water:word(tile_x + 1, tile_y)
    return first ~= nil and second ~= nil and walked(first, second, tile_x, tile_y)
end

function Land:floor_at(position) return self.terrain:floor_at(position) end

function Land:ground_at(position) return self.terrain:ground_at(position) end

-- One that stands where FFA has no way is let go wherever the ground leads.
function Land:floor_for_step(from, destination)
    local floor = self.terrain:floor_for_step(from, destination)
    if not floor or not self:open_at(from) then return floor end
    local function ahead(value, before)
        local line = value * 16 / TILE
        return (value > before and math.ceil(line) or value < before and math.floor(line) or math.floor(line + 0.5)) * TILE / 16
    end
    return self:open_at({ x = ahead(destination.x, from.x), z = ahead(destination.z, from.z) }) and floor or nil
end

return Land
