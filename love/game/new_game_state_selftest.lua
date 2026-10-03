local Inventory = require("love.game.inventory")
local ItemTables = require("love.assets.item_tables")
local NewGameState = require("love.game.new_game_state")
local PlayerCombat = require("love.game.player_combat")
local PlayerStatus = require("love.game.player_status")
local Progression = require("love.game.progression")
local ProgressionAssets = require("love.assets.progression")

local NewGameStateSelftest = {}

local ROM_BYTES = 0x40000

-- A synthetic base ROM carrying only the tables the new-game owner decodes, so the assertions below
-- exercise the shipping decoders instead of restating them. `powers` overrides the power byte of the
-- named equipment records, which lets the AP/DP recompute be shown to be computed rather than
-- remembered.
local function synthetic_rom(starting_equipment, powers)
    local rom = string.rep(string.char(0), ROM_BYTES)
    local function put(offset, bytes)
        rom = rom:sub(1, offset) .. bytes .. rom:sub(offset + #bytes + 1)
    end
    for index = 1, ProgressionAssets.XP_THRESHOLD_COUNT do
        local value = index == 1 and 0 or index == ProgressionAssets.XP_THRESHOLD_COUNT
            and ProgressionAssets.XP_TERMINAL or 16 + (index - 2) * 32
        put(ProgressionAssets.XP_TABLE_FILE_OFFSET
            + (index - 1) * ProgressionAssets.XP_THRESHOLD_BYTES,
            string.char(math.floor(value / 0x10000), math.floor(value / 0x100) % 256, value % 256))
    end
    for choice = 0, ProgressionAssets.CHOICE_COUNT - 1 do
        put(ProgressionAssets.CHOICE_TABLE_FILE_OFFSET + choice * ProgressionAssets.STAT_COUNT,
            string.char(2, 2, 0, 0))
    end
    local function record(index, category, power)
        local bytes = { index }
        for offset = 2, ItemTables.RECORD_BYTES do
            bytes[offset] = offset == 11 and category or 0
        end
        bytes[14] = power
        return string.char(unpack(bytes))
    end
    for index = 0, ItemTables.ITEM_RECORD_COUNT - 1 do
        put(ItemTables.ITEM_TABLE_FILE_OFFSET + index * ItemTables.RECORD_BYTES, record(index, 0, 0))
    end
    for index = 0, ItemTables.SPELL_RECORD_COUNT - 1 do
        put(ItemTables.SPELL_TABLE_FILE_OFFSET + index * ItemTables.RECORD_BYTES, record(index, 0, 0))
    end
    local categories = { [PlayerCombat.WEAPON_ID] = Inventory.CATEGORY_WEAPON,
        [PlayerCombat.HELM_ID] = Inventory.CATEGORY_HELM,
        [PlayerCombat.ARMOR_ID] = Inventory.CATEGORY_ARMOR,
        [PlayerCombat.SHIELD_ID] = Inventory.CATEGORY_SHIELD }
    for index = 0, ItemTables.EQUIPMENT_RECORD_COUNT - 1 do
        local equipment_id = index + 1
        put(ItemTables.EQUIPMENT_TABLE_FILE_OFFSET + index * ItemTables.RECORD_BYTES,
            record(index, categories[equipment_id] or 0, (powers or {})[equipment_id] or 0))
    end
    put(NewGameState.STARTING_EQUIPMENT_FILE_OFFSET, starting_equipment)
    return rom
end

-- 02:$6f10 startingEquipment: the six bytes loop_3 copies into the equipped region.
local STARTING_EQUIPMENT = string.char(0x01, 0x27, 0xAF, 0x11, 0xB0, 0x1C)

local function all_zero(values)
    for _, value in ipairs(values) do
        if value ~= 0 then return false end
    end
    return #values > 0
end

function NewGameStateSelftest.run()
    -- The guest's own powers for the four equipped records: $01, $27, $11 and $1c carry 4, 2, 2 and 0.
    local rom = synthetic_rom(STARTING_EQUIPMENT, { [1] = 4, [39] = 2, [17] = 2, [28] = 0 })
    local tables = assert(ProgressionAssets.decode(rom))
    local state = assert(NewGameState.from_rom(rom, tables))

    -- loop_1/loop_2 leave every carried inventory array empty, and clearNamesAndScriptFlags leaves all
    -- sixteen script-flag bytes clear.
    assert(all_zero(state.inventory.item_amounts)
        and #state.inventory.item_amounts == Inventory.ITEM_CAPACITY)
    assert(all_zero(state.inventory.known_magic)
        and #state.inventory.known_magic == NewGameState.KNOWN_MAGIC_COUNT)
    assert(all_zero(state.inventory.equipment_powers)
        and #state.inventory.equipment_powers == Inventory.EQUIPMENT_CAPACITY)
    assert(all_zero(state.inventory.items) and all_zero(state.inventory.magic)
        and all_zero(state.inventory.equipment))
    assert(all_zero(state.script_flags) and #state.script_flags == Progression.SCRIPT_FLAG_BYTES)

    -- loop_3 copies the six bytes verbatim, and the two gap bytes mask past the end of the equipment
    -- table, so they cannot name equipment at all.
    assert(state.equipped_raw[1] == 0x01 and state.equipped_raw[2] == 0x27
        and state.equipped_raw[4] == 0x11 and state.equipped_raw[6] == 0x1C)
    assert(state.equipped_raw[NewGameState.SLOT_GAP_A] % Inventory.MULTI_USE_MASK
        > ItemTables.EQUIPMENT_RECORD_COUNT)
    assert(state.equipped_raw[NewGameState.SLOT_GAP_B] % Inventory.MULTI_USE_MASK
        > ItemTables.EQUIPMENT_RECORD_COUNT)

    -- loop_4 writes the four equipment powers and calulateAPDP overwrites the two gap slots with the
    -- recomputed totals.
    assert(state.equipped_powers_raw[1] == 4 and state.equipped_powers_raw[2] == 2
        and state.equipped_powers_raw[4] == 2 and state.equipped_powers_raw[6] == 0)
    assert(state.equipped_powers_raw[NewGameState.SLOT_GAP_A] == state.total_ap
        and state.equipped_powers_raw[NewGameState.SLOT_GAP_B] == state.total_dp)
    assert(state.total_ap == 6 and state.total_dp == 6)

    -- The startup scalars: HP and mana from the routine's immediates, four stats from loop_5, the
    -- level/XP/money triple, next XP from xpPerLevelTable, Will from 02:$6ec5 and status from 02:$6eda.
    assert(state.vitals.current_hp == 19 and state.vitals.max_hp == 19
        and state.vitals.current_mana == 6 and state.vitals.max_mana == 6)
    assert(state.stats.stamina == 2 and state.stats.power == 2 and state.stats.wisdom == 2
        and state.stats.will == 2)
    assert(state.progression.level == 1 and state.progression.experience == 0
        and state.progression.money == 50)
    assert(state.progression.next_experience == tables.thresholds[2]
        and state.progression.next_experience == 16)
    assert(state.will_charge == NewGameState.STARTING_WILL_CHARGE and state.status == 0)
    assert(state.loadout.weapon_id == PlayerCombat.WEAPON_ID
        and state.loadout.helm_id == PlayerCombat.HELM_ID
        and state.loadout.armor_id == PlayerCombat.ARMOR_ID
        and state.loadout.shield_id == PlayerCombat.SHIELD_ID)
    assert(state.authored_random.state0 == NewGameState.AUTHORED_RANDOM.state0
        and state.authored_random.state1 == NewGameState.AUTHORED_RANDOM.state1)

    -- Different equipment powers must move both totals and the two gap slots with them, which a copied
    -- constant table could not do.
    local strong = assert(NewGameState.from_rom(
        synthetic_rom(STARTING_EQUIPMENT, { [1] = 9, [39] = 5, [17] = 3, [28] = 7 }), tables))
    assert(strong.total_ap == 11 and strong.total_dp == 10)
    assert(strong.equipped_powers_raw[1] == 9 and strong.equipped_powers_raw[2] == 5
        and strong.equipped_powers_raw[4] == 3 and strong.equipped_powers_raw[6] == 7)
    assert(strong.equipped_powers_raw[NewGameState.SLOT_GAP_A] == 11
        and strong.equipped_powers_raw[NewGameState.SLOT_GAP_B] == 10)

    -- A starting-equipment slot that is not the category its WRAM symbol names is refused.
    local wrong, wrong_error = NewGameState.from_rom(
        synthetic_rom(string.char(0x0C, 0x27, 0xAF, 0x11, 0xB0, 0x1C),
            { [1] = 4, [39] = 2, [17] = 2, [28] = 0 }), tables)
    assert(not wrong and wrong_error:find("not FFA weapon_id", 1, true))
    -- A ROM that stops before startingEquipment is refused rather than read as zeros.
    local truncated, truncated_error = NewGameState.from_rom(rom:sub(1, 0xA500), tables)
    assert(not truncated and truncated_error:find("startingEquipment needs bytes", 1, true))

    -- The same call hands back the live session owners a startup path adopts, and they already carry
    -- the projected state -- nothing in the session restates a startup value.
    local _, session = NewGameState.from_rom(rom, tables)
    assert(session.vitals.current_hp == 19 and session.vitals.max_hp == 19
        and session.mana.current_mana == 6 and session.mana.max_mana == 6)
    assert(session.stats.values.stamina == 2 and session.stats.values.power == 2
        and session.stats.values.wisdom == 2 and session.stats.values.will == 2)
    assert(session.progression.level == 1 and session.progression.experience == 0
        and session.progression.money == 50 and all_zero(session.progression.script_flags))
    assert(session.will.charge == NewGameState.STARTING_WILL_CHARGE and session.will.subpoint == 0)
    assert(session.status.flags == 0 and not session.status:has(PlayerStatus.POISON))
    assert(session.inventory.equipped_weapon_id == PlayerCombat.WEAPON_ID
        and session.inventory.equipped_helm_id == PlayerCombat.HELM_ID
        and session.inventory.equipped_armor_id == PlayerCombat.ARMOR_ID
        and session.inventory.equipped_shield_id == PlayerCombat.SHIELD_ID)
    assert(session.inventory.equipped_magic_id == Inventory.EMPTY_ID
        and session.inventory.equipped_item_id == Inventory.EMPTY_ID
        and all_zero(session.inventory.item_slots) and all_zero(session.inventory.magic_slots)
        and all_zero(session.inventory.equipment_slots))
    assert(session.combat.total_ap == state.total_ap and session.combat.total_dp == state.total_dp)
    assert(session.level_up:view(session.stats.values).level == 1
        and not session.level_up:is_active())
    return true
end

return NewGameStateSelftest