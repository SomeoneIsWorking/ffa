-- FFA's metasprite rows, one shape for bosses and projectiles: for each frame four directions, three bytes
-- each -- the OAM attributes, the left 8x16 column's tile and the right one's (setMetaspriteForObject
-- 00:088A). The tiles are the ones a loader copied to VRAM, by their VRAM number.
local Tile2bpp = require("love.assets.tile_2bpp")

local Metasprite = {}

Metasprite.ROW_BYTES, Metasprite.DIRECTIONS = 3, 4
Metasprite.OAM_Y_FLIP = 0x40

-- The tiles a loader's order list names: from `first_vram_tile` on, `byte(order + n)` picks a tile of the
-- graphics block. A packed graphics pointer's top two bits pick the bank from $08 on, and a tile's
-- address wraps inside that bank (04:43B7, 09:4216).
function Metasprite.load_tiles(rom, tiles, first_vram_tile, count, graphics, order, byte)
    local bank = 8 + math.floor(graphics / 0x4000)
    for index = 0, count - 1 do
        local offset = (graphics + byte(order + index) * Tile2bpp.TILE_BYTES) % 0x4000
        tiles[first_vram_tile + index] = assert(Tile2bpp.decode(rom, bank * 0x4000 + offset))
    end
    return tiles
end

-- `direction_index` counts east, west, north, south. A row that names tiles nobody loaded is never shown.
function Metasprite.pose(tiles, table_address, frame, direction_index, byte)
    local row = table_address + (frame * Metasprite.DIRECTIONS + direction_index) * Metasprite.ROW_BYTES
    local columns = {}
    for column = 1, 2 do
        local top, bottom = Tile2bpp.obj16_pair(byte(row + column))
        if not tiles[top] or not tiles[bottom] then return nil end
        columns[column] = Tile2bpp.stack(tiles[top], tiles[bottom])
    end
    return { attr = byte(row), tiles = columns }
end

return Metasprite
