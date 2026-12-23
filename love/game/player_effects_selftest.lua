local Inventory = require("love.game.inventory")
local PlayerEffects = require("love.game.player_effects")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerStatus = require("love.game.player_status")
local PlayerVitals = require("love.game.player_vitals")
local WillCharge = require("love.game.will_charge")

local PlayerEffectsSelftest = {}

local function sequence(values)
    local state = { values = values, index = 0 }
    function state:next_byte()
        self.index = self.index + 1
        return self.values[self.index] or 0
    end
    return state
end

function PlayerEffectsSelftest.run()
    local items = {
        [9] = { multi_use = false, default_amount = 0, element_mask = 0x10, bonus_mask = 0 },
        [14] = { multi_use = false, default_amount = 0, element_mask = 0x0F, bonus_mask = 0 },
        [0x13] = { multi_use = false, default_amount = 0, element_mask = 0x80, bonus_mask = 0 },
        [0x38] = { multi_use = false, default_amount = 0, element_mask = 2, bonus_mask = 0 },
        [0x32] = { multi_use = false, default_amount = 0, element_mask = 0, bonus_mask = 0 },
        [0x34] = { multi_use = false, default_amount = 0, element_mask = 0x0F, bonus_mask = 0 },
        [0x35] = { multi_use = false, default_amount = 0, element_mask = 0xF0, bonus_mask = 0 },
    }
    local spells = {
        [1] = { mana_cost = 2, element_mask = 0x10 },
        [2] = { mana_cost = 1, element_mask = 0x80 },
        [4] = { mana_cost = 1, element_mask = 0x80 },
        [5] = { mana_cost = 2, power = 4, element_mask = 0x10 },
    }
    local inventory = assert(Inventory.new(items, spells, { [1] = {} }))
    local vitals = assert(PlayerVitals.new(1, 19))
    local mana = assert(PlayerMana.new(6, 6))
    local stats = assert(PlayerStats.new())
    local status = PlayerStatus.new(PlayerStatus.POISON)
    local will = WillCharge.new(7, 23)
    local random = sequence({ 0x2F })
    local target = { immunity_mask = 0, status_flags = 0 }
    local refresh_calls = 0
    local effects = PlayerEffects.new(inventory, items, spells, vitals, mana, status, random, will, stats,
        function() refresh_calls = refresh_calls + 1; return { ok = true } end)

    assert(inventory:give_item(9).added and inventory:equip_item(9))
    local item = effects:use_equipped_item()
    assert(item.ok and item.restored == 16 and item.removed and vitals.current_hp == 17)
    assert(inventory:give_item(0x32).added and inventory:equip_item(0x32))
    item = effects:use_equipped_item()
    assert(item.ok and item.will_filled and will.charge == WillCharge.MAX_CHARGE and will.subpoint == 23)
    assert(inventory:give_item(0x34).added and inventory:equip_item(0x34))
    item = effects:use_equipped_item()
    assert(item.ok and item.buff_applied and stats.values.power == 17 and item.buff_remaining_ticks == 0x4D8
        and refresh_calls == 1)
    assert(inventory:give_item(0x35).added and inventory:equip_item(0x35))
    item = effects:use_equipped_item()
    assert(item.ok and not item.buff_applied and item.removed and stats.values.power == 17)
    assert(inventory:give_item(0x13).added and inventory:equip_item(0x13))
    item = effects:use_equipped_item({ target })
    assert(item.ok and item.npc_status_affected == 1 and item.npc_status_remaining_ticks == 0x480
        and target.status_flags == 0x40 and item.will_used == 0x40 and will.charge == 0)
    assert(inventory:give_magic(2).added and inventory:equip_magic(2))
    local spell = effects:cast_equipped_spell()
    assert(spell.ok and spell.mana_remaining == 5 and spell.status_cleared == PlayerStatus.POISON
        and status.flags == 0 and random.index == 0)
    assert(inventory:give_magic(1).added and inventory:equip_magic(1))
    spell = effects:cast_equipped_spell()
    assert(spell.ok and spell.restored == 2 and spell.random_byte == 0x2F
        and spell.mana_remaining == 3 and vitals.current_hp == 19 and random.index == 1)
    assert(effects:advance_normal_timers().ok and effects:advance_stat_buff().ok)
    local expiry = effects:expire_stat_buff()
    assert(expiry.ok and not expiry.expired and stats.values.power == 17)
    for _ = 1, 0x4D7 do assert(effects:advance_stat_buff().ok) end
    assert(effects:advance_stat_buff().expired_pending)
    expiry = effects:expire_stat_buff()
    assert(expiry.ok and expiry.expired and stats.values.power == 2 and refresh_calls == 2)
    assert(inventory:give_magic(5).added and inventory:equip_magic(5))
    spell = effects:cast_equipped_spell()
    assert(spell.ok and spell.attack_spell and spell.magic_power == 8 and spell.mana_remaining == 1)
    -- A light in a dark place: two times four frames, seen to only once an ailment runs.
    status:set_script_darkness(true)
    assert(status:is_dark() and inventory:give_item(0x38).added and inventory:equip_item(0x38))
    item = effects:use_equipped_item()
    assert(item.ok and item.removed and not status:is_dark())
    for _ = 1, 20 do assert(status:tick(19, 19, 0).ok) end
    assert(not status:is_dark(), "updateStatusEffects leaves early without an ailment")
    assert(status:inflict(PlayerStatus.STONE).ok and status:tick(19, 19, 0).ok and status:is_dark())
    assert(status:clear(PlayerStatus.STONE).ok)
    status:set_script_darkness(false)
    assert(not status:is_dark())
    local refused = effects:use_equipped_item()
    assert(not refused.ok and refused.error == "no item equipped")
    return true
end

return PlayerEffectsSelftest
