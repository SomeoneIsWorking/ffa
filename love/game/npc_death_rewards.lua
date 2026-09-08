local NpcDeathRewards = {}
NpcDeathRewards.__index = NpcDeathRewards

local function failure(message)
    return { ok = false, error = message }
end

local function is_u8(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function with_random_bonus(base, random_byte)
    return base + math.floor(base * random_byte / 2048)
end

function NpcDeathRewards.new(progression, random_state)
    return setmetatable({ progression = progression, random_state = random_state }, NpcDeathRewards)
end

function NpcDeathRewards:apply(death)
    if not self.progression or not self.progression.add_experience or not self.progression.add_money then
        return failure("NPC death rewards require the native progression owner")
    end
    if not self.random_state or not self.random_state.next_byte then
        return failure("NPC death rewards require the native FFA random owner")
    end
    for _, key in ipairs({ "object_id", "actor_id", "collision_flags", "experience", "gold" }) do
        if type(death) ~= "table" or not is_u8(death[key]) then
            return failure("NPC death reward fields must be unsigned bytes")
        end
    end
    local collision_class = death.collision_flags - death.collision_flags % 16
    if collision_class ~= 0x10 and collision_class ~= 0x90 then
        return { ok = true, eligible = false, object_id = death.object_id, actor_id = death.actor_id,
            xp_gained = 0, gold_gained = 0 }
    end
    local random_values = {}
    for index = 1, 3 do
        local value = self.random_state:next_byte()
        if not is_u8(value) then
            return failure("NPC death reward random sequence produced a non-byte value")
        end
        random_values[index] = value
    end
    local xp_award = with_random_bonus(death.experience, random_values[1])
    local gold_award = with_random_bonus(death.gold, random_values[2])
    local xp_result = self.progression:add_experience(xp_award)
    if not xp_result.ok then return xp_result end
    local gold_result = self.progression:add_money(gold_award)
    if not gold_result.ok then return gold_result end
    return {
        ok = true, eligible = true, object_id = death.object_id, actor_id = death.actor_id,
        base_xp = death.experience, base_gold = death.gold, xp_random = random_values[1],
        gold_random = random_values[2], drop_random = random_values[3], xp_award = xp_award,
        gold_award = gold_award, xp_gained = xp_result.gained, gold_gained = gold_result.gained,
        drop_roll_hit = random_values[3] % 8 == 0,
    }
end

return NpcDeathRewards
