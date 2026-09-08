local WeaponDamage = {}

WeaponDamage.MAX_CHARGE = 0x40
WeaponDamage.CHARGE_DENOMINATOR = 0x40
WeaponDamage.RANDOM_DENOMINATOR = 0x400

local REQUIRED_INPUTS = {
    "attack_power", "physical_defense", "attack_elements", "weapon_bonus_elements",
    "weakness_mask", "immunity_mask", "charge", "random_byte",
}

local function is_integer(value)
    return type(value) == "number" and value == math.floor(value)
end

local function is_u8(value)
    return is_integer(value) and value >= 0 and value <= 0xFF
end

local function masks_overlap(first, second)
    local bit = 1
    while bit <= 0x80 do
        if math.floor(first / bit) % 2 == 1 and math.floor(second / bit) % 2 == 1 then
            return true
        end
        bit = bit * 2
    end
    return false
end

local function failure(message)
    return { ok = false, error = message }
end

local function validate(input)
    for _, key in ipairs(REQUIRED_INPUTS) do
        if input[key] == nil then
            return "weapon damage input is missing '" .. key .. "'"
        end
        if not is_u8(input[key]) then
            return key .. " must be an unsigned 8-bit value"
        end
    end
    if input.charge > WeaponDamage.MAX_CHARGE then
        return "charge must be in the evidenced range 0..$40"
    end
    return nil
end

local function result(queued_damage, immune, weakness_applied, defense, base, charge, random)
    return {
        ok = true,
        queued_damage = queued_damage,
        elementally_immune = immune,
        weakness_applied = weakness_applied,
        adjusted_physical_defense = defense,
        base_damage = base,
        charge_contribution = charge,
        random_contribution = random,
    }
end

-- Resolves one physical weapon hit into a scalar that another owner may queue.
-- This owner does not apply damage, choose AP, or generate random values.
function WeaponDamage.resolve(input)
    local validation_error = validate(input)
    if validation_error then
        return failure(validation_error)
    end

    if masks_overlap(input.attack_elements, input.immunity_mask) then
        return result(0, true, false, input.physical_defense, 0, 0, 0)
    end

    local weakness_applied = masks_overlap(input.weapon_bonus_elements, input.weakness_mask)
    local defense = weakness_applied and math.floor(input.physical_defense / 4)
        or input.physical_defense
    local base_damage = math.max(input.attack_power - defense, 0)
    if base_damage == 0 then
        return result(0, false, weakness_applied, defense, 0, 0, 0)
    end

    local charge = math.floor(base_damage * input.charge / WeaponDamage.CHARGE_DENOMINATOR)
    local random = math.floor(base_damage * input.random_byte / WeaponDamage.RANDOM_DENOMINATOR)
    return result(base_damage + charge + random, false, weakness_applied, defense,
        base_damage, charge, random)
end

return WeaponDamage
