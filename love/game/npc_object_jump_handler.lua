local NpcObjectJump = require("love.game.npc_object_jump")

local Handler = {}
Handler.FIRST = 0x64
Handler.LAST = 0x7F
Handler.VOXEL_SIZE = 1 / 16

local SECONDARY_792F = {} -- taken out of the history: it was the ROM's
local SECONDARY_7941 = {} -- taken out of the history: it was the ROM's
local SECONDARY_795A = {} -- taken out of the history: it was the ROM's

local function failure(message)
    return { ok = false, error = message }
end

local function secondary_profile(profile_index)
    local low = profile_index % 0x20
    if low >= 4 and low <= 7 then
        return SECONDARY_792F
    elseif low >= 8 and low <= 15 then
        return SECONDARY_7941
    end
    return SECONDARY_795A
end

function Handler.is_action(action)
    return type(action) == "number" and action == math.floor(action)
        and action >= Handler.FIRST and action <= Handler.LAST
end

function Handler.dispatch(action, phase, direction, position, floor_query)
    if not Handler.is_action(action) then
        return failure("NPC action is not one of the ported $64-$7f objectJumpHandler actions")
    end
    if type(phase) ~= "number" or phase ~= math.floor(phase) or phase < 0 then
        return failure("NPC objectJumpHandler phase must be non-negative")
    end
    if type(position) ~= "table" or type(floor_query) ~= "function" then
        return failure("NPC objectJumpHandler requires a position and authored floor query")
    end
    local profile_index = action - 0x20
    local base_profile = NpcObjectJump.profile_for_action(profile_index)
    if not base_profile then
        return failure(string.format("objectJumpHandler has no base profile for action $%02x", action))
    end
    local secondary = secondary_profile(profile_index)
    local base = base_profile[phase + 1]
    local secondary_value = secondary[phase + 1]
    if not base or not secondary_value then
        return failure(string.format("objectJumpHandler phase %d exceeds action $%02x", phase, action))
    end
    if base.terminal or secondary_value == 0x80 then
        return {
            ok = true, action = action, action_result = 0, complete = true,
            direction = direction, position = position, movement = "profile_complete",
            restore_collision_flags = true,
        }
    end
    local delta_x, delta_z = NpcObjectJump.oriented_delta(base, direction)
    delta_z = delta_z - secondary_value
    local destination = {
        x = position.x + delta_x * Handler.VOXEL_SIZE,
        y = position.y,
        z = position.z + delta_z * Handler.VOXEL_SIZE,
    }
    local floor = floor_query(position, destination)
    if floor == nil then
        return {
            ok = true, action = action, action_result = phase + 1, complete = false,
            direction = direction, position = position, movement = "blocked",
        }
    end
    if type(floor) ~= "number" or floor ~= floor or math.abs(floor) == math.huge then
        return failure("NPC objectJumpHandler floor must be finite or an explicit obstruction")
    end
    destination.y = floor
    return {
        ok = true, action = action, action_result = phase + 1, complete = false,
        direction = direction, position = destination, movement = "object_jump_handler",
        source_delta = { x = delta_x, z = delta_z },
    }
end

return Handler
