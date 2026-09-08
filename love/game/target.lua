local Target = {}
Target.__index = Target

local BYTE_FIELDS = {
    "behavior_delay", "movement_speed", "default_movement_speed", "damage_timer",
    "saved_speed", "pending_pose_selector", "action_counter", "status_flags",
    "collision_flags", "default_collision_flags", "current_behavior", "action_phase",
    "direction",
}

local function is_u8(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_u16(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFFFF
end

local function failure(message)
    return nil, message
end

function Target.new(values)
    values = values or {}
    if not is_u8(values.object_id) or values.object_id == 0xFF then
        return failure("native object ID must be an unsigned byte other than $ff")
    end
    if not is_u16(values.current_hp) or not is_u16(values.pending_damage) then
        return failure("target HP and pending damage must be unsigned 16-bit values")
    end
    for _, field in ipairs(BYTE_FIELDS) do
        if not is_u8(values[field]) then
            return failure("target " .. field .. " must be an unsigned byte")
        end
    end
    local target = setmetatable({}, Target)
    for key, value in pairs(values) do
        target[key] = value
    end
    target.active = values.active ~= false
    return target
end

function Target:clone()
    local copy = {}
    for key, value in pairs(self) do
        copy[key] = value
    end
    return setmetatable(copy, Target)
end

function Target:queue_damage(value)
    if not is_u16(value) or value >= 0x8000 then
        return false, "queued damage must fit the lower 15 bits"
    end
    self.pending_damage = value + 0x8000
    return true
end

function Target:has_marked_damage()
    return self.pending_damage >= 0x8000
end

function Target:apply_pending_damage()
    if not Target.has_marked_damage(self) then
        return { applied = false, damage = 0, remaining_hp = self.current_hp, defeated = self.current_hp == 0 }
    end
    local damage = self.pending_damage - 0x8000
    self.pending_damage = 0
    self.current_hp = math.max(self.current_hp - damage, 0)
    return {
        applied = true,
        damage = damage,
        remaining_hp = self.current_hp,
        defeated = self.current_hp == 0,
    }
end

function Target:tick_behavior_timer()
    if self.behavior_delay ~= 1 then
        self.behavior_delay = (self.behavior_delay - 1) % 256
        return { phase = "waiting", damage_applied = false, behavior_delay = self.behavior_delay }
    end
    self.behavior_delay = self.movement_speed
    return { phase = "ready", damage_applied = false, behavior_delay = self.behavior_delay }
end

return Target
