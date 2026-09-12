local Collision = require("love.assets.map00_collision")
local Tile2bpp = require("love.assets.tile_2bpp")

local Map00Art = {}

local BANK_BYTES = 0x4000
local GRAPHICS_BANK_BELOW_4000 = 0x0C
local GRAPHICS_BANK_AT_4000 = 0x0B

local function failure(message)
    return nil, message
end

local function valid_address(address)
    return type(address) == "number" and address == math.floor(address)
        and address >= 0x4000 and address < 0x8000
end

function Map00Art.decode(rom, map_collision)
    if type(rom) ~= "string" or #rom < Collision.MAP_HEADER_OFFSET + Collision.MAP_HEADER_BYTES then
        return failure("map $00 art header is outside the ROM")
    end
    if type(map_collision) ~= "table" or type(map_collision.metatile_attributes) ~= "table"
        or type(map_collision.rooms) ~= "table" or type(map_collision.metatile_source) ~= "table" then
        return failure("map $00 collision data is missing")
    end
    local count = #map_collision.metatile_attributes
    local source = map_collision.metatile_source
    if count < 1 or count > 0xFF or source.bank ~= Collision.MAP_HEADER_BANK
        or not valid_address(source.cpu_address)
        or source.rom_offset ~= source.bank * BANK_BYTES + source.cpu_address - 0x4000 then
        return failure("map $00 metatile source is invalid")
    end
    local header = Collision.MAP_HEADER_OFFSET
    local header_metatile_address = rom:byte(header + 4) + rom:byte(header + 5) * 0x100
    if header_metatile_address ~= source.cpu_address or rom:byte(header + 6) ~= count then
        return failure("map $00 metatile source disagrees with the ROM header")
    end
    local metatile_end = source.rom_offset + count * Collision.METATILE_BYTES
    if metatile_end > (source.bank + 1) * BANK_BYTES or metatile_end > #rom then
        return failure("map $00 metatile table exceeds its source bank or the ROM")
    end

    -- The map header stores gfx - $4000 * (BANK(gfx) - $0b).
    local raw_graphics = rom:byte(header + 1) + rom:byte(header + 2) * 0x100
    local graphics_bank = raw_graphics < 0x4000
        and GRAPHICS_BANK_BELOW_4000 or GRAPHICS_BANK_AT_4000
    local graphics_address = raw_graphics < 0x4000
        and raw_graphics + 0x4000 or raw_graphics
    if not valid_address(graphics_address) then
        return failure("map $00 graphics pointer is outside its source bank")
    end
    local graphics_offset = graphics_bank * BANK_BYTES + graphics_address - 0x4000
    local graphics_end = (graphics_bank + 1) * BANK_BYTES
    local decoded_tiles = {}
    local metatiles = {}
    for metatile_id = 0, count - 1 do
        local source_offset = source.rom_offset + metatile_id * Collision.METATILE_BYTES
        local pixels = {}
        for quadrant = 0, 3 do
            local tile_id = rom:byte(source_offset + quadrant + 1)
            local tile = decoded_tiles[tile_id]
            if not tile then
                local tile_offset = graphics_offset + tile_id * Tile2bpp.TILE_BYTES
                if tile_offset + Tile2bpp.TILE_BYTES > graphics_end or tile_offset + Tile2bpp.TILE_BYTES > #rom then
                    return failure(string.format("map $00 metatile $%02x tile $%02x exceeds its graphics bank or the ROM",
                        metatile_id, tile_id))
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
    return { metatiles = metatiles, rooms = map_collision.rooms, metatile_count = count }
end

return Map00Art
