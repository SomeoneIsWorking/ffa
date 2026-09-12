local Collision = {}
Collision.FIRST_OBJECT_ID, Collision.OBJECT_LIMIT, Collision.OVERLAP_REACH = 7, 20, 1

local function failure(message)
    return { ok = false, error = message }
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function source_byte(value)
    return finite(value) and value == math.floor(value) and value >= 0 and value <= 0xFF
end

function Collision.snap_position_to_nearest_tile_8px(position)
    if type(position) ~= "table" or not source_byte(position.x) or not source_byte(position.y) then
        return failure("source object position must contain unsigned X/Y bytes")
    end
    local function snap(value)
        return (math.floor((value + 4) / 8) * 8) % 0x100
    end
    return { ok = true, position = { x = snap(position.x), y = snap(position.y) } }
end

function Collision.first_overlap(moving_object_id, moving_position, targets)
    if type(moving_object_id) ~= "number" or moving_object_id ~= math.floor(moving_object_id)
        or moving_object_id < 0 or moving_object_id >= Collision.OBJECT_LIMIT then
        return failure("moving source object ID is outside $00..$13")
    end
    if type(moving_position) ~= "table" or not finite(moving_position.x)
        or not finite(moving_position.y) or not finite(moving_position.z) then
        return failure("moving source object position must be finite")
    end
    if type(targets) ~= "table" then return failure("source object collision requires candidates") end
    local by_object_id = {}
    for _, target in ipairs(targets) do
        if type(target) ~= "table" then return failure("source object candidate must be a record") end
        if target.active ~= false then
            local object_id = target.object_id
            if type(object_id) ~= "number" or object_id ~= math.floor(object_id)
                or object_id < Collision.FIRST_OBJECT_ID or object_id >= Collision.OBJECT_LIMIT then
                return failure("scanned source object ID is outside $07..$13")
            end
            if by_object_id[object_id] then
                return failure(string.format("source object $%02x appears more than once in collision candidates", object_id))
            end
            local position = target.position
            if type(position) ~= "table" or not finite(position.x) or not finite(position.y)
                or not finite(position.z) then
                return failure(string.format("source object $%02x has no finite collision position", object_id))
            end
            by_object_id[object_id] = target
        end
    end
    for object_id = Collision.FIRST_OBJECT_ID, Collision.OBJECT_LIMIT - 1 do
        local target = by_object_id[object_id]
        if object_id ~= moving_object_id and target
            and math.abs(target.position.x - moving_position.x) < Collision.OVERLAP_REACH
            and math.abs(target.position.z - moving_position.z) < Collision.OVERLAP_REACH then
            return { ok = true, overlaps = true, target = target, object_id = object_id }
        end
    end
    return { ok = true, overlaps = false }
end

return Collision
