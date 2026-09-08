local PlayerMana = {}
PlayerMana.__index = PlayerMana

local function failure(message)
    return { ok = false, error = message }
end

local function is_u16(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFFFF
end

function PlayerMana.new(current_mana, max_mana)
    current_mana, max_mana = current_mana or 6, max_mana or 6
    if not is_u16(current_mana) or not is_u16(max_mana) or current_mana > max_mana then
        return nil, "player mana values must be ordered unsigned 16-bit values"
    end
    return setmetatable({ current_mana = current_mana, max_mana = max_mana }, PlayerMana)
end

function PlayerMana:restore(amount)
    if not is_u16(amount) then return failure("mana restore amount must be an unsigned 16-bit value") end
    local previous = self.current_mana
    self.current_mana = math.min(self.current_mana + amount, self.max_mana)
    return { ok = true, amount = amount, restored = self.current_mana - previous,
        remaining_mana = self.current_mana }
end

function PlayerMana:can_spend(amount)
    return is_u16(amount) and amount <= self.current_mana
end

function PlayerMana:spend(amount)
    if not self:can_spend(amount) then return false end
    self.current_mana = self.current_mana - amount
    return true
end

function PlayerMana:fill_to_max(max_mana)
    if not is_u16(max_mana) or max_mana > 99 then return failure("new player mana maximum is invalid") end
    self.max_mana, self.current_mana = max_mana, max_mana
    return { ok = true, max_mana = max_mana, current_mana = self.current_mana }
end

function PlayerMana:snapshot()
    return { current_mana = self.current_mana, max_mana = self.max_mana }
end

function PlayerMana:validate(snapshot)
    if type(snapshot) ~= "table" or not is_u16(snapshot.current_mana)
        or not is_u16(snapshot.max_mana) or snapshot.current_mana > snapshot.max_mana then
        return failure("player mana snapshot is invalid")
    end
    return { ok = true }
end

function PlayerMana:restore_snapshot(snapshot)
    local valid = self:validate(snapshot)
    if not valid.ok then return valid end
    self.current_mana, self.max_mana = snapshot.current_mana, snapshot.max_mana
    return { ok = true, mana = self:snapshot() }
end

return PlayerMana
