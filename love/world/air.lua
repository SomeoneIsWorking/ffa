-- What a flyer crosses (collision mode 3, checkTileCollision .air 00:1933): the ground, and the water between. FFA's flyers also
-- pass over trees and rock, which are pictures there and stand tall here, so those stay in their way. It answers the
-- walk's own queries, as the water does (love/world/water.lua).
local Air = {}
Air.__index = Air

local FLIES = 0x400
local TILE = 8

function Air.new(terrain, water)
    return setmetatable({ terrain = terrain, water = water }, Air)
end

-- Both columns of the object's lower 8px row are water, whole or in part, that FFA's flyers pass.
function Air:_over_water(position)
    local stage = self.terrain:stage_at(position)
    if not stage then return false end
    local x, y = position.x * 16, position.z * 16
    for tile_x = math.floor((x - TILE) / TILE), math.ceil((x + TILE) / TILE) - 1 do
        local at = { x = (tile_x + 0.5) / 2, z = position.z }
        local word = self.water:word(tile_x, math.ceil(y / TILE) - 1)
        if not word or math.floor(word / FLIES) % 2 == 0
            or not self.terrain:ground_at(at) and not select(2, stage:water_at(math.floor(at.x), math.ceil(at.z) - 1)) then
            return false
        end
    end
    return true
end

function Air:floor_at(position)
    return self.terrain:ground_at(position) or self.water:floor_at(position)
end

function Air:ground_at(position)
    return self.terrain:ground_at(position) or self:_over_water(position) and self:floor_at(position) or nil
end

-- Out over the water a flyer keeps the height it has.
function Air:floor_for_step(from, destination)
    local floor = self.terrain:floor_for_step(from, destination)
    if floor or not self:_over_water(destination) then return floor end
    local level = self.terrain:ground_at(destination)
    if level then return self.terrain:ground_at(from) == nil and level or nil end
    return math.max(from.y or -math.huge, self:floor_at(destination))
end

return Air
