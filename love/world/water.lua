-- The water a chocoboat and the fish swim: the navigation of an object in collision mode 5 (checkTileCollision .water 00:1957).
-- FFA's live tiles say where it goes and the hand-designed stage how high the water lies there. It answers
-- the walk's own queries (love/world/walkability.lua), so the simulation asks it in the terrain's place.
local RoundWorld = require("love.world.round_world")

local Water = {}
Water.__index = Water

local TILE, ROOM_COLUMNS, ROOM_ROWS = 8, 20, 16

-- `word_at(room, tile_x, tile_y)` is the attribute word of a room's 8px tile, or nil.
function Water.new(terrain, word_at)
    assert(terrain and type(word_at) == "function", "water needs its terrain and the live tiles")
    return setmetatable({ terrain = terrain, word_at = word_at }, Water)
end

-- 00:1957-1982: bit 7 is water in the metatile's upper half, bit 6 in its lower one.
function Water.swims(word, tile_y)
    local bits = math.floor(word / 0x40) % 4
    return bits == 3 or bits == (tile_y % 2 == 0 and 2 or 1)
end

-- The attribute word of an 8px tile of the map, or nil off its rooms. The sea goes round the world.
function Water:word(tile_x, tile_y)
    if self.terrain.round then
        tile_x, tile_y = tile_x % (RoundWorld.COLUMNS * 2), tile_y % (RoundWorld.ROWS * 2)
    end
    local room = { x = math.floor(tile_x / ROOM_COLUMNS), z = math.floor(tile_y / ROOM_ROWS) }
    return self.terrain:has_room(self.terrain.map, room) and self.word_at(room, tile_x % ROOM_COLUMNS, tile_y % ROOM_ROWS) or nil
end

function Water:_tile(tile_x, tile_y)
    local word = self:word(tile_x, tile_y)
    return word ~= nil and Water.swims(word, tile_y)
end

-- checkObjectTileCollisions 00:18C0: the lower 8px row of the 16px object, both its columns.
function Water:open_at(position)
    local x, y = position.x * 16, position.z * 16
    for tile_y = math.floor((y - TILE) / TILE), math.ceil(y / TILE) - 1 do
        for tile_x = math.floor((x - TILE) / TILE), math.ceil((x + TILE) / TILE) - 1 do
            if not self:_tile(tile_x, tile_y) then return false end
        end
    end
    return true
end

-- The height of the water at a place, or of the ground it lands on; nil off every authored room.
function Water:floor_at(position)
    local stage = self.terrain:stage_at(position)
    if not stage then return self.terrain:floor_at(position) end
    local water, drawn = stage:water_at(math.floor(position.x), math.ceil(position.z) - 1)
    if drawn then return water.level end
    return self.terrain:floor_at(position) or water and water.level or nil
end

function Water:ground_at(position)
    return self:open_at(position) and self:floor_at(position) or nil
end

-- processPhysicsForObject 00:06AD asks only the place on the 8px grid a step leads to: a boat turned at the shore half
-- over the land gets off it.
function Water:floor_for_step(from, destination)
    local function ahead(value, before)
        local line = value * 16 / TILE
        return (value > before and math.ceil(line) or value < before and math.floor(line) or math.floor(line + 0.5)) * TILE / 16
    end
    local place = { x = ahead(destination.x, from.x), z = ahead(destination.z, from.z) }
    return self:open_at(place) and self:floor_at(destination) or nil
end

function Water:inside(position)
    return self.terrain:inside(position)
end

function Water:room_position(position)
    return self.terrain:room_position(position)
end

function Water:source_pixel_position(position)
    return self.terrain:source_pixel_position(position)
end

function Water:position_from_source(room, source)
    if source.x < 0 or source.x >= ROOM_COLUMNS * TILE or source.y < 0 or source.y >= ROOM_ROWS * TILE then return nil end
    local position = { x = room.x * 10 + source.x / 16, z = room.z * 8 + source.y / 16 }
    position.y = self:floor_at(position)
    return position.y and position or nil
end

return Water
