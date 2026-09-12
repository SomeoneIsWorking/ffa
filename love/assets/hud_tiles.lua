local Tile2bpp = require("love.assets.tile_2bpp")

local HudTiles = {}
HudTiles.FONT_OFFSET, HudTiles.FONT_COUNT = 0x22A00, 96
HudTiles.STATUS_OFFSET, HudTiles.STATUS_COUNT = 0x22700, 48
HudTiles.FONT_TILE_BASE = 0x20

local function failure(message)
    return nil, message
end

local function decode_block(rom, offset, count)
    local tiles = {}
    for index = 0, count - 1 do
        local pixels, err = Tile2bpp.decode(rom, offset + index * Tile2bpp.TILE_BYTES)
        if not pixels then return failure(err) end
        tiles[index + 1] = pixels
    end
    return tiles
end

function HudTiles.decode(rom)
    if type(rom) ~= "string" then return failure("FFA HUD tiles require the validated ROM") end
    local required = math.max(HudTiles.FONT_OFFSET + HudTiles.FONT_COUNT * Tile2bpp.TILE_BYTES,
        HudTiles.STATUS_OFFSET + HudTiles.STATUS_COUNT * Tile2bpp.TILE_BYTES)
    if #rom < required then
        return failure(string.format("ROM has %d bytes; HUD tiles require %d", #rom, required))
    end
    local font = assert(decode_block(rom, HudTiles.FONT_OFFSET, HudTiles.FONT_COUNT))
    local status = assert(decode_block(rom, HudTiles.STATUS_OFFSET, HudTiles.STATUS_COUNT))
    return { font = font, status = status,
        font_source = { bank = 0x08, cpu_address = 0x6A00, rom_offset = HudTiles.FONT_OFFSET },
        status_source = { bank = 0x08, cpu_address = 0x6700, rom_offset = HudTiles.STATUS_OFFSET } }
end

function HudTiles.validate(assets)
    if type(assets) ~= "table" then return false, "FFA HUD tile bundle is missing" end
    for _, block in ipairs({ { assets.font, HudTiles.FONT_COUNT }, { assets.status, HudTiles.STATUS_COUNT } }) do
        local tiles, count = block[1], block[2]
        if type(tiles) ~= "table" or #tiles ~= count then return false, "FFA HUD tile count is invalid" end
        for _, tile in ipairs(tiles) do
            if type(tile) ~= "table" or #tile ~= 64 then return false, "FFA HUD tile size is invalid" end
            for _, pixel in ipairs(tile) do
                if type(pixel) ~= "number" or pixel ~= math.floor(pixel) or pixel < 0 or pixel > 3 then
                    return false, "FFA HUD tile colour is invalid"
                end
            end
        end
    end
    return true
end

return HudTiles
