-- createObject's byte arithmetic: a spawn tile to the object's place, one tile right and two down.
local Coordinates = {}
-- What stands behind a north door is spawned at row -1, its lower half in the door.
Coordinates.OVER_THE_TOP = 0xFF
-- Scenes spawn people left of the picture (column -2, npcSpawnTable rows 97 and 104) and set them down later.
Coordinates.LEFT_OF_VIEW = 0xFE
Coordinates.MAXIMUM_RAW_X, Coordinates.MAXIMUM_RAW_Y = 18, 14

function Coordinates.to_authored(room, source_tile)
    if type(room) ~= "table" or room.x < 0 or room.z < 0 then
        return { ok = false, error = "room spawn coordinates require a non-negative room" }
    end
    if type(source_tile) ~= "table" or source_tile.x < 0
        or source_tile.x > Coordinates.MAXIMUM_RAW_X and source_tile.x ~= Coordinates.LEFT_OF_VIEW
        or source_tile.y < 0
        or source_tile.y > Coordinates.MAXIMUM_RAW_Y and source_tile.y ~= Coordinates.OVER_THE_TOP then
        return { ok = false, error = "raw source spawn tile cannot survive createObject offsets" }
    end
    local out_of_view = source_tile.x == Coordinates.LEFT_OF_VIEW
    local runtime_x, runtime_y = out_of_view and 0 or source_tile.x + 1, (source_tile.y + 2) % 0x100
    return { ok = true, room = room, source_tile = source_tile, out_of_view = out_of_view,
        runtime_tile = { x = runtime_x, y = runtime_y },
        position_xz = { x = room.x * 10 + runtime_x * 0.5, z = room.z * 8 + runtime_y * 0.5 } }
end

return Coordinates
