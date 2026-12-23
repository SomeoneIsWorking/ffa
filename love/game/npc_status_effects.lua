local NpcStatusEffects = {}
NpcStatusEffects.__index = NpcStatusEffects
NpcStatusEffects.MUTE = 0x40
NpcStatusEffects.SLEEP = 0x80
NpcStatusEffects.MAX_WILL_CHARGE = 0x40
NpcStatusEffects.WILL_DURATION_MULTIPLIER = 16

local function failure(message)
    return { ok = false, error = message }
end

local function is_u8(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function has_bit(value, bit)
    return math.floor(value / bit) % 2 == 1
end

local function set_bit(value, bit)
    return has_bit(value, bit) and value or value + bit
end

function NpcStatusEffects.new()
    return setmetatable({ mute_remaining_ticks = 0, sleep_remaining_ticks = 0 }, NpcStatusEffects)
end

function NpcStatusEffects:apply(status_mask, element_mask, duration_base, will_charge, targets)
    if status_mask ~= NpcStatusEffects.MUTE and status_mask ~= NpcStatusEffects.SLEEP
        or not is_u8(element_mask) or not is_u8(duration_base) or not is_u8(will_charge)
        or will_charge > NpcStatusEffects.MAX_WILL_CHARGE or type(targets) ~= "table" or #targets > 8 then
        return failure("NPC status inputs are outside their native bounds")
    end
    local affected = 0
    for _, target in ipairs(targets) do
        -- getNpcElementalImmunities 03:4AE3 reads the NPC's stat row.
        local immunity = type(target) == "table" and (target.stats or target).immunity_mask
        if not is_u8(immunity)
            or not is_u8(target.status_flags or 0) then
            return failure("NPC status target lacks bounded status and immunity masks")
        end
        local immune = false
        local bit = 1
        while bit <= 0x80 do
            if has_bit(element_mask, bit) and has_bit(immunity, bit) then immune = true end
            bit = bit * 2
        end
        if not immune then
            target.status_flags = set_bit(target.status_flags or 0, status_mask)
            affected = affected + 1
        end
    end
    local duration = duration_base + will_charge * NpcStatusEffects.WILL_DURATION_MULTIPLIER
    if status_mask == NpcStatusEffects.MUTE then self.mute_remaining_ticks = duration else self.sleep_remaining_ticks = duration end
    return { ok = true, status_mask = status_mask, affected = affected, remaining_ticks = duration }
end

function NpcStatusEffects:advance()
    local mute_expired, sleep_expired = self.mute_remaining_ticks == 1, self.sleep_remaining_ticks == 1
    self.mute_remaining_ticks = math.max(self.mute_remaining_ticks - 1, 0)
    self.sleep_remaining_ticks = math.max(self.sleep_remaining_ticks - 1, 0)
    return { ok = true, mute_expired = mute_expired, sleep_expired = sleep_expired,
        mute_remaining_ticks = self.mute_remaining_ticks, sleep_remaining_ticks = self.sleep_remaining_ticks }
end

function NpcStatusEffects:resolve_action(target, action)
    if type(target) ~= "table" or not is_u8(action) then return failure("NPC status action inputs are invalid") end
    local flags = target.status_flags or 0
    local sleeping = self.sleep_remaining_ticks > 0 and has_bit(flags, self.SLEEP)
    local muted = self.mute_remaining_ticks > 0 and has_bit(flags, self.MUTE)
    return { ok = true, suppressed = sleeping and action >= 4 or muted and action == 2,
        sleep = sleeping and action >= 4, mute = muted and action == 2, action = action }
end

function NpcStatusEffects:reset()
    self.mute_remaining_ticks, self.sleep_remaining_ticks = 0, 0
end

return NpcStatusEffects
