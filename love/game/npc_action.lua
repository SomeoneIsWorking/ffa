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

-- bank03 npcActionJumptable still holds 32 little-endian words for the action bytes the dispatch
-- table does not name, and none of their targets is a bank03 handler. They are declared as one
-- family so a byte that reaches one refuses with the entries it was left at.
NpcAction.UNDEFINED_FIRST = 0xE0
NpcAction.UNDEFINED_LAST = 0xFF
NpcAction.UNDEFINED_TABLE_FIRST = 0x4E15
NpcAction.UNDEFINED_TABLE_LAST = 0x4E54

-- bank03 npcActionJumptable ($4c55-$4e54) is the only place the 256 public actions are defined: one
-- 16-bit handler address per action byte. This list is that dispatch table's family decomposition.
-- Each entry names the family, the handler addresses its actions point at, and the love/game owner
-- that runs them; love/game/npc_action_family_selftest decodes the byte-identical ROM and proves
-- every entry against it, so a moved or renamed handler fails loudly instead of quietly drifting.
-- An entry with no owner is a family this product does not run, and dispatch refuses it by name and
-- by address rather than silently doing nothing.
--
-- `address` is the one handler every action of the family reaches, `addresses` gives each action its
-- own, `span` names the first and last address of a family whose actions reach full routines, and
-- `stride` is the four-byte `ld L, nn / jr` wrapper step that makes one action's address computable
-- from its neighbours.
local FAMILY_LIST = {
    { first = 0x00, last = 0x00, name = "ld_C_into_A", address = 0x4EB3,
        owner = "love.game.npc_action" },
    { first = 0x01, last = 0x01, name = "npcDeathAction", address = 0x4E7C },
    { first = 0x02, last = 0x02, name = "npcSpawnProjectileAction", address = 0x4EC9,
        owner = "love.game.npc_action" },
    { first = 0x03, last = 0x03, name = "call_03_4ef0", address = 0x4EF0 },
    { first = 0x04, last = 0x05, name = "npcStep", addresses = { [0x04] = 0x4F07, [0x05] = 0x4F1D },
        owner = "love.game.npc_motion" },
    { first = 0x06, last = 0x09, name = "npcTurn",
        addresses = { [0x06] = 0x4F4D, [0x07] = 0x4F5A, [0x08] = 0x4F67, [0x09] = 0x4F74 },
        owner = "love.game.npc_action" },
    { first = 0x0A, last = 0x0D, name = "npcFacePlayerOrAway",
        addresses = { [0x0A] = 0x4F88, [0x0B] = 0x4FA3, [0x0C] = 0x4FBE, [0x0D] = 0x4FD9 },
        owner = "love.game.npc_action" },
    { first = 0x0E, last = 0x0F, name = "npcWalkSpeed", addresses = { [0x0E] = 0x4FF4, [0x0F] = 0x4FFD },
        owner = "love.game.npc_action" },
    { first = 0x10, last = 0x15, name = "npcWalkInPlace",
        addresses = { [0x10] = 0x500D, [0x11] = 0x5019, [0x12] = 0x5025, [0x13] = 0x5031,
            [0x14] = 0x503D, [0x15] = 0x5049 },
        owner = "love.game.npc_action" },
    { first = 0x16, last = 0x1A, name = "ld_C_into_A", address = 0x4EB3,
        owner = "love.game.npc_action" },
    { first = 0x1B, last = 0x1B, name = "call_03_4eb5", address = 0x4EB5,
        owner = "love.game.npc_action" },
    { first = 0x1C, last = 0x1F, name = "npcFaceCardinal",
        addresses = { [0x1C] = 0x5055, [0x1D] = 0x505F, [0x1E] = 0x5069, [0x1F] = 0x5073 },
        owner = "love.game.npc_action" },
    { first = 0x20, last = 0x3F, name = "call_03_507d..call_03_513d", span = { 0x507D, 0x513D },
        owner = "love.game.npc_object_jump" },
    { first = 0x40, last = 0x43, name = "ld_C_into_A", address = 0x4EB3,
        owner = "love.game.npc_action" },
    { first = 0x44, last = 0x5F, name = "call_03_5151..call_03_51bd", span = { 0x5151, 0x51BD }, stride = 4,
        owner = "love.game.npc_object_jump" },
    { first = 0x60, last = 0x63, name = "ld_C_into_A", address = 0x4EB3,
        owner = "love.game.npc_action" },
    { first = 0x64, last = 0x6F, name = "call_03_51d1..call_03_51fd", span = { 0x51D1, 0x51FD }, stride = 4,
        owner = "love.game.npc_object_jump_handler" },
    { first = 0x70, last = 0x7F, name = "call_03_5201..call_03_523d", span = { 0x5201, 0x523D }, stride = 4,
        owner = "love.game.npc_object_jump_handler" },
    { first = 0x80, last = 0x8F, name = "ld_C_into_A", address = 0x4EB3,
        owner = "love.game.npc_action" },
    { first = 0x90, last = 0x9F, name = "cadenced_motion", span = { 0x5264, 0x52A0 }, stride = 4,
        owner = "love.game.npc_cadenced_motion" },
    { first = 0xA0, last = 0xAF, name = "ld_C_into_A", address = 0x4EB3,
        owner = "love.game.npc_action" },
    { first = 0xB0, last = 0xBF, name = "melee_motion", span = { 0x5377, 0x53B3 }, stride = 4,
        owner = "love.game.npc_melee_motion" },
    { first = 0xC0, last = 0xC3, name = "ld_C_into_A", address = 0x4EB3,
        owner = "love.game.npc_action" },
    { first = 0xC4, last = 0xDF, name = "alternate_motion", span = { 0x5419, 0x5485 }, stride = 4,
        owner = "love.game.npc_collision_adapter" },
}

NpcAction.FAMILIES = FAMILY_LIST

local FAMILIES_BY_ACTION = {}
for _, family in ipairs(FAMILY_LIST) do
    for action = family.first, family.last do
        FAMILIES_BY_ACTION[action] = family
    end
end

local UNDEFINED_FAMILY = {
    first = NpcAction.UNDEFINED_FIRST,
    last = NpcAction.UNDEFINED_LAST,
    name = "undefined_dispatch_row",
    span = { NpcAction.UNDEFINED_TABLE_FIRST, NpcAction.UNDEFINED_TABLE_LAST },
    owner = nil,
}

-- The action byte -> the source dispatch family that owns it.
function NpcAction.family(action)
    if type(action) ~= "number" or action ~= math.floor(action) or action < 0 or action > 0xFF then
        return nil
    end
    return FAMILIES_BY_ACTION[action] or UNDEFINED_FAMILY
end

-- The handler address bank03 npcActionJumptable holds for one action, when the family declares it
-- exactly: either the per-action address, or the family's first address advanced by its wrapper
-- stride. Returns nil for a family whose actions reach full routines at irregular addresses.
function NpcAction.address(action)
    local family = NpcAction.family(action)
    if not family then return nil end
    if family.addresses then
        return family.addresses[action]
    end
    if family.address then
        return family.address
    end
    if family.stride and family.span then
        return family.span[1] + (action - family.first) * family.stride
    end
    return nil
end

-- The refusal the terminal dispatch path and every caller of this table share, so an unported
-- family always names itself and its bank03 address instead of reporting a bare action byte.
function NpcAction.label(action)
    local family = NpcAction.family(action)
    if family == UNDEFINED_FAMILY then
        return string.format("action $%02x (undefined bank03 npcActionJumptable entries $%04x-$%04x)",
            action, NpcAction.UNDEFINED_TABLE_FIRST, NpcAction.UNDEFINED_TABLE_LAST)
    end
    local address = NpcAction.address(action)
    if address then
        return string.format("action $%02x (FFA %s family, bank03 $%04x)", action, family.name, address)
    end
    return string.format("action $%02x (FFA %s family, bank03 $%04x-$%04x)", action, family.name,
        family.span[1], family.span[2])
end

function NpcAction.unported_message(action)
    return NpcAction.label(action) .. " has no ported FFA action subsystem"
end

-- The distinct source families a set of action bytes reaches, in dispatch-table order.
function NpcAction.families_for(actions)
    local seen = {}
    for _, action in ipairs(actions or {}) do
        local family = NpcAction.family(action)
        if family then
            seen[family.name] = family
        end
    end
    local ordered = {}
    for _, family in ipairs(FAMILY_LIST) do
        if seen[family.name] then
            ordered[#ordered + 1] = family
        end
    end
    if seen[UNDEFINED_FAMILY.name] then
        ordered[#ordered + 1] = UNDEFINED_FAMILY
    end
    return ordered
end

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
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

-- bank03 ld_C_into_A ($4eb3-$4eb4) is `ld A, C / ret`, so every action byte routed to that handler
-- returns the action phase untouched: a fresh selection has phase zero and completes, and a phase the
-- record already held comes back unchanged instead of being cleared. The family table is the only
-- place that routing is listed.
local function pass_through(action, direction, position, phase)
    return { ok = true, action_result = phase, complete = phase == 0, direction = direction,
        position = position, movement = NpcAction.family(action).name }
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
    if NpcAction.family(action).name == "ld_C_into_A" then
        return pass_through(action, direction, position, phase)
    end
    if NpcObjectJump.is_action(action) then
        return NpcObjectJump.dispatch(action, phase, direction, position, floor_query, context)
    end
    if NpcObjectJumpHandler.is_action(action) then
        return NpcObjectJumpHandler.dispatch(action, phase, direction, position, floor_query, context)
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
            direction = direction, position = position,
            -- spawnProjectile 09:4239 makes nothing of type $FF, which most creatures have.
            projectile_spawn_request = context.projectile_type ~= 0xFF or nil,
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
        -- bank03 npcWalkSpeedDefault ($4ffd-$500c) reads the NPC's stat-table pointer out of runtime
        -- +$10 and writes that record's first byte to runtime +2, the mutable movement speed. The
        -- decoded value is the NPC's own immutable default, so a context that cannot supply it is a
        -- missing decode rather than a movement the guest would skip: refuse instead of reporting a
        -- result with no speed, which the actor would read as "keep the previous speed".
        if not is_byte(context.default_movement_speed) then
            return failure(string.format(
                "%s requires the decoded stat-row speed byte; the context supplied %s",
                NpcAction.label(action),
                context.default_movement_speed == nil and "no value"
                    or string.format("a non-byte %s", tostring(context.default_movement_speed))))
        end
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
    return failure(NpcAction.unported_message(action))
end

return NpcAction
