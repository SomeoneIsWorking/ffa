local StatBuff = {}
StatBuff.__index = StatBuff
StatBuff.BASE_DURATION_TICKS = 0x258
StatBuff.WILL_DURATION_MULTIPLIER = 10
StatBuff.MAX_STAT = 0x63
local STAT_NAMES = { "stamina", "power", "wisdom", "will" }

local function failure(message)
    return { ok = false, error = message }
end

local function valid_stat(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= StatBuff.MAX_STAT
end

local function valid_stats(stats)
    if type(stats) ~= "table" then return false end
    for _, name in ipairs(STAT_NAMES) do if not valid_stat(stats[name]) then return false end end
    return true
end

function StatBuff.new()
    return setmetatable({ active = false, remaining_ticks = 0, expired_pending = false, backup = {} }, StatBuff)
end

function StatBuff:apply(stats, element_mask, bonus_mask, will_charge)
    if not valid_stats(stats) or type(element_mask) ~= "number" or element_mask ~= math.floor(element_mask)
        or element_mask < 0 or element_mask > 0xFF or type(bonus_mask) ~= "number"
        or bonus_mask ~= math.floor(bonus_mask) or bonus_mask < 0 or bonus_mask > 0xFF
        or type(will_charge) ~= "number" or will_charge ~= math.floor(will_charge)
        or will_charge < 0 or will_charge > 0x40 then
        return failure("stat-buff inputs are outside their native bounds")
    end
    if self.active then
        return { ok = true, applied = false, active = true, remaining_ticks = self.remaining_ticks }
    end
    self.backup = {}
    for _, name in ipairs(STAT_NAMES) do self.backup[name] = stats[name] end
    local bonuses = { math.floor(element_mask / 16), element_mask % 16,
        math.floor(bonus_mask / 16), bonus_mask % 16 }
    for index, name in ipairs(STAT_NAMES) do stats[name] = math.min(stats[name] + bonuses[index], StatBuff.MAX_STAT) end
    self.remaining_ticks = StatBuff.BASE_DURATION_TICKS + will_charge * StatBuff.WILL_DURATION_MULTIPLIER
    self.active, self.expired_pending = true, false
    return { ok = true, applied = true, active = true, remaining_ticks = self.remaining_ticks }
end

function StatBuff:advance()
    if not self.active then return { ok = true, expired_pending = false, active = false, remaining_ticks = 0 } end
    if self.expired_pending then return { ok = true, expired_pending = true, active = true, remaining_ticks = 0 } end
    self.remaining_ticks = self.remaining_ticks - 1
    if self.remaining_ticks > 0 then
        return { ok = true, expired_pending = false, active = true, remaining_ticks = self.remaining_ticks }
    end
    self.remaining_ticks, self.expired_pending = 0, true
    return { ok = true, expired_pending = true, active = true, remaining_ticks = 0 }
end

function StatBuff:clear(stats)
    if not valid_stats(stats) then return failure("stat-buff clear requires four bounded player stats") end
    if not self.active then return { ok = true, cleared = false, active = false, remaining_ticks = 0 } end
    if not valid_stats(self.backup) then return failure("active stat buff has no valid backup") end
    for _, name in ipairs(STAT_NAMES) do stats[name] = self.backup[name] end
    self.active, self.remaining_ticks, self.expired_pending, self.backup = false, 0, false, {}
    return { ok = true, cleared = true, active = false, remaining_ticks = 0 }
end

function StatBuff:expire(stats)
    if not self.active or not self.expired_pending then
        return { ok = true, expired = false, active = self.active, remaining_ticks = self.remaining_ticks }
    end
    local cleared = self:clear(stats)
    if not cleared.ok then return cleared end
    cleared.expired = true
    return cleared
end

function StatBuff:stats_for_save(stats)
    if not valid_stats(stats) then return failure("stat-buff save projection requires four bounded stats") end
    if self.active and not valid_stats(self.backup) then return failure("active stat buff has no valid save backup") end
    local source = self.active and self.backup or stats
    local result = {}
    for _, name in ipairs(STAT_NAMES) do result[name] = source[name] end
    return { ok = true, stats = result }
end

function StatBuff:reset()
    self.active, self.remaining_ticks, self.expired_pending, self.backup = false, 0, false, {}
end

return StatBuff
