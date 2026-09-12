local Placement = {}
Placement.VOXEL_SCALE = 1 / 16

local function failure(message)
    return { ok = false, error = message }
end

local function copy_slot(slot)
    local copy = {}
    for key, value in pairs(slot) do copy[key] = value end
    return copy
end

local function source_position(value)
    return type(value) == "table" and type(value.x) == "number" and type(value.y) == "number"
        and value.x >= 0 and value.x <= 0xFF and value.y >= 0 and value.y <= 0xFF
        and value.x == math.floor(value.x) and value.y == math.floor(value.y)
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function Placement.position(anchor, record)
    return { x = anchor.x + record.source_x_offset * Placement.VOXEL_SCALE,
        y = anchor.y, z = anchor.z + record.source_y_offset * Placement.VOXEL_SCALE }
end

function Placement.direction(record)
    return record.sprite_selector % 0x80
end

function Placement.place(slot, anchor, source_projector, collision_query)
    if type(slot) ~= "table" or type(slot.record) ~= "table" then
        return failure("attack record placement requires a slot record")
    end
    if type(anchor) ~= "table" or not finite(anchor.x) or not finite(anchor.y)
        or not finite(anchor.z) then
        return failure("attack record placement requires an authored anchor")
    end
    if type(source_projector) ~= "function" or type(collision_query) ~= "function" then
        return failure("attack record placement requires source and collision callbacks")
    end
    local source = source_projector(anchor)
    if not source_position(source) then
        return failure("attack record has no unsigned-byte source anchor")
    end
    local record = slot.record
    local candidate = { x = (source.x + record.source_x_offset) % 256,
        y = (source.y + record.source_y_offset) % 256 }
    local collision = collision_query(slot.collision_flags or 0, candidate, anchor)
    if type(collision) ~= "table" or collision.ok ~= true or type(collision.allowed) ~= "boolean" then
        return failure("attack record collision preflight returned an invalid result")
    end
    if not collision.allowed then return { ok = true, remove = true } end
    local next_slot = copy_slot(slot)
    next_slot.position = Placement.position(anchor, record)
    next_slot.runtime_position = candidate
    next_slot.direction = Placement.direction(record)
    next_slot.sprite_direction = record.sprite_selector
    return { ok = true, slot = next_slot }
end

return Placement
