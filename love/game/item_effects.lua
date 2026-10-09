local ItemEffects = {}
ItemEffects.CURE_FAMILY_IDS = { [9] = true, [10] = true, [11] = true, [12] = true, [13] = true, [29] = true }
ItemEffects.HEAL_STATUS_IDS = { [14] = true, [15] = true, [16] = true, [17] = true, [18] = true }
ItemEffects.CRYSTAL_ID = 0x32
ItemEffects.LIGHT_IDS = { [0x38] = true, [0x39] = true }
ItemEffects.STAT_BUFF_IDS = { [0x34] = true, [0x35] = true, [0x36] = true, [0x37] = true }
ItemEffects.MUTE_ID = 0x13
ItemEffects.SLEEP_ID = 0x14
ItemEffects.MUTE_MASK = 0x40
ItemEffects.SLEEP_MASK = 0x80

local function failure(message)
    return { ok = false, error = message }
end

function ItemEffects.resolve_consumable(item_id, definitions)
    if type(item_id) ~= "number" or item_id ~= math.floor(item_id)
        or type(definitions) ~= "table" or not definitions[item_id] then
        return failure("item ID " .. tostring(item_id) .. " is not decoded")
    end
    if ItemEffects.LIGHT_IDS[item_id] then
        return failure("item ID " .. item_id .. " is in itemsListLights 02:7B31, which is not ported")
    end
    -- doSpellOrItemEffect 02:6FB4 runs nothing for an item in none of its lists; only its frame launches.
    if not ItemEffects.CURE_FAMILY_IDS[item_id] and not ItemEffects.HEAL_STATUS_IDS[item_id]
        and item_id ~= ItemEffects.CRYSTAL_ID and not ItemEffects.STAT_BUFF_IDS[item_id]
        and item_id ~= ItemEffects.MUTE_ID and item_id ~= ItemEffects.SLEEP_ID then
        return { ok = true, item_id = item_id, no_effect = true }
    end
    local definition = definitions[item_id]
    local element = definition.element_mask or 0
    return { ok = true, item_id = item_id,
        restore_hp = ItemEffects.CURE_FAMILY_IDS[item_id] and element or 0,
        restore_mana = ItemEffects.CURE_FAMILY_IDS[item_id] and (definition.bonus_mask or 0) or 0,
        clear_status_mask = ItemEffects.HEAL_STATUS_IDS[item_id] and element or 0,
        fill_will = item_id == ItemEffects.CRYSTAL_ID, stat_buff = ItemEffects.STAT_BUFF_IDS[item_id] or false,
        buff_element_mask = element, buff_bonus_mask = definition.bonus_mask or 0,
        npc_status_mask = item_id == ItemEffects.MUTE_ID and ItemEffects.MUTE_MASK
            or (item_id == ItemEffects.SLEEP_ID and ItemEffects.SLEEP_MASK or 0),
        npc_status_element = element, npc_status_duration_base = element,
        consume_will = item_id == ItemEffects.MUTE_ID or item_id == ItemEffects.SLEEP_ID }
end

return ItemEffects
