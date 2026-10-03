local NpcMotion = {}
NpcMotion.VOXEL_SIZE = 1 / 16

local function is_u8(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function has_bit(value, bit)
    return math.floor(value / bit) % 2 == 1
end

local function axis(direction)
    if has_bit(direction, 1) then
        return 1
    elseif has_bit(direction, 2) then
        return 2
    elseif has_bit(direction, 4) then
        return 4
    end
    return 8
end

local function reverse_axis(direction)
    local selected = axis(direction)
    if selected == 1 then
        return 2
    elseif selected == 2 then
        return 1
    elseif selected == 4 then
        return 8
    end
    return 4
end

-- bank00 processPhysicsForObject ($06fc/$073f/$0774/$77ab) decomposes the direction byte with the
-- same bit order axis() uses, so a mask holding two axis bits steps along the lower one. Testing the
-- raw mask against the cardinals instead sends a diagonal mask down the south branch.
local function vector(direction)
    local selected = axis(direction)
    if selected == 1 then
        return 1, 0
    elseif selected == 2 then
        return -1, 0
    elseif selected == 4 then
        return 0, -1
    end
    return 0, 1
end

local function boundary_mask(source, flags)
    local extended = has_bit(flags, 0x40)
    local y = (source.y + 0x38) % 256
    local x = (source.x + 0x30) % 256
    local vertical = has_bit(y, 0x80) and 8 or 4
    local horizontal = has_bit(x, 0x80) and 1 or 2
    local dy
    if vertical == 4 then
        dy = (y - (extended and 0x40 or 0x48)) % 256
    else
        dy = ((extended and 0xC0 or 0xB8) - y) % 256
    end
    local dx
    if horizontal == 1 then
        dx = ((extended and 0xD0 or 0xC8) - x) % 256
    else
        dx = (x - (extended and 0x30 or 0x38)) % 256
    end
    if has_bit(dx, 0x80) or has_bit(dy, 0x80) then
        return 0
    end
    return (dy == 0 and vertical or 0) + (dx == 0 and horizontal or 0)
end

local function failure(message)
    return { ok = false, error = message }
end

-- Port of the source forward/backward step and moveObject completion edge. The injected
-- floor_query is the authored-world boundary; source tile collision remains a separate owner.
function NpcMotion.dispatch(input)
    if type(input) ~= "table" then
        return failure("NPC step input must be a table")
    end
    local direction = input.direction
    local phase = input.phase
    local position = input.position
    local source = input.source
    if not is_u8(direction) or direction < 1 or direction > 15
        or not is_u8(phase) or type(position) ~= "table"
        or not is_finite(position.x) or not is_finite(position.y) or not is_finite(position.z) then
        return failure("NPC step requires a direction mask, byte phase and finite position")
    end
    if type(source) ~= "table" or not is_u8(source.x) or not is_u8(source.y) then
        return failure("NPC step requires source coordinate bytes")
    end
    if not is_u8(input.object_speed) or not is_u8(input.collision_flags)
        or type(input.floor_query) ~= "function" then
        return failure("NPC step requires explicit unsigned object speed, collision flags and floor query")
    end
    local result = {
        ok = true,
        action_result = 0,
        complete = phase == 2,
        direction = direction,
        position = { x = position.x, y = position.y, z = position.z },
        source_pixels = { x = source.x, y = source.y },
        movement = "step_complete",
        preserve_object_direction = phase == 2,
    }
    if phase == 2 then
        return result
    end

    local moving = input.backward and phase == 0 and reverse_axis(direction) or direction
    local moving_axis = axis(moving)
    local raw_direction = (input.backward and 0xB0 or 0x90) + moving
    local stopped = false
    if has_bit(boundary_mask(source, input.collision_flags), moving_axis) then
        stopped = true
        raw_direction = moving
        result.movement = "playfield_boundary"
    else
        local delta_x, delta_z = vector(moving)
        delta_x = delta_x * input.object_speed
        delta_z = delta_z * input.object_speed
        local destination = {
            x = (source.x + delta_x) % 256,
            y = (source.y + delta_z) % 256,
        }
        local authored_destination = {
            x = position.x + delta_x * NpcMotion.VOXEL_SIZE,
            y = position.y,
            z = position.z + delta_z * NpcMotion.VOXEL_SIZE,
        }
        -- bank00 $0749-$0752 and its three sibling branches consult the authored occupancy gate only from
        -- an 8-pixel-aligned position, exactly like getObjectPositionAndCollisionInfo's own alignment
        -- gate. An unaligned step therefore cannot be blocked by authored geometry, and querying it
        -- anyway both invents an obstruction and costs a collision call the guest never makes.
        local destination_floor
        if source.x % 8 == 0 and source.y % 8 == 0 then
            destination_floor = input.floor_query(position, authored_destination)
        else
            destination_floor = position.y
        end
        if destination_floor == nil then
            stopped = true
            result.movement = "authored_obstruction"
        elseif not is_finite(destination_floor) then
            return failure("NPC step authored floor must be finite or an explicit obstruction")
        else
            result.source_pixels = destination
            authored_destination.y = destination_floor
            result.position = authored_destination
            stopped = destination.x % 8 == 0 and destination.y % 8 == 0
            result.movement = stopped and "grid_complete"
                or (input.backward and "backward" or "forward")
        end
        if stopped then
            raw_direction = raw_direction % 128
        end
    end
    if stopped and input.backward then
        moving = reverse_axis(moving)
        raw_direction = moving
    end
    result.direction = moving
    result.object_direction_byte = raw_direction
    result.action_result = stopped and 2 or 1
    return result
end

return NpcMotion
