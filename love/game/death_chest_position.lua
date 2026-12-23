local Position = {}
local Playfield = require("love.game.playfield")
local Collision = require("love.game.room_object_collision")

local function failure(message)
    return { ok = false, error = message }
end

function Position.nearest_authored(world, authored)
    if not world or not world.room_position or not world.source_pixel_position
        or not world.position_from_source then
        return failure("death-chest placement requires the authored world owner")
    end
    local room = Playfield.room_of(world, authored)
    local source = Playfield.source_of(world, authored)
    if not room or not source then return failure("death-chest position has no source room projection") end
    if type(source.x) ~= "number" or type(source.y) ~= "number"
        or source.x ~= math.floor(source.x) or source.y ~= math.floor(source.y)
        or source.x < 0 or source.x > 0xFF or source.y < 0 or source.y > 0xFF then
        return failure("death-chest source position requires two source bytes")
    end
    local snapped = Collision.snap_position_to_nearest_tile_8px(source)
    if not snapped.ok then return snapped end
    local x = math.max(Playfield.MIN_X, math.min(snapped.position.x, Playfield.MAX_X))
    local y = math.max(Playfield.MIN_Y, math.min(snapped.position.y, Playfield.MAX_Y - 8))
    local position = world:position_from_source(room, { x = x, y = y })
    -- A blow may have knocked the monster where nothing walks; FFA leaves its chest there all the same.
    local floorless = position == nil or nil
    position = position or { x = room.x * 10 + x / 16, y = authored.y, z = room.z * 8 + y / 16 }
    return { ok = true, room = room, source = { x = x, y = y }, position = position, floorless = floorless }
end

return Position
