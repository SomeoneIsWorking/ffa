local CollisionMode = require("love.game.object_collision_mode")
local MetatileAttributes = require("love.game.room_metatile_attributes")

local NpcCollisionAdapter = {}

NpcCollisionAdapter.ALTERNATE_ACTION_FIRST = 0xC4
NpcCollisionAdapter.ALTERNATE_ACTION_LAST = 0xDF
NpcCollisionAdapter.COLLISION_FIELD_HEIGHT = 15
NpcCollisionAdapter.COLLISION_FIELD_WIDTH = 19
NpcCollisionAdapter.ROOM_METATILE_HEIGHT = 8
NpcCollisionAdapter.ROOM_METATILE_WIDTH = 10
NpcCollisionAdapter.VOXEL_SIZE = 1 / 16

-- The signed probe records bank01 data_01_772f, one pair per wrapper argument masked to five bits,
-- read through call_01_7639 ($7639-$7646). call_01_7639 loads the first byte into D and the second
-- into E, and $54be-$54fc orients that pair with the object's direction byte, so the first byte is
-- the column (x) component and the second is the row (z) component.
local PREFLIGHT_DELTAS = {
    { x = 4, z = 4 }, { x = 6, z = 6 }, { x = 4, z = -4 }, { x = 6, z = -6 },
    { x = 2, z = 0 }, { x = -2, z = 0 }, { x = 0, z = 2 }, { x = 0, z = -2 },
    { x = 4, z = 0 }, { x = -4, z = 0 }, { x = 0, z = 4 }, { x = 0, z = -4 },
    { x = 2, z = 2 }, { x = 2, z = -2 }, { x = -2, z = 2 }, { x = -2, z = -2 },
    { x = 8, z = 0 }, { x = -8, z = 0 }, { x = 0, z = 8 }, { x = 0, z = -8 },
    { x = 4, z = 4 }, { x = 4, z = -4 }, { x = -4, z = 4 }, { x = -4, z = -4 },
    { x = 6, z = 2 }, { x = 6, z = -2 }, { x = 2, z = 6 }, { x = 2, z = -6 },
    { x = -6, z = 2 }, { x = -6, z = -2 }, { x = -2, z = 6 }, { x = -2, z = -6 },
}

-- wNpcRuntimeData+6, the byte bank03:$5517 stores once a preflight has passed. The four values are
-- the direction branches of call_03_5499: south $54c4, east $54d4, west $54e4, north $54f4. Each
-- branch then tests `bit 7, L` ($54c6/$54d6/$54e6/$54f6) on the byte the $54b1 `pop HL` put in L,
-- which is the record's second (z) byte, and loads the lateral form when that bit is set.
local RUNTIME_DIRECTION_BYTE = {
    [1] = { 0x81, 0x41 },
    [2] = { 0x42, 0x82 },
    [4] = { 0x14, 0x24 },
    [8] = { 0x28, 0x18 },
}

local function failure(message)
    return { ok = false, error = message }
end

-- bank03 $54b2-$54be: the probe offset and the runtime direction byte both come from the object's
-- direction, tested bit 0 east, bit 1 west, bit 2 north, anything else south. A direction byte may
-- hold two axis bits and the guest takes the lowest, so a diagonal mask probes and moves along it.
local function axis(direction)
    if direction % 2 == 1 then
        return 1
    elseif direction % 4 >= 2 then
        return 2
    elseif direction % 8 >= 4 then
        return 4
    end
    return 8
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function oriented_delta(delta, direction)
    local selected = axis(direction)
    if selected == 1 then
        return delta.x, delta.z
    elseif selected == 2 then
        return -delta.x, -delta.z
    elseif selected == 4 then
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

local function metatile_positions(probe)
    local collision_z = MetatileAttributes.clamp_tile(probe.z + 1, MetatileAttributes.TILE_ROWS)
    local collision_x = MetatileAttributes.clamp_tile(probe.x, MetatileAttributes.TILE_COLUMNS)
    return {
        { x = math.floor(collision_x / 2), z = math.floor(collision_z / 2) },
        { x = math.floor((collision_x + 1) / 2), z = math.floor(collision_z / 2) },
    }
end

local function validate(action, collision_flags, source, position, direction, floor_query)
    if not NpcCollisionAdapter.uses_preflight(action) then
        return "NPC collision preflight requires an action in $20-$3f, $44-$5f, $64-$7f, $90-$9f, $b0-$bf, or $c4-$df"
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
        or (is_byte(action) and (action >= 0x20 and action <= 0x3F or action >= 0x44 and action <= 0x5F
            or action >= 0x64 and action <= 0x7F))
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
        collision_mode = CollisionMode.of(collision_flags),
        nearest_8px = nearest,
        probe_8px = { x = probe_x, z = probe_z },
    }
    if probe_z < 0 or probe_z >= NpcCollisionAdapter.COLLISION_FIELD_HEIGHT
        or probe_x < 0 or probe_x >= NpcCollisionAdapter.COLLISION_FIELD_WIDTH then
        result.reason = "playfield_boundary"
        return result
    end
    local verdict = CollisionMode.verdict(collision_flags)
    if verdict ~= CollisionMode.WORLD then
        result.allowed = verdict == CollisionMode.FREE
        result.reason = verdict
        return result
    end
    -- An object on the line between two rooms is on the upper one's lower edge (love/game/playfield.lua).
    local room_origin = {
        x = math.floor(position.x / NpcCollisionAdapter.ROOM_METATILE_WIDTH)
            * NpcCollisionAdapter.ROOM_METATILE_WIDTH,
        z = math.max(0, math.ceil(position.z / NpcCollisionAdapter.ROOM_METATILE_HEIGHT) - 1)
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
    -- $5511-$5517 stores the runtime direction byte in the same pass that clears the collision
    -- flags' low nibble, so a passing preflight is the only writer and a blocked one leaves it.
    result.runtime_direction_byte = RUNTIME_DIRECTION_BYTE[axis(direction)][delta.z < 0 and 2 or 1]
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
