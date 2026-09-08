local PlayerVitals = {}
PlayerVitals.__index = PlayerVitals

local function failure(message)
    return { ok = false, error = message }
end

local function is_u16(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFFFF
end

function PlayerVitals.new(current_hp, max_hp)
    current_hp, max_hp = current_hp or 19, max_hp or 19
    if not is_u16(current_hp) or not is_u16(max_hp) or current_hp > max_hp then
        return nil, "player HP values must be ordered unsigned 16-bit values"
    end
    return setmetatable({ current_hp = current_hp, max_hp = max_hp }, PlayerVitals)
end

function PlayerVitals:restore_health(amount)
    if not is_u16(amount) then return failure("restore amount must be an unsigned 16-bit value") end
    local previous = self.current_hp
    self.current_hp = math.min(self.current_hp + amount, self.max_hp)
    return { ok = true, amount = amount, restored = self.current_hp - previous,
        remaining_hp = self.current_hp }
end

function PlayerVitals:subtract_damage(amount)
    if not is_u16(amount) then return failure("damage must be an unsigned 16-bit value") end
    self.current_hp = math.max(self.current_hp - amount, 0)
    return { ok = true, damage = amount, remaining_hp = self.current_hp,
        defeated = self.current_hp == 0 }
end

function PlayerVitals:fill_to_max(max_hp)
    if not is_u16(max_hp) or max_hp > 999 then return failure("new player HP maximum is invalid") end
    self.max_hp, self.current_hp = max_hp, max_hp
    return { ok = true, max_hp = max_hp, current_hp = self.current_hp }
end

function PlayerVitals:snapshot()
    return { current_hp = self.current_hp, max_hp = self.max_hp }
end

function PlayerVitals:validate(snapshot)
    if type(snapshot) ~= "table" or not is_u16(snapshot.current_hp)
        or not is_u16(snapshot.max_hp) or snapshot.current_hp > snapshot.max_hp then
        return failure("player HP snapshot is invalid")
    end
    return { ok = true }
end

function PlayerVitals:restore(snapshot)
    local valid = self:validate(snapshot)
    if not valid.ok then return valid end
    self.current_hp, self.max_hp = snapshot.current_hp, snapshot.max_hp
    return { ok = true, vitals = self:snapshot() }
end

return PlayerVitals
