local NpcCollisionAdapter = require("love.game.npc_collision_adapter")
local EncodedProfiles = require("love.game.npc_object_jump_profiles")

local NpcObjectJump = {}
NpcObjectJump.VOXEL_SIZE = 1 / 16
NpcObjectJump.DIRECTION_EAST = 1
NpcObjectJump.DIRECTION_WEST = 2
NpcObjectJump.DIRECTION_NORTH = 4
NpcObjectJump.DIRECTION_SOUTH = 8

local function failure(message)
    return { ok = false, error = message }
end

local function is_finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function valid_direction(direction)
    return direction == NpcObjectJump.DIRECTION_EAST or direction == NpcObjectJump.DIRECTION_WEST
        or direction == NpcObjectJump.DIRECTION_NORTH or direction == NpcObjectJump.DIRECTION_SOUTH
end

local function decode(encoded)
    local profile = {}
    for token in encoded:gmatch("[^;]+") do
        if token == "T" then
            profile[#profile + 1] = { terminal = true }
        else
            local x, z = token:match("^(-?%d+),(-?%d+)$")
            assert(x and z, "malformed encoded NPC profile entry")
            profile[#profile + 1] = { x = tonumber(x), z = tonumber(z) }
        end
    end
    return profile
end

local profiles = {}
for argument, encoded in pairs(EncodedProfiles) do
    profiles[argument] = decode(encoded)
end

function NpcObjectJump.is_action(action)
    return type(action) == "number" and action == math.floor(action)
        and ((action >= 0x20 and action <= 0x3F) or (action >= 0x44 and action <= 0x5F))
end

function NpcObjectJump.profile_for_action(argument)
    if profiles[argument] then
        return profiles[argument]
    end
    if argument >= 0x70 and argument <= 0x7F then
        return profiles[argument - 0x20]
    end
    if argument >= 0x90 and argument <= 0x9F then
        return profiles[argument - 0x40]
    end
    return nil
end

function NpcObjectJump.oriented_delta(delta, direction)
    if direction == NpcObjectJump.DIRECTION_EAST then
        return delta.x, delta.z
    elseif direction == NpcObjectJump.DIRECTION_WEST then
        return -delta.x, -delta.z
    elseif direction == NpcObjectJump.DIRECTION_NORTH then
        return delta.z, -delta.x
    end
    return -delta.z, delta.x
end

function NpcObjectJump.step_profile(argument, phase, direction)
    local profile = NpcObjectJump.profile_for_action(argument)
    if not profile then
        return failure(string.format("profile argument $%02x is not backed by source data", argument))
    end
    if type(phase) ~= "number" or phase ~= math.floor(phase) or phase < 0 then
        return failure("NPC profile phase must be a non-negative integer")
    end
    if not valid_direction(direction) then
        return failure("NPC profile direction must be one of the FFA direction masks")
    end
    local entry = profile[phase + 1]
    if not entry then
        return failure(string.format("profile phase %d exceeds argument $%02x", phase, argument))
    end
    if entry.terminal then
        return { ok = true, complete = true, profile_argument = argument }
    end
    local delta_x, delta_z = NpcObjectJump.oriented_delta(entry, direction)
    return {
        ok = true,
        complete = false,
        profile_argument = argument,
        source_delta = { x = entry.x, z = entry.z },
        delta = { x = delta_x, z = delta_z },
    }
end

-- One tick of a gridless action (jr_03_5141 and jr_03_5241): the phase-zero preflight call_03_5499 settles whether
-- the object may go, and clears the low nibble of its collision flags, so the flight itself meets no tile
-- (moveGridlessObject 00:08D4 through noCollision 00:1909). `rise` is what the action takes off the object's Y.
function NpcObjectJump.fly(action, phase, direction, position, floor_query, context, rise)
    if type(position) ~= "table" or not is_finite(position.x) or not is_finite(position.y)
        or not is_finite(position.z) then
        return failure("NPC object-jump position must be finite")
    end
    if type(floor_query) ~= "function" then return failure("NPC object-jump requires the authored floor query") end
    if not valid_direction(direction) then return failure("NPC direction must be one of the FFA direction masks") end
    local preflight
    if phase == 0 then
        preflight = NpcCollisionAdapter.preflight(action, context.collision_flags, context.actor_source, position,
            direction, floor_query)
        if not preflight.ok then return preflight end
        if not preflight.allowed then
            return { ok = true, action = action, action_result = 0, complete = true, direction = direction,
                position = position, movement = "preflight_blocked", collision_preflight = preflight }
        end
    end
    local argument = action - 0x20
    local result = NpcObjectJump.dispatch_unobstructed_profile(argument, action, phase, direction, position)
    if not result.ok then return result end
    result.collision_preflight = preflight
    if result.complete then
        result.restore_collision_flags = true
        result.position = { x = position.x, y = floor_query(position, position) or position.y, z = position.z }
        return result
    end
    result.movement, result.rise = "object_jump", rise
    if rise then result.position.z = result.position.z - rise * NpcObjectJump.VOXEL_SIZE end
    return result
end

function NpcObjectJump.dispatch(action, phase, direction, position, floor_query, context)
    if not NpcObjectJump.is_action(action) then
        return failure("NPC action is not one of the ported $20-$3f or $44-$5f wrappers")
    end
    return NpcObjectJump.fly(action, phase, direction, position, floor_query, context)
end

function NpcObjectJump.dispatch_unobstructed_profile(argument, action, phase, direction, position)
    if type(action) ~= "number" or action < 0 or action > 0xFF or action ~= math.floor(action)
        or type(position) ~= "table" or not is_finite(position.x) or not is_finite(position.y)
        or not is_finite(position.z) then
        return failure("unobstructed NPC profile requires a byte action and finite position")
    end
    local step = NpcObjectJump.step_profile(argument, phase, direction)
    if not step.ok then
        return step
    end
    if step.complete then
        return {
            ok = true, action = action, action_result = 0, complete = true,
            direction = direction, position = position, movement = "profile_complete",
            profile_argument = argument,
        }
    end
    return {
        ok = true, action = action, action_result = phase + 1, complete = false,
        direction = direction,
        position = {
            x = position.x + step.delta.x * NpcObjectJump.VOXEL_SIZE,
            y = position.y,
            z = position.z + step.delta.z * NpcObjectJump.VOXEL_SIZE,
        },
        movement = "gridless_profile", source_delta = step.source_delta,
        profile_argument = argument,
    }
end

return NpcObjectJump
