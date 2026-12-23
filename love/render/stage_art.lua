-- The pictures a hand-designed place is built of. The outdoor models know FFA's pictures by their numbers on the
-- overworld, map $00. A town's map numbers the same grass, trees and water differently and has pictures the
-- overworld lacks, so an outdoor place off map $00 is given the overworld's pictures and, after them, its own:
-- its picture $xx is OWN + $xx, in its stage file as in the renderer.
local StageArt = {}

StageArt.OWN = 0x80

function StageArt.of(stage, art, outdoor)
    if stage.indoors or not outdoor or outdoor.map == art.map then return art end
    assert(outdoor.metatile_count <= StageArt.OWN and art.metatile_count <= StageArt.OWN, "the map has too many pictures to lend or borrow")
    local metatiles = {}
    for index = 1, StageArt.OWN do metatiles[index] = outdoor.metatiles[index] or outdoor.metatiles[1] end
    for index = 1, art.metatile_count do metatiles[StageArt.OWN + index] = art.metatiles[index] end
    return { map = art.map, own = StageArt.OWN, metatiles = metatiles, metatile_count = #metatiles, rooms = art.rooms, attributes = art.attributes }
end

return StageArt
