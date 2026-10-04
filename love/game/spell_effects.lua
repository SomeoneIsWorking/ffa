local PlayerStatus = require("love.game.player_status")

local SpellEffects = {}
SpellEffects.CURE_ID = 1
SpellEffects.HEAL_ID = 2
SpellEffects.MUTE_ID = 3
SpellEffects.SLEEP_ID = 4
SpellEffects.MUTE_MASK = 0x40
SpellEffects.SLEEP_MASK = 0x80

local function failure(message)
    return { ok = false, error = message }
end

local function is_u8(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function rotate_right(value)
    return math.floor(value / 2) + (value % 2) * 0x80
end

function SpellEffects.resolve(spell_id, definitions, wisdom, will_charge, random_byte)
    if type(definitions) ~= "table" or not definitions[spell_id] then
        return failure("spell ID " .. tostring(spell_id) .. " is not decoded")
    end
    local definition = definitions[spell_id]
    if spell_id == SpellEffects.HEAL_ID then
        return { ok = true, spell_id = spell_id, mana_cost = definition.mana_cost or 0, restore_hp = 0,
            clear_status_mask = PlayerStatus.CLEARABLE_MASK, consume_will = false, npc_status_mask = 0 }
    end
    if spell_id == SpellEffects.MUTE_ID or spell_id == SpellEffects.SLEEP_ID then
        local element = definition.element_mask or 0
        return { ok = true, spell_id = spell_id, mana_cost = definition.mana_cost or 0, restore_hp = 0,
            clear_status_mask = 0, consume_will = true,
            npc_status_mask = spell_id == SpellEffects.MUTE_ID and SpellEffects.MUTE_MASK or SpellEffects.SLEEP_MASK,
            npc_status_element = element, npc_status_duration_base = element }
    end
    if spell_id ~= SpellEffects.CURE_ID then return failure("spell ID " .. spell_id .. " has no ported native effect") end
    if not is_u8(wisdom) or not is_u8(will_charge) or will_charge > 0x40 or not is_u8(random_byte) then
        return failure("Cure spell inputs are outside their native byte ranges")
    end
    -- bank02 `doSpellOrItemEffect` $6fe5..$7009 divides the random byte by the spell record's
    -- element field and keeps the divisor register (divMod's `ld C, A`), then multiplies the Will
    -- factor by Wisdom and adds that register pair. The register's high byte is zeroed before the
    -- add, so neither the quotient nor the remainder reaches the heal: the addend is
    -- Wisdom * Will factor + the decoded divisor. Measured against the guest at 18/18 cases by
    -- tools/check_spell_effect_oracle.py, which reports the dividend, divisor and discarded pair.
    local divisor = definition.element_mask or 0
    if divisor <= 0 then return failure("Cure spell has no positive decoded divisor") end
    local quotient, remainder = math.floor(random_byte / divisor), random_byte % divisor
    local factor_input = (will_charge + 0x40) % 256
    factor_input = math.floor(factor_input / 16) + (factor_input % 16) * 16
    factor_input = rotate_right(factor_input)
    factor_input = rotate_right(factor_input)
    local will_factor = factor_input % 4
    return { ok = true, spell_id = spell_id, mana_cost = definition.mana_cost or 0,
        restore_hp = wisdom * will_factor + divisor, will_factor = will_factor, divisor = divisor,
        discarded_quotient = quotient, discarded_remainder = remainder,
        clear_status_mask = 0, consume_will = true, npc_status_mask = 0 }
end

return SpellEffects
