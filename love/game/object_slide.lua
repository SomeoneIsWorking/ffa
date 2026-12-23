-- Tiles that carry what stands on them: attribute bit 14, the way in bits 12-13 (call_00_177e 00:177E). Whirls and
-- arrow floors run through FFA's caves.
local bit = require("bit")

local Slide = {}
Slide.BIT = 0x4000
Slide.WAYS = { [0] = "east", [1] = "west", [2] = "north", [3] = "south" }
-- setObjectOffset0b 00:17FF: source pixels a tick.
Slide.SPEED = 2

local function nearest(value)
    return math.floor((value + 4) / 8)
end

-- Where the tiles under an object's lower row carry it, or nil. Two tiles that disagree keep it going the way
-- it was (`carried`), or else the way it faces. `word_at(tile_x, tile_y)` is a room tile's attribute word.
function Slide.way(source, carried, facing, word_at)
    local row, column = nearest(source.y) - 1, nearest(source.x) - 1
    local left, right = word_at(column, row), word_at(column + 1, row)
    if not left or not right or bit.band(left, Slide.BIT) == 0 or bit.band(right, Slide.BIT) == 0 then return nil end
    local way, other = bit.band(bit.rshift(left, 12), 3), bit.band(bit.rshift(right, 12), 3)
    if way == other then return Slide.WAYS[way] end
    return carried or facing
end

return Slide
