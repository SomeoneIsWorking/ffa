-- The terrain kind a metatile is coloured as in colour mode, from its attribute word (the bytes
-- checkTileCollision 00:190F masks): land $30, water $c0, and the low-obstacle modes $100/$200.
-- A map's palette file may name kinds for specific metatiles (love/render/colour_scheme.lua).
local SurfaceKind = {}

-- Bits of the attribute word: land $30 (bits 4-5), water $c0 (bits 6-7), modes 2 and 4 ($100, $200).
local function bits(word, low_bit, count)
    return math.floor(word / 2 ^ low_bit) % 2 ^ count
end

function SurfaceKind.of(attributes)
    assert(type(attributes) == "number", "a metatile needs its attribute word to have a kind")
    if bits(attributes, 4, 2) ~= 0 then return "ground" end
    if bits(attributes, 6, 2) ~= 0 then return "water" end
    if bits(attributes, 8, 2) == 3 then return "low" end
    return "solid"
end

return SurfaceKind
