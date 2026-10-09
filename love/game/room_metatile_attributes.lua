-- getRoomMetaTileAttributes 00:16AF: the attribute word of the live room metatile under an 8px tile.
local MapArt = require("love.assets.map_art")

local Attributes = {}
Attributes.TILE_COLUMNS, Attributes.TILE_ROWS = 0x14, 0x10
Attributes.ROOM_WIDTH = 10

local function failure(message)
    return nil, message
end

-- $16B6-$16D2: a tile past the room's 20x16 grid clamps to its last tile, or to 0 when bit 7 is set.
function Attributes.clamp_tile(value, extent)
    local byte = value % 0x100
    if byte < extent then
        return byte
    end
    return byte >= 0x80 and 0 or extent - 1
end

-- `art` is the room art runtime's current view (sSET_ROOM_TILE writes included), `words` the map's
-- metatile attribute words (love/assets/map_collision.lua), `room` the guest room, the tile 8px units.
function Attributes.word(art, words, room, tile_x, tile_y)
    local tiles = MapArt.room(art, room.x, room.z)
    if type(tiles) ~= "table" then
        return failure(string.format("room (%d,%d) has no decoded metatiles", room.x, room.z))
    end
    local cell_x = math.floor(Attributes.clamp_tile(tile_x, Attributes.TILE_COLUMNS) / 2)
    local cell_y = math.floor(Attributes.clamp_tile(tile_y, Attributes.TILE_ROWS) / 2)
    local metatile = tiles[cell_y * Attributes.ROOM_WIDTH + cell_x + 1]
    local word = metatile and words[metatile + 1]
    if word == nil then
        return failure(string.format("room (%d,%d) metatile at (%d,%d) has no attribute word", room.x, room.z,
            cell_x, cell_y))
    end
    return word
end

return Attributes
