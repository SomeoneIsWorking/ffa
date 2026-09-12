local NpcCollisionAdapter = {}

NpcCollisionAdapter.ALTERNATE_ACTION_FIRST = 0xC4
NpcCollisionAdapter.ALTERNATE_ACTION_LAST = 0xDF
NpcCollisionAdapter.COLLISION_FIELD_HEIGHT = 15
NpcCollisionAdapter.COLLISION_FIELD_WIDTH = 19
NpcCollisionAdapter.ROOM_METATILE_HEIGHT = 8
NpcCollisionAdapter.ROOM_METATILE_WIDTH = 10
NpcCollisionAdapter.VOXEL_SIZE = 1 / 16

local PREFLIGHT_DELTAS = {
    { x = 4, z = 4 }, { x = 6, z = 6 }, { x = 4, z = -4 }, { x = 6, z = -6 },
    { x = 2, z = 0 }, { x = -2, z = 0 }, { x = 0, z = 2 }, { x = 0, z = -2 },
    { x = 4, z = 0 }, { x = -4, z = 0 }, { x = 0, z = 4 }, { x = 0, z = -4 },
    { x = 2, z = 2 }, { x = 2, z = -2 }, { x = -2, z = 2 }, { x = -2, z = -2 },
    { x = 8, z = 0 }, { x = -8, z = 0 }, { x = 0, z = 8 }, { x = 0, z = -8 },
    { x = 4, z = 4 }, { x = 4, z = -4 }, { x = -4, z = 4 }, { x = -4, z = -4 },
    { x = 6, z = 2 }, { x = 6, z = -2 }, { x = -6, z = 2 }, { x = -6, z = -2 },
    { x = 2, z = 6 }, { x = 2, z = -6 }, { x = -2, z = 6 }, { x = -2, z = -6 },
}

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function oriented_delta(delta, direction)
    if direction == 1 then
        return delta.x, delta.z
    elseif direction == 2 then
        return -delta.x, -delta.z
    elseif direction == 4 then
        return delta.z, -delta.x
    end
    return -delta.z, delta.x
end

function NpcCollisionAdapter.nearest_tile_8px(source)
    return {
        x = math.floor(source.x / 8) - 1,
        z = math.floor(source.y / 8) - 2,
    }
end

local function clamp_tile(value, extent)
    local byte = value % 256
    if byte < extent then
        return byte
    end
    return byte >= 128 and 0 or extent - 1
end

local function metatile_positions(probe)
    local collision_z = clamp_tile(probe.z + 1, 16)
    local collision_x = clamp_tile(probe.x, 20)
    return {
        { x = math.floor(collision_x / 2), z = math.floor(collision_z / 2) },
        { x = math.floor((collision_x + 1) / 2), z = math.floor(collision_z / 2) },
    }
end

local function validate(action, collision_flags, source, position, direction, floor_query)
    if not NpcCollisionAdapter.uses_preflight(action) then
        return "NPC collision preflight requires an action in $90-$9f, $b0-$bf, or $c4-$df"
    end
    if not is_byte(collision_flags) then
        return "NPC collision flags must be an unsigned byte"
    end
    if type(source) ~= "table" or not is_byte(source.x) or not is_byte(source.y) then
        return "NPC collision preflight source coordinates must be unsigned bytes"
    end
    if type(position) ~= "table" or not is_finite(position.x) or not is_finite(position.y)
        or not is_finite(position.z) or position.x < 0 or position.z < 0 then
        return "NPC collision preflight position must be finite and non-negative"
    end
    if direction ~= 1 and direction ~= 2 and direction ~= 4 and direction ~= 8 then
        return "NPC collision preflight direction must be one FFA direction mask"
    end
    if type(floor_query) ~= "function" then
        return "NPC collision preflight requires the authored floor query"
    end
    return nil
end

function NpcCollisionAdapter.is_action(action)
    return is_byte(action) and action >= NpcCollisionAdapter.ALTERNATE_ACTION_FIRST
        and action <= NpcCollisionAdapter.ALTERNATE_ACTION_LAST
end

function NpcCollisionAdapter.uses_preflight(action)
    return NpcCollisionAdapter.is_action(action)
        or (is_byte(action) and action >= 0x90 and action <= 0x9F)
        or (is_byte(action) and action >= 0xB0 and action <= 0xBF)
end

function NpcCollisionAdapter.preflight(action, collision_flags, source, position, direction, floor_query)
    local error_message = validate(action, collision_flags, source, position, direction, floor_query)
    if error_message then
        return failure(error_message)
    end
    local delta = PREFLIGHT_DELTAS[(action % 0x20) + 1]
    local nearest = NpcCollisionAdapter.nearest_tile_8px(source)
    local probe_x, probe_z = oriented_delta(delta, direction)
    probe_x = nearest.x + probe_x
    probe_z = nearest.z + probe_z
    local result = {
        ok = true,
        allowed = false,
        action = action,
        collision_flags = collision_flags,
        collision_mode = collision_flags % 8,
        nearest_8px = nearest,
        probe_8px = { x = probe_x, z = probe_z },
    }
    if probe_z < 0 or probe_z >= NpcCollisionAdapter.COLLISION_FIELD_HEIGHT
        or probe_x < 0 or probe_x >= NpcCollisionAdapter.COLLISION_FIELD_WIDTH then
        result.reason = "playfield_boundary"
        return result
    end
    local mode = result.collision_mode
    if mode == 0 then
        result.allowed = true
        result.reason = "no_collision_mode"
        return result
    elseif mode == 6 or mode == 7 then
        result.reason = "blocked_collision_mode"
        return result
    end
    local room_origin = {
        x = math.floor(position.x / NpcCollisionAdapter.ROOM_METATILE_WIDTH)
            * NpcCollisionAdapter.ROOM_METATILE_WIDTH,
        z = math.floor(position.z / NpcCollisionAdapter.ROOM_METATILE_HEIGHT)
            * NpcCollisionAdapter.ROOM_METATILE_HEIGHT,
    }
    result.room_origin = room_origin
    result.metatile_positions = metatile_positions(result.probe_8px)
    result.authored_metatile_positions = {}
    for _, metatile in ipairs(result.metatile_positions) do
        local tile_position = {
            x = room_origin.x + metatile.x + 0.5,
            y = position.y,
            z = room_origin.z + metatile.z + 0.5,
        }
        result.authored_metatile_positions[#result.authored_metatile_positions + 1] = tile_position
        local floor = floor_query(position, tile_position)
        if floor == nil then
            result.blocked_position = tile_position
            result.reason = "authored_floor_occupancy"
            return result
        end
        if not is_finite(floor) then
            return failure("NPC collision preflight floor must be finite or an obstruction")
        end
    end
    result.allowed = true
    result.reason = "authored_floor_occupancy"
    return result
end

function NpcCollisionAdapter.dispatch(action, phase, collision_flags, source, position, direction,
    floor_query)
    local error_message = validate(action, collision_flags, source, position, direction, floor_query)
    if error_message then
        return failure(error_message)
    end
    if type(phase) ~= "number" or phase ~= math.floor(phase) or phase < 0 or phase > 1 then
        return failure("alternate NPC action phase must select its movement pair or terminal byte")
    end
    if phase == 1 then
        return {
            ok = true, action = action, action_result = 0, complete = true,
            direction = direction, position = position, movement = "profile_complete",
            restore_collision_flags = true,
        }
    end
    local collision = NpcCollisionAdapter.preflight(action, collision_flags, source, position,
        direction, floor_query)
    if not collision.ok then
        return collision
    end
    if not collision.allowed then
        return {
            ok = true, action = action, action_result = 0, complete = true,
            direction = direction, position = position, movement = "preflight_blocked",
            collision_preflight = collision,
        }
    end
    local delta = PREFLIGHT_DELTAS[(action % 0x20) + 1]
    local delta_x, delta_z = oriented_delta({ x = delta.x * 8, z = delta.z * 8 }, direction)
    return {
        ok = true, action = action, action_result = 1, complete = false,
        direction = direction,
        position = {
            x = position.x + delta_x * NpcCollisionAdapter.VOXEL_SIZE,
            y = position.y,
            z = position.z + delta_z * NpcCollisionAdapter.VOXEL_SIZE,
        },
        movement = "alternate_gridless",
        source_delta = { x = delta_x, z = delta_z },
        collision_preflight = collision,
    }
end

return NpcCollisionAdapter
