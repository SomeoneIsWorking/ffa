local PlayerHitDamage = {}

PlayerHitDamage.DAMAGE_TIMER = 0x3C

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

function PlayerHitDamage.resolve(power, player_defense, random_byte)
    if not is_byte(power) or not is_byte(player_defense) or not is_byte(random_byte) then
        return { ok = false, error = "playerHit inputs must be unsigned bytes" }
    end
    local base_damage = math.max(power - player_defense, 0) + 1
    local random_contribution = math.floor(base_damage * random_byte / 0x400)
    return {
        ok = true,
        base_damage = base_damage,
        random_contribution = random_contribution,
        damage = base_damage + random_contribution,
        damage_timer = PlayerHitDamage.DAMAGE_TIMER,
    }
end

return PlayerHitDamage
