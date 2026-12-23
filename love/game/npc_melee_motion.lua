local MotionTables = require("love.assets.npc_motion_tables")
local NpcCollisionAdapter = require("love.game.npc_collision_adapter")
local NpcObjectJump = require("love.game.npc_object_jump")

local MeleeMotion = {}
MeleeMotion.FIRST = 0xB0
MeleeMotion.LAST = 0xBF

local function failure(message)
    return { ok = false, error = message }
end

function MeleeMotion.is_action(action)
    return type(action) == "number" and action == math.floor(action)
        and action >= MeleeMotion.FIRST and action <= MeleeMotion.LAST
end

function MeleeMotion.dispatch(action, phase, collision_flags, direction, position, source, floor_query)
    if not MeleeMotion.is_action(action) then
        return failure("melee motion requires an action in $b0-$bf")
    end
    if type(phase) ~= "number" or phase ~= math.floor(phase) or phase < 0 or phase > 0xFF then
        return failure("melee motion phase must be an unsigned byte")
    end
    local result = { ok = true, action = action, direction = direction, position = position }
    if phase == 0 then
        local collision = NpcCollisionAdapter.preflight(action, collision_flags, source, position,
            direction, floor_query)
        if not collision.ok then
            return collision
        end
        result.collision_preflight = collision
        if not collision.allowed then
            result.action_result = 0
            result.complete = true
            result.coordinate_toggle_count = 0
            result.movement = "preflight_blocked"
            return result
        end
    end
    local profile = NpcObjectJump.dispatch_unobstructed_profile(action - 0x20, action, phase,
        direction, position)
    if not profile.ok then
        return profile
    end
    local next_phase = profile.action_result
    local pose_state = MotionTables.current().poses[next_phase + 1]
    if pose_state == nil then
        return failure(string.format("melee profile phase %d indexes past source pose table", next_phase))
    end
    result.action_result = next_phase
    result.complete = next_phase == 0
    result.restore_collision_flags = result.complete
    result.position = profile.position
    result.profile_step = profile
    result.pending_pose_selector = pose_state % 0x80
    result.coordinate_toggle_count = pose_state >= 0x80 and 1 or 0
    result.movement = "melee_gridless"
    return result
end

return MeleeMotion
