local ItemEffects = require("love.game.item_effects")
local NpcStatusEffects = require("love.game.npc_status_effects")
local SpellEffects = require("love.game.spell_effects")
local StatBuff = require("love.game.stat_buff")
local PlayerCombat = require("love.game.player_combat")

local PlayerEffects = {}
PlayerEffects.__index = PlayerEffects
PlayerEffects.OFFENSIVE_ITEM_IDS = { [0x17] = true, [0x18] = true, [0x19] = true, [0x1A] = true, [0x1B] = true, [0x1C] = true }
PlayerEffects.OFFENSIVE_SPELL_IDS = { [5] = true, [6] = true, [7] = true, [8] = true }
PlayerEffects.WILL_DAMAGE_IDS = { [5] = true, [7] = true, [8] = true, [0x17] = true, [0x18] = true }

local function failure(message)
    return { ok = false, error = message }
end

function PlayerEffects.new(inventory, item_definitions, spell_definitions, vitals, mana, status,
    random_state, will, stats, refresh_totals)
    return setmetatable({ inventory = inventory, item_definitions = item_definitions,
        spell_definitions = spell_definitions, vitals = vitals, mana = mana, status = status,
        random_state = random_state, will = will, stats = stats, refresh_totals = refresh_totals,
        stat_buff = StatBuff.new(), npc_status = NpcStatusEffects.new() }, PlayerEffects)
end

-- `animation_types` is itemAnimations 01:5DDD by item ID, the frame an item with no effect launches.
function PlayerEffects:use_equipped_item(npc_targets, animation_types)
    if not self.inventory or self.inventory.equipped_item_id == 0 then return failure("no item equipped") end
    return self:use_item(self.inventory.equipped_item_id % 0x80, npc_targets, animation_types)
end

function PlayerEffects:use_item(item_id, npc_targets, animation_types)
    if PlayerEffects.OFFENSIVE_ITEM_IDS[item_id] then
        return self:begin_equipped_damage_item()
    end
    local effect = ItemEffects.resolve_consumable(item_id, self.item_definitions)
    if not effect.ok then return effect end
    if effect.no_effect then return self:_use_no_effect_item(item_id, animation_types) end
    local consumed = self.inventory:consume_item(item_id)
    if not consumed.ok then return consumed end
    local restored = self.vitals:restore_health(effect.restore_hp)
    if not restored.ok then return restored end
    local mana_restored = self.mana:restore(effect.restore_mana)
    if not mana_restored.ok then return mana_restored end
    local status_cleared = self.status:clear(effect.clear_status_mask)
    if not status_cleared.ok then return status_cleared end
    if effect.light then
        local lit = self.status:light(effect.light)
        if not lit.ok then return lit end
    end
    local will_filled = false
    if effect.fill_will then
        local filled = self.will:fill()
        if not filled.ok then return filled end
        will_filled = true
    end
    local buff = { ok = true, applied = false, remaining_ticks = 0 }
    if effect.stat_buff then
        local applied = self.stat_buff:apply(self.stats.values, effect.buff_element_mask,
            effect.buff_bonus_mask, self.will.charge)
        if not applied.ok then return applied end
        buff = applied
        if applied.applied then
            local refreshed = self:_refresh_totals()
            if not refreshed.ok then return refreshed end
        end
    end
    local npc = { ok = true, affected = 0, remaining_ticks = 0 }
    if effect.npc_status_mask ~= 0 then
        npc = self.npc_status:apply(effect.npc_status_mask, effect.npc_status_element,
            effect.npc_status_duration_base, self.will.charge, npc_targets or {})
        if not npc.ok then return npc end
    end
    local will_used = 0
    if effect.consume_will then will_used = self.will:consume() end
    return { ok = true, item_id = item_id, restored = restored.restored,
        mana_restored = mana_restored.restored, remaining = consumed.remaining,
        removed = consumed.removed, status_cleared = status_cleared.removed,
        will_filled = will_filled, stats_changed = buff.applied, buff_applied = buff.applied,
        buff_remaining_ticks = buff.remaining_ticks, npc_status_affected = npc.affected,
        npc_status_remaining_ticks = npc.remaining_ticks, will_used = will_used }
end

function PlayerEffects:cast_equipped_spell(npc_targets)
    if not self.inventory or self.inventory.equipped_magic_id == 0 then return failure("no spell equipped") end
    -- bank 02 `doSpellOrItemEffect` returns before it reads the spell ID when wHPHigh|wHPLow is
    -- zero, so a defeated player spends no mana, no Will charge and no random byte. Measured at
    -- 18/18 cases by tools/check_spell_effect_oracle.py.
    if self.vitals.current_hp == 0 then return failure("a defeated player cannot cast") end
    local spell_id = self.inventory.equipped_magic_id % 0x80
    if PlayerEffects.OFFENSIVE_SPELL_IDS[spell_id] then
        return self:begin_equipped_damage_spell()
    end
    local definition = self.spell_definitions[spell_id]
    if not definition then return failure("spell ID " .. spell_id .. " is not decoded") end
    local cost = definition.mana_cost or 0
    if not self.mana:can_spend(cost) then return failure("not enough mana") end
    local random_byte = 0
    if spell_id == SpellEffects.CURE_ID then
        if not self.random_state or type(self.random_state.next_byte) ~= "function" then
            return failure("Cure spell requires the native FFA random owner")
        end
        random_byte = self.random_state:next_byte()
    end
    local effect = SpellEffects.resolve(spell_id, self.spell_definitions, self.stats.values.wisdom,
        self.will.charge, random_byte)
    if not effect.ok then return effect end
    if not self.mana:spend(cost) then return failure("mana changed before spell cast") end
    local npc = { ok = true, affected = 0, remaining_ticks = 0 }
    if effect.npc_status_mask ~= 0 then
        npc = self.npc_status:apply(effect.npc_status_mask, effect.npc_status_element,
            effect.npc_status_duration_base, self.will.charge, npc_targets or {})
        if not npc.ok then return npc end
    end
    local will_used = effect.consume_will and self.will:consume() or 0
    local restored = self.vitals:restore_health(effect.restore_hp)
    if not restored.ok then return restored end
    local status_cleared = self.status:clear(effect.clear_status_mask)
    if not status_cleared.ok then return status_cleared end
    return { ok = true, spell_id = spell_id, mana_cost = cost,
        mana_remaining = self.mana.current_mana, will_used = will_used,
        restored = restored.restored, random_byte = spell_id == SpellEffects.CURE_ID and random_byte or -1,
        status_cleared = status_cleared.removed, npc_status_affected = npc.affected,
        npc_status_remaining_ticks = npc.remaining_ticks }
end

function PlayerEffects:begin_equipped_damage_spell()
    if not self.inventory or self.inventory.equipped_magic_id == 0 then return failure("no spell equipped") end
    local spell_id = self.inventory.equipped_magic_id % 0x80
    if not PlayerEffects.OFFENSIVE_SPELL_IDS[spell_id] then return failure("equipped spell is not offensive") end
    local definition = self.spell_definitions[spell_id]
    if not definition then return failure("spell ID " .. spell_id .. " is not decoded") end
    local cost = definition.mana_cost or 0
    if not self.mana:can_spend(cost) then return failure("not enough mana") end
    local magic_power = PlayerCombat.resolve_magic_power(spell_id, self.spell_definitions,
        self.stats.values.wisdom, self.stats.values.wisdom)
    if not magic_power.ok then return failure(magic_power.error) end
    if not self.mana:spend(cost) then return failure("mana changed before offensive cast") end
    local will_used = PlayerEffects.WILL_DAMAGE_IDS[spell_id] and self.will:consume() or 0
    return { ok = true, spell_id = spell_id, mana_cost = cost, mana_remaining = self.mana.current_mana,
        will_used = will_used, attack_spell = true, attack_elements = definition.element_mask or 0,
        magic_power = magic_power.total_magic_power }
end

-- useItemOrSpell 02:71A2 spends a use of a multi-use ($80) item only; the item's attack frame then
-- launches (playerUseWeaponOrItem 01:5B6D) with no damage owner of its own.
function PlayerEffects:_use_no_effect_item(item_id, animation_types)
    local animation_type = animation_types and animation_types[item_id] or 0
    if animation_type == 0 then
        return failure(string.format("item $%02X has no effect and no attack frame in itemAnimations", item_id))
    end
    local remaining, removed = nil, false
    if self.item_definitions[item_id].multi_use then
        local consumed = self.inventory:consume_item(item_id)
        if not consumed.ok then return consumed end
        remaining, removed = consumed.remaining, consumed.removed
    end
    return { ok = true, item_id = item_id, no_effect = true, animation_type = animation_type,
        attack_elements = self.item_definitions[item_id].element_mask or 0,
        remaining = remaining, removed = removed }
end

function PlayerEffects:begin_equipped_damage_item()
    if not self.inventory or self.inventory.equipped_item_id == 0 then return failure("no item equipped") end
    local item_id = self.inventory.equipped_item_id % 0x80
    if not PlayerEffects.OFFENSIVE_ITEM_IDS[item_id] then return failure("equipped item is not offensive") end
    local definition = self.item_definitions[item_id]
    if not definition then return failure("item ID " .. item_id .. " is not decoded") end
    local magic_power = PlayerCombat.resolve_magic_power(item_id, self.spell_definitions,
        self.stats.values.wisdom, self.stats.values.wisdom)
    if not magic_power.ok then return failure(magic_power.error) end
    local consumed = self.inventory:consume_equipped_item()
    if not consumed.ok then return consumed end
    local will_used = PlayerEffects.WILL_DAMAGE_IDS[item_id] and self.will:consume() or 0
    return { ok = true, item_id = item_id, spell_id = item_id, remaining = consumed.remaining,
        removed = consumed.removed, will_used = will_used, attack_spell = true,
        attack_elements = definition.element_mask or 0, magic_power = magic_power.total_magic_power }
end

function PlayerEffects:advance_normal_timers()
    local will_tick = self.will:tick(self.stats.values.will)
    if not will_tick.ok then return will_tick end
    return { ok = true, will = will_tick, npc_status = self.npc_status:advance() }
end

function PlayerEffects:advance_stat_buff()
    return self.stat_buff:advance()
end

function PlayerEffects:expire_stat_buff()
    local result = self.stat_buff:expire(self.stats.values)
    if result.ok and result.expired then
        local refreshed = self:_refresh_totals()
        if not refreshed.ok then return refreshed end
    end
    return result
end

function PlayerEffects:reset_transient()
    self.stat_buff:reset()
    self.npc_status:reset()
end

function PlayerEffects:_refresh_totals()
    if type(self.refresh_totals) ~= "function" then
        return failure("stat mutation requires a combat-total refresh callback")
    end
    local result = self.refresh_totals(self.stats.values)
    if type(result) ~= "table" or not result.ok then
        return failure("combat-total refresh rejected a stat mutation")
    end
    return result
end

return PlayerEffects
