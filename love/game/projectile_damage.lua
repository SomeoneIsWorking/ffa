local PlayerHitDamage = require("love.game.player_hit_damage")

local ProjectileDamage = {}

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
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

function ProjectileDamage.resolve(power, element, status_effect, player_defense,
    elemental_resistances, random_byte)
    for _, value in ipairs({ power, element, status_effect, player_defense,
        elemental_resistances, random_byte }) do
        if not is_byte(value) then
            return { ok = false, error = "projectile damage inputs must be unsigned bytes" }
        end
    end
    local resisted = element ~= 0 and masks_overlap(elemental_resistances, element)
    local effective_power = resisted and power - math.floor(power / 4) or power
    local hit = PlayerHitDamage.resolve(effective_power, player_defense, random_byte)
    if not hit.ok then
        return hit
    end
    hit.raw_power = power
    hit.effective_power = effective_power
    hit.element = element
    hit.status_effect = status_effect
    hit.element_resisted = resisted
    return hit
end

return ProjectileDamage
