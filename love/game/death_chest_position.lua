local Position = {}
local Coordinates = require("love.game.room_spawn_coordinates")
local Collision = require("love.game.room_object_collision")

local function failure(message)
    return { ok = false, error = message }
end

function Position.nearest_authored(world, authored)
    if not world or not world.room_position or not world.source_pixel_position or not world.floor_at then
        return failure("death-chest placement requires the authored world owner")
    end
    local room = world:room_position(authored)
    local source = world:source_pixel_position(authored)
    if not room or not source then return failure("death-chest position has no source room projection") end
    if type(source.x) ~= "number" or type(source.y) ~= "number"
        or source.x ~= math.floor(source.x) or source.y ~= math.floor(source.y)
        or source.x < 0 or source.x > 0xFF or source.y < 0 or source.y > 0xFF then
        return failure("death-chest source position requires two source bytes")
    end
    local snapped = Collision.snap_position_to_nearest_tile_8px(source)
    if not snapped.ok then return snapped end
    local x, y = snapped.position.x, snapped.position.y
    local placed = Coordinates.runtime_pixels_to_authored(room, { x = x, y = y })
    if not placed.ok then return failure("death-chest nearest tile: " .. placed.error) end
    local position = placed.position_xz
    position.y = world:floor_at(position)
    if type(position.y) ~= "number" or position.y ~= position.y
        or math.abs(position.y) == math.huge then
        return failure("death-chest nearest tile has no finite authored floor")
    end
    return { ok = true, room = room, source = { x = x, y = y }, position = position }
end

return Position
