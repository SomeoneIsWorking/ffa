local Progression = {}
Progression.__index = Progression
Progression.MAX_EXPERIENCE = 999999
Progression.MIN_LEVEL = 1
Progression.MAX_LEVEL = 99
Progression.SCRIPT_FLAG_BYTES = 16

-- FFA numbers its 128 script flags from bit 7 downwards inside each byte, not from bit 0 upwards.
-- getScriptFlag (bank00 00:3602) computes `d = $7f - A`, takes the byte offset from `d >> 3` and the
-- bit index from `d & 7` -- both from the *complement* of the flag number. So flag 0 is bit 7 of
-- wScriptFlags ($d7c6) and flag 127 is bit 0 of wScriptFlags0F ($d7d5): the bit order within each byte
-- is reversed. Byte order is not reversed: flag 8 is the next byte up. Deriving the bit as
-- `7 - (index % 8)` is what makes a product flag index mean the same bit the guest means; getting this
-- wrong silently transposes every flag, which is invisible in a save round-trip because the bytes
-- round-trip either way.
local function script_flag_bit(index)
    return 2 ^ (7 - index % 8)
end

local function failure(message)
    return { ok = false, error = message }
end

local function is_integer(value)
    return type(value) == "number" and value == math.floor(value)
end

local function is_u8(value)
    return is_integer(value) and value >= 0 and value <= 0xFF
end

local function is_u16(value)
    return is_integer(value) and value >= 0 and value <= 0xFFFF
end

local function zero_flags()
    local flags = {}
    for index = 1, Progression.SCRIPT_FLAG_BYTES do
        flags[index] = 0
    end
    return flags
end

function Progression.new(level, experience, money)
    level, experience, money = level or 1, experience or 0, money or 50
    if not is_integer(level) or level < Progression.MIN_LEVEL or level > Progression.MAX_LEVEL then
        return nil, "level is outside 1..99"
    end
    if not is_integer(experience) or experience < 0 or experience > Progression.MAX_EXPERIENCE then
        return nil, "experience is outside 0..999999"
    end
    if not is_u16(money) then
        return nil, "money must be an unsigned 16-bit value"
    end
    return setmetatable({ level = level, experience = experience, money = money,
        script_flags = zero_flags() }, Progression)
end

function Progression:add_experience(amount)
    if not is_integer(amount) or amount < 0 or amount > Progression.MAX_EXPERIENCE then
        return failure("experience gain is invalid")
    end
    local previous = self.experience
    self.experience = math.min(self.experience + amount, Progression.MAX_EXPERIENCE)
    return { ok = true, gained = self.experience - previous, experience = self.experience }
end

-- subtractXP: $D3 takes at most what there is.
function Progression:take_experience(amount)
    if not is_integer(amount) or amount < 0 then return failure("experience loss is invalid") end
    local previous = self.experience
    self.experience = math.max(self.experience - amount, 0)
    return { ok = true, taken = previous - self.experience, experience = self.experience }
end

function Progression:set_level(level)
    if not is_integer(level) or level < Progression.MIN_LEVEL or level > Progression.MAX_LEVEL then
        return failure("level is outside 1..99")
    end
    self.level = level
    return { ok = true, level = level }
end

function Progression:add_money(amount)
    if not is_u16(amount) then
        return failure("money gain must be an unsigned 16-bit value")
    end
    local previous = self.money
    self.money = math.min(self.money + amount, 0xFFFF)
    return { ok = true, gained = self.money - previous, money = self.money }
end

function Progression:take_money(amount)
    if not is_u16(amount) then
        return failure("money cost must be an unsigned 16-bit value")
    end
    if amount > self.money then
        return failure("not enough money")
    end
    self.money = self.money - amount
    return { ok = true, spent = amount, money = self.money }
end

function Progression:set_script_flag(index, enabled)
    if not is_integer(index) or index < 0 or index >= 128 then
        return failure("script flag index must be in 0..127")
    end
    local byte_index, bit = math.floor(index / 8) + 1, script_flag_bit(index)
    local value = self.script_flags[byte_index]
    if enabled == false then
        if math.floor(value / bit) % 2 == 1 then self.script_flags[byte_index] = value - bit end
    elseif math.floor(value / bit) % 2 == 0 then self.script_flags[byte_index] = value + bit end
    return { ok = true, index = index, set = enabled ~= false }
end

-- setDirectionScriptFlags 00:3C24: script flags 1-4 take runScriptByIndex's A bits east, west, north, south.
function Progression:set_direction_flags(facing)
    for bit = 0, 3 do
        local set = self:set_script_flag(bit + 1, math.floor(facing / 2 ^ bit) % 2 == 1)
        if not set.ok then return set end
    end
    return { ok = true }
end

function Progression:get_script_flag(index)
    if not is_integer(index) or index < 0 or index >= 128 then
        return failure("script flag index is invalid")
    end
    local value = self.script_flags[math.floor(index / 8) + 1]
    return { ok = true, index = index, set = math.floor(value / script_flag_bit(index)) % 2 == 1 }
end

function Progression:snapshot()
    local flags = {}
    for index, value in ipairs(self.script_flags) do
        flags[index] = value
    end
    return { level = self.level, experience = self.experience, money = self.money, script_flags = flags }
end

function Progression:validate(snapshot)
    if type(snapshot) ~= "table" or not is_integer(snapshot.level) or snapshot.level < 1 or snapshot.level > 99
        or not is_integer(snapshot.experience) or snapshot.experience < 0 or snapshot.experience > Progression.MAX_EXPERIENCE
        or not is_u16(snapshot.money) or type(snapshot.script_flags) ~= "table"
        or #snapshot.script_flags ~= Progression.SCRIPT_FLAG_BYTES then
        return failure("progression snapshot is invalid")
    end
    for _, value in ipairs(snapshot.script_flags) do
        if not is_u8(value) then
            return failure("script flags are invalid")
        end
    end
    return { ok = true }
end

function Progression:restore(snapshot)
    local valid = self:validate(snapshot)
    if not valid.ok then return valid end
    self.level, self.experience, self.money = snapshot.level, snapshot.experience, snapshot.money
    self.script_flags = {}
    for index, value in ipairs(snapshot.script_flags) do
        self.script_flags[index] = value
    end
    return { ok = true, progression = self:snapshot() }
end

return Progression
