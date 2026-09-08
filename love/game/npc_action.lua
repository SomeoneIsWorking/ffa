local NpcMotion = require("love.game.npc_motion")
local NpcCollisionAdapter = require("love.game.npc_collision_adapter")
local NpcObjectJump = require("love.game.npc_object_jump")
local NpcObjectJumpHandler = require("love.game.npc_object_jump_handler")
local NpcCadencedMotion = require("love.game.npc_cadenced_motion")
local NpcMeleeMotion = require("love.game.npc_melee_motion")

local NpcAction = {}

NpcAction.STEP_FORWARD = 0x04
NpcAction.SPAWN_PROJECTILE = 0x02
NpcAction.STEP_BACKWARD = 0x05
NpcAction.TURN_RIGHT = 0x06
NpcAction.TURN_LEFT = 0x07
NpcAction.REVERSE = 0x08
NpcAction.TURN_CLOCKWISE = 0x09
NpcAction.FACE_PLAYER_X = 0x0A
NpcAction.FACE_PLAYER_Z = 0x0B
NpcAction.FACE_AWAY_X = 0x0C
NpcAction.FACE_AWAY_Z = 0x0D
NpcAction.WALK_SPEED_4 = 0x0E
NpcAction.WALK_SPEED_DEFAULT = 0x0F
NpcAction.WALK_IN_PLACE_FIRST = 0x10
NpcAction.WALK_IN_PLACE_LAST = 0x15
NpcAction.PHYSICS_IDLE = 0x1B

local function failure(message)
    return { ok = false, error = message }
end

local function complete(direction, position)
    return { ok = true, action_result = 0, complete = true, direction = direction, position = position }
end

local function rotate_right(direction)
    if direction == 1 then return 8 end
    if direction == 2 then return 4 end
    if direction == 4 then return 1 end
    return 2
end

local function rotate_left(direction)
    if direction == 1 then return 4 end
    if direction == 2 then return 8 end
    if direction == 4 then return 2 end
    return 1
end

local function reverse(direction)
    if direction == 1 then return 2 end
    if direction == 2 then return 1 end
    if direction == 4 then return 8 end
    return 4
end

local function is_noop(action)
    return action == 0 or (action >= 0x16 and action <= 0x1A)
        or (action >= 0x40 and action <= 0x43)
        or (action >= 0x60 and action <= 0x63)
        or (action >= 0x80 and action <= 0x8F)
        or (action >= 0xA0 and action <= 0xAF)
        or (action >= 0xC0 and action <= 0xC3)
end

local function face_axis(position, context, horizontal, away)
    local actor = context.actor_source
    local player = context.player_source
    if type(actor) ~= "table" or type(player) ~= "table" then
        return failure("player-facing NPC action requires source actor/player coordinates")
    end
    local positive = horizontal and player.x > actor.x or player.y > actor.y
    if away then positive = not positive end
    if horizontal then
        return complete(positive and 1 or 2, position)
    end
    return complete(positive and 8 or 4, position)
end

local function walk_in_place(action, direction, phase, position, context)
    local speed = context.movement_speed
    if type(speed) ~= "number" or speed <= 0 then
        return failure("walk-in-place action requires a positive movement speed")
    end
    local duration = (action - 0x0F) * 0x1E
    local countdown = phase == 0 and math.ceil(duration / speed) or phase
    countdown = countdown - 1
    return {
        ok = true,
        action_result = countdown,
        complete = countdown == 0,
        direction = direction,
        position = position,
        movement = "walk_in_place",
        pending_pose_selector = countdown % 2,
    }
end

function NpcAction.dispatch(action, direction, phase, position, floor_query, context)
    context = context or {}
    if type(action) ~= "number" or action < 0 or action > 0xFF or action ~= math.floor(action)
        or type(direction) ~= "number" or type(phase) ~= "number" or type(position) ~= "table"
        or type(floor_query) ~= "function" then
        return failure("NPC action requires a byte action, direction, phase, position and floor query")
    end
    if is_noop(action) then return complete(direction, position) end
    if NpcObjectJump.is_action(action) then
        return NpcObjectJump.dispatch(action, phase, direction, position, floor_query)
    end
    if NpcObjectJumpHandler.is_action(action) then
        return NpcObjectJumpHandler.dispatch(action, phase, direction, position, floor_query)
    end
    if NpcCadencedMotion.is_action(action) then
        return NpcCadencedMotion.dispatch(action, phase, context.action_counter,
            context.movement_speed, context.collision_flags, direction, position,
            context.actor_source, floor_query)
    end
    if NpcMeleeMotion.is_action(action) then
        return NpcMeleeMotion.dispatch(action, phase, context.collision_flags, direction,
            position, context.actor_source, floor_query)
    end
    if NpcCollisionAdapter.is_action(action) then
        return NpcCollisionAdapter.dispatch(action, phase, context.collision_flags,
            context.actor_source, position, direction, floor_query)
    end
    if action == NpcAction.SPAWN_PROJECTILE then
        if type(context.projectile_type) ~= "number" or context.projectile_type < 0
            or context.projectile_type ~= math.floor(context.projectile_type)
            or context.projectile_type > 0xFF then
            return failure("projectile action requires the decoded NPC projectile type")
        end
        return { ok = true, action = action, action_result = 0, complete = true,
            direction = direction, position = position, projectile_spawn_request = true,
            projectile_type = context.projectile_type, owner_object_id = context.owner_object_id }
    end
    if action == NpcAction.STEP_FORWARD or action == NpcAction.STEP_BACKWARD then
        return NpcMotion.dispatch({ backward = action == NpcAction.STEP_BACKWARD, direction = direction,
            phase = phase, position = position, source = context.actor_source,
            object_speed = context.object_speed, collision_flags = context.collision_flags,
            floor_query = floor_query })
    end
    if action == NpcAction.TURN_RIGHT then return complete(rotate_right(direction), position) end
    if action == NpcAction.TURN_LEFT then return complete(rotate_left(direction), position) end
    if action == NpcAction.REVERSE then return complete(reverse(direction), position) end
    if action == NpcAction.TURN_CLOCKWISE then
        local next_phase = phase == 0 and 0x0B or phase - 1
        return { ok = true, action_result = next_phase, complete = next_phase == 0,
            direction = rotate_right(direction), position = position }
    end
    if action == NpcAction.FACE_PLAYER_X then return face_axis(position, context, true, false) end
    if action == NpcAction.FACE_PLAYER_Z then return face_axis(position, context, false, false) end
    if action == NpcAction.FACE_AWAY_X then return face_axis(position, context, true, true) end
    if action == NpcAction.FACE_AWAY_Z then return face_axis(position, context, false, true) end
    if action == NpcAction.WALK_SPEED_4 then
        return { ok = true, action_result = 0, complete = true, direction = direction,
            position = position, movement_speed = 4 }
    end
    if action == NpcAction.WALK_SPEED_DEFAULT then
        return { ok = true, action_result = 0, complete = true, direction = direction,
            position = position, movement_speed = context.default_movement_speed }
    end
    if action == NpcAction.PHYSICS_IDLE then
        return { ok = true, action_result = 0, complete = true, direction = direction,
            position = position, movement = "physics_idle" }
    end
    if action >= NpcAction.WALK_IN_PLACE_FIRST and action <= NpcAction.WALK_IN_PLACE_LAST then
        return walk_in_place(action, direction, phase, position, context)
    end
    if action >= 0x1C and action <= 0x1F then
        return complete(2 ^ (action - 0x1C), position)
    end
    return failure(string.format("action $%02x requires an unported FFA action subsystem", action))
end

return NpcAction
