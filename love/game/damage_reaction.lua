local CollisionDirection = require("love.game.collision_direction")

local DamageReaction = {}
DamageReaction.DAMAGE_TIMER = 0x3C
DamageReaction.REVERSE_THRESHOLD = 0x2C
DamageReaction.DAMAGE_SFX = 0x0D

local BYTE_FIELDS = {
    "collision_flags", "default_collision_flags", "current_behavior", "action_phase",
    "movement_speed", "saved_speed", "damage_timer", "direction",
}

local function is_u8(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_u16(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFFFF
end

local function copy(state)
    local next = {}
    for key, value in pairs(state) do
        next[key] = value
    end
    return next
end

local function validate(state)
    for _, field in ipairs(BYTE_FIELDS) do
        if not is_u8(state[field]) then
            return "NPC damage reaction " .. field .. " must be an unsigned byte"
        end
    end
    if not is_u16(state.pending_damage) then
        return "NPC damage reaction pending_damage must be an unsigned word"
    end
    return nil
end

local function result(state, snap_to_grid, apply_pending_damage, play_sfx)
    return {
        ok = true,
        state = state,
        snap_to_grid = snap_to_grid or false,
        apply_pending_damage = apply_pending_damage or false,
        play_sfx = play_sfx == nil and -1 or play_sfx,
    }
end

function DamageReaction.begin(state, collision_direction)
    local validation_error = validate(state)
    if validation_error then
        return { ok = false, error = validation_error }
    end
    if not is_u8(collision_direction) then
        return { ok = false, error = "NPC hit collision direction must be an unsigned byte" }
    end
    local next = copy(state)
    if next.collision_flags ~= 0xA9 then
        next.collision_flags = next.collision_flags % 16 + 0x10
    end
    next.damage_timer = DamageReaction.DAMAGE_TIMER
    local snap_to_grid = next.current_behavior < 0x20
    if snap_to_grid then
        next.current_behavior = 0
        next.action_phase = 0
        next.saved_speed = next.movement_speed
        next.movement_speed = 1
        next.direction = collision_direction
    end
    return result(next, snap_to_grid, false, DamageReaction.DAMAGE_SFX)
end

function DamageReaction.tick(state)
    local validation_error = validate(state)
    if validation_error then
        return { ok = false, error = validation_error }
    end
    local next = copy(state)
    local timer = next.damage_timer
    if timer == 0 then
        return result(next)
    end
    local speed = next.movement_speed
    local remaining = (timer - speed) % 256
    if timer == DamageReaction.REVERSE_THRESHOLD
        or (timer > DamageReaction.REVERSE_THRESHOLD and remaining < DamageReaction.REVERSE_THRESHOLD) then
        if next.saved_speed ~= 0 then
            next.movement_speed = next.saved_speed
            next.saved_speed = 0
        end
        next.direction = CollisionDirection.reverse(next.direction)
        next.damage_timer = remaining
        return result(next, false, next.pending_damage >= 0x8000)
    end
    if timer > DamageReaction.REVERSE_THRESHOLD and next.current_behavior == 0 then
        next.current_behavior = 5
    end
    if timer <= speed then
        next.damage_timer = 0
        next.collision_flags = next.collision_flags % 16
            + next.default_collision_flags - next.default_collision_flags % 16
        return result(next, false, next.pending_damage >= 0x8000)
    end
    next.damage_timer = remaining
    return result(next)
end

return DamageReaction
