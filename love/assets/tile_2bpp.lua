local Tile2bpp = {}

Tile2bpp.TILE_BYTES = 16

-- Decode one Game Boy 8x8 tile from a zero-based byte offset.
function Tile2bpp.decode(bytes, offset)
    if type(bytes) ~= "string" or type(offset) ~= "number" or offset ~= math.floor(offset)
        or offset < 0 or offset + Tile2bpp.TILE_BYTES > #bytes then
        return nil, "2bpp tile is out of bounds"
    end
    local pixels = {}
    for row = 0, 7 do
        local low, high = bytes:byte(offset + row * 2 + 1, offset + row * 2 + 2)
        for column = 0, 7 do
            local bit = 2 ^ (7 - column)
            pixels[row * 8 + column + 1] = math.floor(low / bit) % 2
                + 2 * (math.floor(high / bit) % 2)
        end
    end
    return pixels
end

-- FFA runs OBJs 8x16 (LCDC $87, bit 2): an OAM tile number n shows VRAM tile n & $FE above n | $01.
function Tile2bpp.obj16_pair(tile)
    local top = tile - tile % 2
    return top, top + 1
end

-- One 8x16 OBJ column from its two decoded 8x8 tiles, top first.
function Tile2bpp.stack(top, bottom)
    local pixels = {}
    for index = 1, #top do pixels[index] = top[index] end
    for index = 1, #bottom do pixels[#top + index] = bottom[index] end
    return pixels
end

return Tile2bpp
