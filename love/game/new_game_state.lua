-- The canonical FFA new-game player state.
--
-- Every field projects a write that bank02 `initStartingStatsAndTimers` (02:$6e25) and bank00
-- `initTimerIDsNamesAndScriptFlags` (00:$2f88) perform while starting a new game. The values are
-- produced by the existing owners -- Inventory, Progression, PlayerVitals, PlayerMana, PlayerStats,
-- WillCharge, PlayerStatus, LevelUp, PlayerCombat -- so this module restates no rule of its own; the
-- differential in tools/check_new_game_state_oracle.py is what pins those owners to the guest.
--
-- Source map, from third_party/FFA-Disassembly:
--   02:$6e25 loop_1  clears 46 bytes at $d69b (wItemInventoryAmount..wEquippedItemAndWeaponCopy)
--   02:$6e2f loop_2  clears 46 bytes at $d6c5 (wItemInventory..wEquippedItemAndWeaponCopy)
--   02:$6e38 loop_3  copies startingEquipment (02:$6f10) into $d6e9..$d6ee
--   02:$6e46 loop_4  writes each masked ID's equipmentDataTable+$0c power into $d6bf..$d6c4
--   02:$6e5f        wEquippedItem = $80 and wEquippedItemAmount = 0
--   02:$6e68 loop_5  writes 2 to $d7c1..$d7c4 (wStatStamina..wStatWill)
--   02:$6e73        wHPLow/wHPHigh = $13 and wManaLow/wManaHigh = $06
--   02:$6e8d        wStatusScreenAPDP = $81, $82 (presentation bytes, not part of this projection)
--   02:$6ea1        calulateAPDP (02:$57d6) writes wDupTotalAP $d6c1 and wDupTotalDP $d6c3
--   02:$6ea4..$6eb7 wXP = 0, wLevel = 1, then setNextXPLevel (00:$3ea3) reads xpPerLevelTable
--   02:$6ec5        wWillCharge = 1
--   02:$6eca        wMoney = $32
--   02:$6eda        wStatusEffect = 0
--   00:$2f88        initTimerIDsNamesAndScriptFlags zeroes wTimers, then calls
--   00:$3bb7        clearNamesAndScriptFlags, which zeroes wBoyName and wScriptFlags $d7c6..$d7d5

local Inventory = require("love.game.inventory")
local ItemTables = require("love.assets.item_tables")
local LevelUp = require("love.game.level_up")
local PlayerCombat = require("love.game.player_combat")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerStatus = require("love.game.player_status")
local PlayerVitals = require("love.game.player_vitals")
local Progression = require("love.game.progression")
local WillCharge = require("love.game.will_charge")

local NewGameState = {}

local BANK_BYTES = 0x4000

-- A banked CPU address maps to its file offset as bank * 0x4000 + (address - 0x4000), the same
-- arithmetic love/assets/item_tables.lua uses for its bank-02 tables.
local function banked_file_offset(bank, cpu_address)
    if type(bank) ~= "number" or bank < 1 or bank > 3 or type(cpu_address) ~= "number"
        or cpu_address < BANK_BYTES or cpu_address > 2 * BANK_BYTES - 1 then
        return nil
    end
    return bank * BANK_BYTES + (cpu_address - BANK_BYTES)
end

-- 02:$6f10 `startingEquipment: db $01, $27, $af, $11, $b0, $1c`. The bank and CPU address are the
-- symbol's own; the file offset is derived from them, never written down.
NewGameState.STARTING_EQUIPMENT_BANK = 0x02
NewGameState.STARTING_EQUIPMENT_CPU_ADDRESS = 0x6F10
NewGameState.STARTING_EQUIPMENT_FILE_OFFSET =
    banked_file_offset(NewGameState.STARTING_EQUIPMENT_BANK, NewGameState.STARTING_EQUIPMENT_CPU_ADDRESS)

-- loop_3 copies six bytes and loop_4 projects six powers, so the equipped region stays six bytes wide
-- whether or not every one of them names a piece of equipment.
NewGameState.EQUIPPED_SLOT_COUNT = 6

-- wKnownMagicSpells ($d6ab) is the eight-byte known-spell projection of the eight-byte
-- wMagicInventory: bank02 `loadSRAMInitGame` (02:$7322) writes it with `ld B,$08` at 02:$7346. No
-- other routine writes it during a new game, so loop_1's clear is the whole of its new-game value.
NewGameState.KNOWN_MAGIC_COUNT = 8

-- 02:$6ec5 `ld A,$01; ld [wWillCharge],A`. The only startup value with no owner already carrying it,
-- so it is declared here rather than copied out of an observation.
NewGameState.STARTING_WILL_CHARGE = 0x01

-- The six wEquippedWeapon bytes ($d6e9..$d6ee) and the six wEquippedWeaponPower bytes ($d6bf..$d6c4)
-- are filled by the same two loops in this order, fixed by the symbol names:
--   $d6e9 wEquippedWeapon  $d6ea wEquippedHelm  $d6eb (unnamed)
--   $d6ec wEquippedArmor   $d6ed (unnamed)      $d6ee wEquippedShield
--   $d6bf wEquippedWeaponPower  $d6c0 wEquippedHelmetDefense  $d6c1 wDupTotalAP
--   $d6c2 wEquippedArmorDefense $d6c3 wDupTotalDP             $d6c4 (unnamed)
-- calulateAPDP writes $d6c1 and $d6c3, so the two unnamed power slots hold the recomputed totals
-- rather than a fifth and sixth equipment power.
NewGameState.SLOT_WEAPON, NewGameState.SLOT_HELM, NewGameState.SLOT_GAP_A,
    NewGameState.SLOT_ARMOR, NewGameState.SLOT_GAP_B, NewGameState.SLOT_SHIELD = 1, 2, 3, 4, 5, 6

-- AUTHORED POLICY, NOT SOURCE-DERIVED. FFA seeds its RNG during the title screen from a save
-- register and a VBlank counter, so no single native (state0, state1) pair is recoverable from the
-- ROM. Zero is the LÖVE host's choice. It is deliberately outside the differential's denominator:
-- the guest producer reports no RNG field, so there is nothing to compare it against.
NewGameState.AUTHORED_RANDOM = { state0 = 0, state1 = 0 }

local SLOT_ROLES = {
    { slot = NewGameState.SLOT_WEAPON, field = "weapon_id", category = Inventory.CATEGORY_WEAPON },
    { slot = NewGameState.SLOT_HELM, field = "helm_id", category = Inventory.CATEGORY_HELM },
    { slot = NewGameState.SLOT_ARMOR, field = "armor_id", category = Inventory.CATEGORY_ARMOR },
    { slot = NewGameState.SLOT_SHIELD, field = "shield_id", category = Inventory.CATEGORY_SHIELD },
}

local function zeroed(count)
    local values = {}
    for index = 1, count do
        values[index] = 0
    end
    return values
end

local function read_starting_equipment(rom)
    local offset = NewGameState.STARTING_EQUIPMENT_FILE_OFFSET
    if not offset then
        return nil, "startingEquipment needs a banked CPU address in $4000..$7fff"
    end
    local bytes = rom:sub(offset + 1, offset + NewGameState.EQUIPPED_SLOT_COUNT)
    if #bytes ~= NewGameState.EQUIPPED_SLOT_COUNT then
        return nil, string.format("ROM has %d bytes; startingEquipment needs bytes $%x..$%x",
            #rom, offset, offset + NewGameState.EQUIPPED_SLOT_COUNT - 1)
    end
    local slots = {}
    for index = 1, NewGameState.EQUIPPED_SLOT_COUNT do
        slots[index] = bytes:byte(index)
    end
    return slots
end

-- loop_3 copies the six bytes verbatim into WRAM and getEquippedWeaponAP (02:$5b9d) indexes the
-- equipment table with wEquippedWeapon unmasked, so a named slot has to carry a plain equipment ID.
-- loop_4's `and $7f` (02:$6e4f) is therefore a no-op for those four and only matters for the two gap
-- slots, whose bytes are not equipment at all.
local function resolve_loadout(raw, equipment, combat)
    local loadout = {}
    for _, role in ipairs(SLOT_ROLES) do
        local equipment_id = raw[role.slot]
        local definition = equipment[equipment_id]
        if not definition or definition.category_flags % (role.category * 2) < role.category then
            return nil, string.format("startingEquipment slot %d is $%02x, which is not FFA %s",
                role.slot, equipment_id, role.field)
        end
        if combat[role.field] ~= equipment_id then
            return nil, string.format("startingEquipment slot %d is equipment $%02x but player_combat "
                .. "names $%02x for %s", role.slot, equipment_id, combat[role.field], role.field)
        end
        loadout[role.field] = equipment_id
    end
    return loadout
end

-- loop_4 plus calulateAPDP: the four named slots take their equipment power and the two gaps take
-- the recomputed totals in wDupTotalAP/wDupTotalDP order.
local function equipped_powers(equipment, loadout, total_ap, total_dp)
    local powers = {}
    for _, role in ipairs(SLOT_ROLES) do
        powers[role.slot] = equipment[loadout[role.field]].power
    end
    powers[NewGameState.SLOT_GAP_A], powers[NewGameState.SLOT_GAP_B] = total_ap, total_dp
    return powers
end

-- Returns the new-game projection, then the session owners built from it. The owners are the live
-- objects the startup path adopts, so a session never restates a startup value of its own; the
-- projection is what love/oracle/new_game_state.lua observes.
--
-- Two routine writes have no LÖVE counterpart and are mapped rather than copied. 02:$6e5f stores $80
-- in wEquippedItem and 0 in wEquippedItemAmount: $80 is the multi-use flag over item ID 0, so a fresh
-- Inventory leaves both slots at Inventory.EMPTY_ID, the same empty state. The Will subpoint byte
-- $d880 is outside the routine and outside the save's durable set, so it starts at WillCharge's own
-- zero. Both sit outside the guest producer's bounded reads, so neither is in the differential.
-- `music_request` is the level-up fanfare boundary, injected by the composition rather than decoded
-- here: startLevelUp writes `hCurrentMusic = $1c` (bank00 00:3e6b), and the playback owner that turns a
-- request id into audio belongs to the session, not to the startup projection. Omitting it leaves the
-- level-up owner without a way to request its own fanfare -- a silent session, not a wrong one.
function NewGameState.from_rom(rom, progression_tables, music_request)
    if type(rom) ~= "string" then
        return nil, "new game needs the FFA base ROM"
    end
    local tables, tables_error = ItemTables.decode_tables(rom)
    if not tables then
        return nil, tables_error
    end
    local raw, raw_error = read_starting_equipment(rom)
    if not raw then return nil, raw_error end
    local equipment = tables.equipment
    local combat, combat_error = PlayerCombat.from_equipment(equipment)
    if not combat then return nil, combat_error end
    local loadout, loadout_error = resolve_loadout(raw, equipment, combat)
    if not loadout then return nil, loadout_error end

    -- loop_5's four stat bytes and PlayerStats' fresh state are the same 2/2/2/2; composing keeps
    -- one authority for the value and the differential proves the two agree.
    local stats, stats_error = PlayerStats.new()
    if not stats then return nil, stats_error end
    local progression, progression_error = Progression.new()
    if not progression then return nil, progression_error end
    local level_up, level_error = LevelUp.new(progression, progression_tables, music_request)
    if not level_up then return nil, level_error end
    local inventory, inventory_error = Inventory.new(tables.items, tables.spells, tables.equipment)
    if not inventory then return nil, inventory_error end
    local equipped, equipped_error = inventory:install_equipped_loadout(loadout)
    if not equipped.ok then return nil, equipped_error end
    -- calulateAPDP reads wStatPower plus the equipped weapon's power for AP, and wStatStamina plus the
    -- equipped helm and armor powers for DP, which is exactly what the combat owner recomputes.
    local refreshed, refresh_error = PlayerCombat.refresh_from_inventory(combat, inventory, stats.values)
    if not refreshed.ok then return nil, refresh_error end
    local vitals, vitals_error = PlayerVitals.new()
    if not vitals then return nil, vitals_error end
    local mana, mana_error = PlayerMana.new()
    if not mana then return nil, mana_error end
    local will, will_error = WillCharge.new(NewGameState.STARTING_WILL_CHARGE, 0)
    if not will then return nil, will_error end
    local status = PlayerStatus.new()
    local inventory_snapshot = inventory:snapshot()
    local progression_snapshot = progression:snapshot()
    local stats_snapshot = stats:snapshot()

    local projection = {
        inventory = { item_amounts = inventory_snapshot.item_amounts,
            known_magic = zeroed(NewGameState.KNOWN_MAGIC_COUNT),
            equipment_powers = inventory_snapshot.equipment_powers,
            items = inventory_snapshot.item_slots, magic = inventory_snapshot.magic_slots,
            equipment = inventory_snapshot.equipment_slots },
        script_flags = progression_snapshot.script_flags,
        equipped_raw = raw,
        equipped_powers_raw = equipped_powers(equipment, loadout, refreshed.total_ap, refreshed.total_dp),
        vitals = { current_hp = vitals.current_hp, max_hp = vitals.max_hp,
            current_mana = mana.current_mana, max_mana = mana.max_mana },
        stats = stats_snapshot,
        progression = { level = progression_snapshot.level,
            experience = progression_snapshot.experience,
            next_experience = level_up:view(stats_snapshot).next_experience,
            money = progression_snapshot.money },
        status = status.flags,
        will_charge = will.charge,
        total_ap = refreshed.total_ap,
        total_dp = refreshed.total_dp,
        loadout = loadout,
        authored_random = { state0 = NewGameState.AUTHORED_RANDOM.state0,
            state1 = NewGameState.AUTHORED_RANDOM.state1 },
    }
    return projection, { combat = combat, inventory = inventory, progression = progression,
        vitals = vitals, mana = mana, stats = stats, status = status, will = will, level_up = level_up }
end

return NewGameState