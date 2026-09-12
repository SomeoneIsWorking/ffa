local Collision = require("love.game.room_object_collision")
local Direction = require("love.game.collision_direction")

local Touch = {}

local function failure(message)
    return { ok = false, error = message }
end

local function source_position(position)
    return type(position) == "table" and type(position.x) == "number"
        and type(position.y) == "number" and position.x == math.floor(position.x)
        and position.y == math.floor(position.y) and position.x >= 0 and position.x <= 0xFF
        and position.y >= 0 and position.y <= 0xFF
end

function Touch.resolve(player_source, target_source, target_facing)
    if not source_position(player_source) then
        return failure("script-on-touch player position must contain unsigned X/Y bytes")
    end
    if not source_position(target_source) then
        return failure("script-on-touch target position must contain unsigned X/Y bytes")
    end
    if target_facing ~= Direction.EAST and target_facing ~= Direction.WEST
        and target_facing ~= Direction.NORTH and target_facing ~= Direction.SOUTH then
        return failure("script-on-touch target facing must be one cardinal FFA direction")
    end
    local snapped = Collision.snap_position_to_nearest_tile_8px(target_source)
    if not snapped.ok then return snapped end
    local contact = Direction.between({ x = snapped.position.x, z = snapped.position.y },
        { x = player_source.x, z = player_source.y }, target_facing)
    local result = { x = snapped.position.x, y = snapped.position.y }
    local player_direction
    if contact == Direction.EAST then
        result.x, player_direction = (result.x + 0x10) % 0x100, Direction.NORTH
    elseif contact == Direction.WEST then
        result.x, player_direction = (result.x - 0x10) % 0x100, Direction.WEST
    elseif contact == Direction.NORTH then
        result.y, player_direction = (result.y - 0x10) % 0x100, Direction.SOUTH
    elseif contact == Direction.SOUTH then
        result.y, player_direction = (result.y + 0x10) % 0x100, Direction.EAST
    else
        return failure("script-on-touch collision direction is not cardinal")
    end
    return { ok = true, target_source = snapped.position, player_source = result,
        contact_direction = contact, player_direction = player_direction }
end

return Touch
