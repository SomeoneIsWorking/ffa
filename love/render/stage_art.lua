-- The pictures a hand-designed place is built of. The outdoor models know FFA's pictures by their numbers on the
-- overworld, map $00. A town's map numbers the same grass, trees and water differently and has pictures the
-- overworld lacks, so an outdoor place off map $00 is given the overworld's pictures and, after them, its own:
-- its picture $xx is OWN + $xx, in its stage file as in the renderer.
local Paint = require("love.render.kit_paint")

local StageArt = {}

StageArt.OWN = 0x80

-- An indoor place's: the map's pictures and, after them, a swatch of plain colour for each role of the room kit.
local function kit(art)
    assert(art.metatile_count <= Paint.FIRST, "the map has too many pictures for the kit's swatches")
    local metatiles = {}
    for index = 1, Paint.FIRST do metatiles[index] = art.metatiles[index] or art.metatiles[1] end
    for index in ipairs(Paint.ROLES) do metatiles[Paint.FIRST + index] = Paint.swatch() end
    return { map = art.map, own = 0, metatiles = metatiles, metatile_count = #metatiles, rooms = art.rooms, attributes = art.attributes }
end

-- Whether a map draws with the overworld's own pictures, as map $01 does.
local function same(art, outdoor)
    if art.metatile_count ~= outdoor.metatile_count then return false end
    for index, picture in ipairs(art.metatiles) do
        for pixel, number in ipairs(picture) do
            if outdoor.metatiles[index][pixel] ~= number then return false end
        end
    end
    return true
end

local function pictures_of(stage, art, outdoor)
    if stage.indoors then return kit(art) end
    if not outdoor or outdoor.map == art.map or same(art, outdoor) then return art end
    assert(outdoor.metatile_count <= StageArt.OWN and art.metatile_count <= StageArt.OWN, "the map has too many pictures to lend or borrow")
    local metatiles = {}
    for index = 1, StageArt.OWN do metatiles[index] = outdoor.metatiles[index] or outdoor.metatiles[1] end
    for index = 1, art.metatile_count do metatiles[StageArt.OWN + index] = art.metatiles[index] end
    return { map = art.map, own = StageArt.OWN, metatiles = metatiles, metatile_count = #metatiles, rooms = art.rooms, attributes = art.attributes }
end

-- What was worked out for a map's pictures, for its other places.
local known = { [true] = setmetatable({}, { __mode = "k" }), [false] = setmetatable({}, { __mode = "k" }) }
function StageArt.of(stage, art, outdoor)
    if not stage.indoors and not outdoor then return art end
    local found = known[stage.indoors == true]
    found[art.metatiles] = found[art.metatiles] or pictures_of(stage, art, outdoor)
    return found[art.metatiles]
end

return StageArt
