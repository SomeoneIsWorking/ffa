local MagicDamage = {}
MagicDamage.MAX_CHARGE = 0x40

local function failure(message)
    return { ok = false, error = message }
end

local function byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

function MagicDamage.resolve(input)
    for _, key in ipairs({ "attack_power", "magic_defense", "attack_elements", "weapon_bonus_elements",
        "weakness_mask", "immunity_mask", "charge", "random_byte", "main_game_state" }) do
        if not input or not byte(input[key]) then return failure("magic damage " .. key .. " must be an unsigned byte") end
    end
    if input.charge > MagicDamage.MAX_CHARGE then return failure("magic damage charge exceeds $40") end
    local function overlaps(left, right)
        local bit = 1
        while bit <= 0x80 do
            if math.floor(left / bit) % 2 == 1 and math.floor(right / bit) % 2 == 1 then return true end
            bit = bit * 2
        end
        return false
    end
    if overlaps(input.attack_elements, input.immunity_mask) then
        return { ok = true, queued_damage = 0, elementally_immune = true, weakness_applied = false,
            adjusted_magic_defense = input.magic_defense, special_attack_power = input.attack_power,
            base_damage = 0, charge_contribution = 0, random_contribution = 0, full_will_doubled = false }
    end
    local weakness = overlaps(input.weapon_bonus_elements, input.weakness_mask)
    local defense = weakness and math.floor(input.magic_defense / 4) or input.magic_defense
    local special_power = input.main_game_state == 5 and math.floor(input.attack_power * 3 / 4)
        or input.attack_power
    local base = math.max(special_power - defense, 0)
    if base == 0 then
        return { ok = true, queued_damage = 0, elementally_immune = false, weakness_applied = weakness,
            adjusted_magic_defense = defense, special_attack_power = special_power, base_damage = 0,
            charge_contribution = 0, random_contribution = 0, full_will_doubled = false }
    end
    local doubled = input.charge == MagicDamage.MAX_CHARGE
    local charged_base = doubled and base * 2 or base
    local charge = math.floor(charged_base * input.charge / 0x40)
    local random = math.floor(charged_base * input.random_byte / 0x400)
    return { ok = true, queued_damage = charged_base + charge + random, elementally_immune = false,
        weakness_applied = weakness, adjusted_magic_defense = defense, special_attack_power = special_power,
        base_damage = charged_base, charge_contribution = charge, random_contribution = random,
        full_will_doubled = doubled }
end

return MagicDamage
