-- One guest map's metatile pictures: each metatile's four tiles from the map's own tileset
-- (drawMetaTile 00:051D order TL, TR, BL, BR), with the rooms of its collision decode.
local MapHeader = require("love.assets.map_header")
local Tile2bpp = require("love.assets.tile_2bpp")

local MapArt = {}

local function failure(message)
    return nil, message
end

function MapArt.decode(rom, collision)
    if type(collision) ~= "table" or type(collision.header) ~= "table"
        or type(collision.metatile_attributes) ~= "table" or type(collision.rooms) ~= "table" then
        return failure("map art needs the map's decoded collision")
    end
    local header = collision.header
    if type(rom) ~= "string" or #rom < header.metatiles.rom_offset + header.metatiles.count * MapHeader.METATILE_BYTES then
        return failure(header.name .. " metatile table is outside the ROM")
    end
    local graphics_end = (header.graphics.bank + 1) * 0x4000
    local decoded_tiles = {}
    local metatiles = {}
    for metatile_id = 0, header.metatiles.count - 1 do
        local source_offset = header.metatiles.rom_offset + metatile_id * MapHeader.METATILE_BYTES
        local pixels = {}
        for quadrant = 0, 3 do
            local tile_id = rom:byte(source_offset + quadrant + 1)
            local tile = decoded_tiles[tile_id]
            if not tile then
                local tile_offset = header.graphics.rom_offset + tile_id * Tile2bpp.TILE_BYTES
                if tile_offset + Tile2bpp.TILE_BYTES > graphics_end or tile_offset + Tile2bpp.TILE_BYTES > #rom then
                    return failure(string.format("%s metatile $%02x tile $%02x exceeds its graphics bank or the ROM",
                        header.name, metatile_id, tile_id))
                end
                tile = assert(Tile2bpp.decode(rom, tile_offset))
                decoded_tiles[tile_id] = tile
            end
            local x = (quadrant % 2) * 8
            local y = math.floor(quadrant / 2) * 8
            for row = 0, 7 do
                for column = 0, 7 do
                    pixels[(y + row) * 16 + x + column + 1] = tile[row * 8 + column + 1]
                end
            end
        end
        metatiles[metatile_id + 1] = pixels
    end
    return { map = collision.map, width = collision.width, height = collision.height, metatiles = metatiles,
        rooms = collision.rooms, metatile_count = header.metatiles.count,
        attributes = collision.metatile_attributes }
end

-- The room grid of an art bundle, by the map's own row width.
function MapArt.room(art, room_x, room_z)
    if room_x < 0 or room_z < 0 or room_x >= art.width or room_z >= art.height then return nil end
    return art.rooms[MapHeader.room_index(art, room_x, room_z)]
end

return MapArt
