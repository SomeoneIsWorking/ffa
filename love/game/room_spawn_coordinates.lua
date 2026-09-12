local Coordinates = {}
Coordinates.MAXIMUM_RAW_X, Coordinates.MAXIMUM_RAW_Y = 18, 13

function Coordinates.to_authored(room, source_tile)
    if type(room) ~= "table" or room.x < 0 or room.z < 0 then
        return { ok = false, error = "room spawn coordinates require a non-negative room" }
    end
    if type(source_tile) ~= "table" or source_tile.x < 0 or source_tile.x > Coordinates.MAXIMUM_RAW_X
        or source_tile.y < 0 or source_tile.y > Coordinates.MAXIMUM_RAW_Y then
        return { ok = false, error = "raw source spawn tile cannot survive createObject offsets" }
    end
    local runtime_x, runtime_y = source_tile.x + 1, source_tile.y + 2
    return { ok = true, room = room, source_tile = source_tile,
        runtime_tile = { x = runtime_x, y = runtime_y },
        position_xz = { x = room.x * 10 + runtime_x * 0.5, z = room.z * 8 + runtime_y * 0.5 } }
end

function Coordinates.runtime_pixels_to_authored(room, source_pixels)
    if type(room) ~= "table" or type(room.x) ~= "number" or type(room.z) ~= "number"
        or room.x < 0 or room.z < 0 or room.x ~= math.floor(room.x)
        or room.z ~= math.floor(room.z) then
        return { ok = false, error = "runtime source coordinates require a non-negative room" }
    end
    if type(source_pixels) ~= "table" or type(source_pixels.x) ~= "number"
        or type(source_pixels.y) ~= "number" or source_pixels.x ~= math.floor(source_pixels.x)
        or source_pixels.y ~= math.floor(source_pixels.y) or source_pixels.x < 0
        or source_pixels.x >= 160 or source_pixels.y < 0 or source_pixels.y >= 128 then
        return { ok = false, error = "runtime source pixels are outside the active 20x16-tile room" }
    end
    return { ok = true, room = room, source_pixels = source_pixels,
        position_xz = { x = room.x * 10 + source_pixels.x / 16,
            z = room.z * 8 + source_pixels.y / 16 } }
end

return Coordinates
