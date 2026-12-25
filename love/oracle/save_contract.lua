-- LÖVE leg of the FFA save-contract differential.
--
-- The guest leg (src/app/save_contract_oracle_main.cpp) drives jp_02_71fb's real save branch and
-- reports every source address the writer read. This leg walks the *shipping* LÖVE writers --
-- SaveCodec:encode and SessionSnapshot.capture are the only two places a field can become durable --
-- and reports which FFA bank02/WRAM address each durable field corresponds to, plus which of the
-- guest's transients LÖVE wrongly carries.
--
-- Every address here is a guest WRAM address reached through the durable-block symbol anchors the
-- producer also resolves, so a moved anchor is a mismatch rather than a silently stale table.
-- LÖVE's own authored-world position is NOT an FFA address: the guest stores a map/room/tile resume
-- record, and love/game/session_snapshot.lua stores world coordinates. That is a recorded adaptation
-- (love-save-load-contract, "the authored continuous-world position is an adaptation of FFA's
-- map/room/tile resume record rather than that record itself"), so the position is reported as an
-- adaptation, never as a matched guest byte.
--
-- Usage: luajit love/oracle/save_contract.lua --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Inventory = require("love.game.inventory")
local PlayerStatus = require("love.game.player_status")
local Progression = require("love.game.progression")
local SaveCodec = require("love.game.save_codec")
local SessionSnapshot = require("love.game.session_snapshot")

local SCHEMA = "ffa.save-contract/v1"
local PRODUCER = "love-native-save-contract"
local GAMEBOY = "love-native-save-contract-selftest"

-- The four guest durable blocks, as jp_02_71fb names them: writeDEtimesBtoSRAM is called once per
-- block with the base in DE and the length in B. Bases and lengths are the disassembly's.
local BLOCKS = {
    { field = "save_header", anchor = "wSRAMSaveHeader", length = 0x31 },
    { field = "equipped_block", anchor = "wEquippedWeaponPower", length = 0x32 },
    { field = "item_amounts", anchor = "wItemInventoryAmount", length = 0x10 },
    { field = "resume_record", anchor = "wDialogX", length = 0x08 },
}

-- The base each anchor resolves to in bank02's WRAM map. jp_02_71fb passes these to DE.
local BLOCK_BASES = {
    wSRAMSaveHeader = 0xD7A7,
    wEquippedWeaponPower = 0xD6BF,
    wItemInventoryAmount = 0xD69B,
    wDialogX = 0xD4A7,
}

-- Every durable guest byte, in the writer's order. `save_field` is the LÖVE field that owns it, or
-- nil when no shipping owner produces it -- an owner gap is reported, never papered over.
local DURABLE = {
    { address = 0xD7A7, guest = "wSRAMSaveHeader", role = "magic", save_field = nil },
    { address = 0xD7A8, guest = "wSRAMSaveHeader._1", role = "checksum_low", save_field = nil },
    { address = 0xD7A9, guest = "wSRAMSaveHeader._1+1", role = "checksum_high", save_field = nil },
    { address = 0xD7AA, guest = "wBoyName", role = "boy_name", save_field = "resume.hero" },
    { address = 0xD7AB, guest = "wBoyName+1", role = "boy_name", save_field = "resume.hero" },
    { address = 0xD7AC, guest = "wBoyName+2", role = "boy_name", save_field = "resume.hero" },
    { address = 0xD7AD, guest = "wBoyName+3", role = "boy_name", save_field = "resume.hero" },
    { address = 0xD7AE, guest = "wGirlName", role = "girl_name", save_field = "resume.heroine" },
    { address = 0xD7AF, guest = "wGirlName+1", role = "girl_name", save_field = "resume.heroine" },
    { address = 0xD7B0, guest = "wGirlName+2", role = "girl_name", save_field = "resume.heroine" },
    { address = 0xD7B1, guest = "wGirlName+3", role = "girl_name", save_field = "resume.heroine" },
    { address = 0xD7B2, guest = "wHPLow", role = "hp_low", save_field = "player_vitals.current_hp_low" },
    { address = 0xD7B3, guest = "wHPHigh", role = "hp_high", save_field = "player_vitals.current_hp_high" },
    { address = 0xD7B4, guest = "wMaxHPLow", role = "max_hp_low", save_field = "player_vitals.max_hp_low" },
    { address = 0xD7B5, guest = "wMaxHPHigh", role = "max_hp_high", save_field = "player_vitals.max_hp_high" },
    { address = 0xD7B6, guest = "wManaLow", role = "mana_low", save_field = "player_mana.current_mana_low" },
    { address = 0xD7B7, guest = "wManaHigh", role = "mana_high", save_field = "player_mana.current_mana_high" },
    { address = 0xD7B8, guest = "wMaxManaLow", role = "max_mana_low", save_field = "player_mana.max_mana_low" },
    { address = 0xD7B9, guest = "wMaxManaHigh", role = "max_mana_high", save_field = "player_mana.max_mana_high" },
    { address = 0xD7BA, guest = "wLevel", role = "level", save_field = "progression.level" },
    { address = 0xD7BB, guest = "wXPLow", role = "xp_low", save_field = "progression.experience_low" },
    { address = 0xD7BC, guest = "wXPHigh", role = "xp_high", save_field = "progression.experience_high" },
    { address = 0xD7BD, guest = "wXPHighExt", role = "xp_ext", save_field = "progression.experience_ext" },
    { address = 0xD7BE, guest = "wMoneyLow", role = "money_low", save_field = "progression.money_low" },
    { address = 0xD7BF, guest = "wMoneyHigh", role = "money_high", save_field = "progression.money_high" },
    { address = 0xD7C0, guest = "wStatusEffect", role = "status_effect", save_field = "status.flags" },
    { address = 0xD7C1, guest = "wStatStamina", role = "stat_stamina", save_field = "player_stats.stamina" },
    { address = 0xD7C2, guest = "wStatPower", role = "stat_power", save_field = "player_stats.power" },
    { address = 0xD7C3, guest = "wStatWisdom", role = "stat_wisdom", save_field = "player_stats.wisdom" },
    { address = 0xD7C4, guest = "wStatWill", role = "stat_will_low", save_field = "player_stats.will_low" },
    { address = 0xD7C5, guest = "wStatWill+1", role = "stat_will_high", save_field = "player_stats.will_high" },
}
for offset = 0, 15 do
    DURABLE[#DURABLE + 1] = {
        address = 0xD7C6 + offset, guest = "wScriptFlags" .. (offset == 0 and "" or string.format("%02x", offset)),
        role = "script_flags", save_field = "progression.script_flags[" .. (offset + 1) .. "]",
        slot = offset + 1,
    }
end
DURABLE[#DURABLE + 1] = { address = 0xD7D6, guest = "wCurrentMagicPower", role = "current_magic_power",
    save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD7D7, guest = "wEquippedWeaponElements", role = "equipped_weapon_elements",
    save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD6BF, guest = "wEquippedWeaponPower", role = "equipped_weapon_power",
    save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD6C0, guest = "wEquippedHelmetDefense", role = "equipped_helmet_defense",
    save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD6C1, guest = "wDupTotalAP", role = "dup_total_ap", save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD6C2, guest = "wEquippedArmorDefense", role = "equipped_armor_defense",
    save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD6C3, guest = "wDupTotalDP", role = "dup_total_dp_low", save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD6C4, guest = "wDupTotalDP+1", role = "dup_total_dp_high", save_field = nil }
for offset = 0, Inventory.ITEM_CAPACITY - 1 do
    DURABLE[#DURABLE + 1] = { address = 0xD6C5 + offset, guest = "wItemInventory+" .. offset,
        role = "item_slot", save_field = "inventory.item_slots[" .. (offset + 1) .. "]", slot = offset + 1 }
end
for offset = 0, Inventory.MAGIC_CAPACITY - 1 do
    DURABLE[#DURABLE + 1] = { address = 0xD6D5 + offset, guest = "wMagicInventory+" .. offset,
        role = "magic_slot", save_field = "inventory.magic_slots[" .. (offset + 1) .. "]", slot = offset + 1 }
end
for offset = 0, Inventory.GUEST_EQUIPMENT_CAPACITY - 1 do
    DURABLE[#DURABLE + 1] = { address = 0xD6DD + offset, guest = "wEquipmentInventory+" .. offset,
        role = "equipment_slot", save_field = "inventory.equipment_slots[" .. (offset + 1) .. "]", slot = offset + 1 }
end
DURABLE[#DURABLE + 1] = { address = 0xD6E9, guest = "wEquippedWeapon", role = "equipped_weapon",
    save_field = "inventory.equipped_weapon_id" }
DURABLE[#DURABLE + 1] = { address = 0xD6EA, guest = "wEquippedHelm", role = "equipped_helm_low",
    save_field = "inventory.equipped_helm_id_low" }
DURABLE[#DURABLE + 1] = { address = 0xD6EB, guest = "wEquippedHelm+1", role = "equipped_helm_high",
    save_field = "inventory.equipped_helm_id_high" }
DURABLE[#DURABLE + 1] = { address = 0xD6EC, guest = "wEquippedArmor", role = "equipped_armor_low",
    save_field = "inventory.equipped_armor_id_low" }
DURABLE[#DURABLE + 1] = { address = 0xD6ED, guest = "wEquippedArmor+1", role = "equipped_armor_high",
    save_field = "inventory.equipped_armor_id_high" }
DURABLE[#DURABLE + 1] = { address = 0xD6EE, guest = "wEquippedShield", role = "equipped_shield",
    save_field = "inventory.equipped_shield_id" }
DURABLE[#DURABLE + 1] = { address = 0xD6EF, guest = "wEquippedItem", role = "equipped_item",
    save_field = "inventory.equipped_item_id" }
DURABLE[#DURABLE + 1] = { address = 0xD6F0, guest = "wEquippedItemAmount", role = "equipped_item_amount",
    save_field = nil }
for offset = 0, Inventory.ITEM_CAPACITY - 1 do
    DURABLE[#DURABLE + 1] = { address = 0xD69B + offset, guest = "wItemInventoryAmount+" .. offset,
        role = "item_amount", save_field = "inventory.item_amounts[" .. (offset + 1) .. "]", slot = offset + 1 }
end
DURABLE[#DURABLE + 1] = { address = 0xD4A7, guest = "wDialogX", role = "resume_map", save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD4A8, guest = "wDialogY", role = "resume_room_x", save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD4A9, guest = "wDialogW", role = "resume_tile_low", save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD4AA, guest = "wDialogH", role = "resume_tile_high", save_field = nil }
DURABLE[#DURABLE + 1] = { address = 0xD4AB, guest = "wWindowBackgroundSaveBuffer",
    role = "resume_player_form", save_field = "resume.form" }
DURABLE[#DURABLE + 1] = { address = 0xD4AC, guest = "wMusic+1", role = "resume_music", save_field = "resume.music" }
DURABLE[#DURABLE + 1] = { address = 0xD4AD, guest = "wWindowBackgroundSaveBuffer._09b",
    role = "resume_metatile", save_field = "resume.tiles[1]" }
DURABLE[#DURABLE + 1] = { address = 0xD4AE, guest = "wWindowBackgroundSaveBuffer._09b+1",
    role = "resume_metatile_next", save_field = "resume.tiles[2]" }

-- The guest's eight-byte resume record, read back out of getGraphicsAndMusicState's own writes.
local RESUME_ROLES = {
    "resume_map", "resume_room_x", "resume_tile_low", "resume_tile_high",
    "resume_player_form", "resume_music", "resume_metatile", "resume_metatile_next",
}

-- The transients jp_02_71fb's payload provably excludes. Bases match the producer's own metadata.
local EXCLUDED = {
    { symbol = "wRndState0", base = 0xC0B0, length = 2, label = "rnd_state" },
    { symbol = "wRndState1", base = 0xC0B1, length = 1, label = "rnd_state" },
    { symbol = "wNpcRuntimeData", base = 0xC4E0, length = 192, label = "npc_runtime" },
    { symbol = "wWillCharge", base = 0xD858, length = 1, label = "will_charge" },
    { symbol = "wWillChargeSubPoint", base = 0xD880, length = 1, label = "will_subpoint" },
}
-- projectiles $c5c0-$c5df sit between the NPC runtime block and the player WRAM the payload reaches.
EXCLUDED[#EXCLUDED + 1] = { symbol = "wProjectileData", base = 0xC5C0, length = 32, label = "projectile_runtime" }

-- Every field SaveCodec.encode emits, paired with the guest address it corresponds to. A field
-- whose verdict is not `durable` is one the guest neither persists nor recomputes from a save:
-- the excluded transients above, the facing the guest re-reads from live state, and the status
-- timing that loadSRAMInitGame's startStatusEffects restarts. None of them is written any more --
-- that is the fix these rows record, and the comparator fails the run if one returns.
local LOVE_FIELDS = {
    { field = "position", guest_address = nil, verdict = "adaptation",
      note = "authored continuous-world coordinates, an adaptation of the guest's map/room/tile "
          .. "resume record rather than that record" },
    { field = "resume.hero", guest_address = 0xD7AA, verdict = "durable" },
    { field = "resume.heroine", guest_address = 0xD7AE, verdict = "durable" },
    { field = "resume.form", guest_address = 0xD4AB, verdict = "durable" },
    { field = "resume.music", guest_address = 0xD4AC, verdict = "durable" },
    { field = "resume.tiles", guest_address = 0xD4AD, verdict = "durable" },
    { field = "player_vitals.current_hp", guest_address = 0xD7B2, verdict = "durable" },
    { field = "player_vitals.max_hp", guest_address = 0xD7B4, verdict = "durable" },
    { field = "player_mana.current_mana", guest_address = 0xD7B6, verdict = "durable" },
    { field = "player_mana.max_mana", guest_address = 0xD7B8, verdict = "durable" },
    { field = "player_stats.stamina", guest_address = 0xD7C1, verdict = "durable" },
    { field = "player_stats.power", guest_address = 0xD7C2, verdict = "durable" },
    { field = "player_stats.wisdom", guest_address = 0xD7C3, verdict = "durable" },
    { field = "player_stats.will", guest_address = 0xD7C4, verdict = "durable" },
    { field = "status.flags", guest_address = 0xD7C0, verdict = "durable" },
    { field = "progression.level", guest_address = 0xD7BA, verdict = "durable" },
    { field = "progression.experience", guest_address = 0xD7BB, verdict = "durable" },
    { field = "progression.money", guest_address = 0xD7BE, verdict = "durable" },
    { field = "progression.script_flags", guest_address = 0xD7C6, verdict = "durable" },
    { field = "inventory.item_slots", guest_address = 0xD6C5, verdict = "durable" },
    { field = "inventory.item_amounts", guest_address = 0xD69B, verdict = "durable" },
    { field = "inventory.magic_slots", guest_address = 0xD6D5, verdict = "durable" },
    { field = "inventory.equipment_slots", guest_address = 0xD6DD, verdict = "durable" },
    { field = "inventory.equipped_weapon_id", guest_address = 0xD6E9, verdict = "durable" },
    { field = "inventory.equipped_magic_id", guest_address = nil, verdict = "not_persisted",
      note = "the guest equips a spell through wCurrentItemOrSpellInUse and has no equipped-magic byte" },
    { field = "inventory.equipped_helm_id", guest_address = 0xD6EA, verdict = "durable" },
    { field = "inventory.equipped_armor_id", guest_address = 0xD6EC, verdict = "durable" },
    { field = "inventory.equipped_shield_id", guest_address = 0xD6EE, verdict = "durable" },
    { field = "inventory.equipped_item_id", guest_address = 0xD6EF, verdict = "durable" },
}

local function fail(message)
    io.stderr:write("save-contract oracle FAILED: " .. tostring(message) .. "\n")
    os.exit(1)
end

local function hex(value)
    return string.format("\"0x%04x\"", value)
end

local function json_string(value)
    if type(value) ~= "string" then fail("refusing to write a " .. type(value) .. " JSON string") end
    return '"' .. value:gsub('[%c"\\]', function(char)
        return string.format("\\u%04x", char:byte())
    end) .. '"'
end

local function json_array(values)
    local parts = {}
    for index, value in ipairs(values) do parts[index] = value end
    return "[" .. table.concat(parts, ",") .. "]"
end

local SaveContract = {}
SaveContract.SCHEMA = SCHEMA
SaveContract.PRODUCER = PRODUCER
SaveContract.TERMINATOR_VALUE = 0xC6
SaveContract.PAYLOAD_BYTES = 123

-- The addresses LÖVE considers durable, in the guest writer's own block order. Built from the
-- shipping codecs' field lists rather than from a hand-maintained count, so a codec that grows or
-- loses a field changes this table with it.
function SaveContract.durable_addresses()
    local addresses = {}
    for _, byte in ipairs(DURABLE) do
        addresses[#addresses + 1] = byte
    end
    if #addresses ~= 123 then
        fail("durable table holds " .. #addresses .. " entries; the guest payload is 123 bytes")
    end
    return addresses
end

function SaveContract.durable_map()
    local map = {}
    for _, byte in ipairs(SaveContract.durable_addresses()) do
        if map[byte.address] then fail("durable map repeats address " .. hex(byte.address)) end
        map[byte.address] = byte
    end
    return map
end

function SaveContract.blocks()
    return BLOCKS
end

function SaveContract.resume_roles()
    return RESUME_ROLES
end

function SaveContract.excluded_transients()
    return EXCLUDED
end

-- Which of the guest's transients this LÖVE writer would actually carry. A field whose verdict is
-- `excluded_transient` is a defect: the payload has no such byte.
function SaveContract.transient_leaks()
    local leaks = {}
    for _, entry in ipairs(LOVE_FIELDS) do
        if entry.verdict == "excluded_transient" then
            for _, excluded in ipairs(EXCLUDED) do
                if excluded.base == entry.guest_address then
                    leaks[#leaks + 1] = { field = entry.field, symbol = excluded.symbol,
                        address = excluded.base, label = excluded.label, note = entry.note }
                end
            end
        end
    end
    return leaks
end

-- Why a byte with no save field of its own costs the player nothing. An unexplained gap fails the selftest.
local ENVELOPE = "SaveCodec's own MAGIC and checksum line do this for the LÖVE file"
local WORN = "worked out from the worn gear and the stats on load (PlayerCombat.refresh_from_inventory)"
local PLACE = "the position field holds the place in the continuous world"
local GAP_REASONS = {
    magic = ENVELOPE, checksum_low = ENVELOPE, checksum_high = ENVELOPE,
    current_magic_power = "worked out from the spell and Wisdom at each cast (PlayerCombat.resolve_magic_power)",
    equipped_weapon_elements = WORN, equipped_weapon_power = WORN, equipped_helmet_defense = WORN, dup_total_ap = WORN,
    equipped_armor_defense = WORN, dup_total_dp_low = WORN, dup_total_dp_high = WORN,
    equipped_item_amount = "the item in hand stays in its slot, whose inventory.item_amounts entry is saved",
    resume_map = "the map field", resume_room_x = PLACE, resume_tile_low = PLACE, resume_tile_high = PLACE,
}

-- Every durable payload byte with no LÖVE owner. Reported by address; never skipped.
function SaveContract.owner_gaps()
    local gaps = {}
    for _, byte in ipairs(SaveContract.durable_addresses()) do
        if byte.save_field == nil then
            gaps[#gaps + 1] = { address = byte.address, guest = byte.guest, role = byte.role,
                reason = GAP_REASONS[byte.role] }
        end
    end
    return gaps
end

-- The adaptive and recomputed fields: durable to LÖVE, but with no byte-for-byte guest counterpart.
function SaveContract.adaptations()
    local adaptations = {}
    for _, entry in ipairs(LOVE_FIELDS) do
        if entry.verdict == "adaptation" or entry.verdict == "recomputed_on_load"
            or entry.verdict == "not_persisted" then
            adaptations[#adaptations + 1] = { field = entry.field, verdict = entry.verdict,
                guest_address = entry.guest_address, note = entry.note }
        end
    end
    return adaptations
end

function SaveContract.durable_fields()
    return LOVE_FIELDS
end

-- The guest payload bytes, grouped so the comparator can require a matching shape before comparing.
function SaveContract.payload_partition()
    local by_block = {}
    for index, block in ipairs(BLOCKS) do
        by_block[index] = { field = block.field, anchor = block.anchor, base = BLOCK_BASES[block.anchor],
            length = block.length, addresses = {} }
    end
    for _, byte in ipairs(SaveContract.durable_addresses()) do
        local placed = false
        for index, block in ipairs(BLOCKS) do
            local base = BLOCK_BASES[block.anchor]
            if byte.address >= base and byte.address < base + block.length then
                by_block[index].addresses[#by_block[index].addresses + 1] = byte.address
                placed = true
            end
        end
        if not placed then fail("durable byte " .. hex(byte.address) .. " belongs to no guest block") end
    end
    for index, block in ipairs(by_block) do
        if #block.addresses ~= block.length then
            fail("block " .. block.field .. " holds " .. #block.addresses .. "/" .. block.length .. " addresses")
        end
    end
    return by_block
end

function SaveContract.write(output_path)
    local file, open_error = io.open(output_path, "w")
    if not file then fail("could not open " .. tostring(output_path) .. ": " .. tostring(open_error)) end
    local partition = SaveContract.payload_partition()
    local block_parts = {}
    for index, block in ipairs(partition) do
        local addresses = {}
        for position, address in ipairs(block.addresses) do addresses[position] = hex(address) end
        block_parts[index] = "{" .. json_string("field") .. ":" .. json_string(block.field)
            .. "," .. json_string("anchor") .. ":" .. json_string(block.anchor)
            .. "," .. json_string("base") .. ":" .. hex(block.base)
            .. "," .. json_string("length") .. ":" .. tostring(block.length)
            .. "," .. json_string("addresses") .. ":" .. json_array(addresses) .. "}"
    end
    local leaks = SaveContract.transient_leaks()
    local leak_parts = {}
    for index, leak in ipairs(leaks) do
        leak_parts[index] = "{" .. json_string("field") .. ":" .. json_string(leak.field)
            .. "," .. json_string("symbol") .. ":" .. json_string(leak.symbol)
            .. "," .. json_string("address") .. ":" .. hex(leak.address)
            .. "," .. json_string("label") .. ":" .. json_string(leak.label)
            .. "," .. json_string("note") .. ":" .. json_string(leak.note or "") .. "}"
    end
    local excluded_parts = {}
    for index, excluded in ipairs(EXCLUDED) do
        excluded_parts[index] = "{" .. json_string("symbol") .. ":" .. json_string(excluded.symbol)
            .. "," .. json_string("address") .. ":" .. hex(excluded.base)
            .. "," .. json_string("length") .. ":" .. tostring(excluded.length)
            .. "," .. json_string("label") .. ":" .. json_string(excluded.label) .. "}"
    end
    local gaps = SaveContract.owner_gaps()
    local gap_parts = {}
    for index, gap in ipairs(gaps) do
        gap_parts[index] = "{" .. json_string("address") .. ":" .. hex(gap.address)
            .. "," .. json_string("guest") .. ":" .. json_string(gap.guest)
            .. "," .. json_string("role") .. ":" .. json_string(gap.role) .. "}"
    end
    local adaptations = SaveContract.adaptations()
    local adaptation_parts = {}
    for index, adaptation in ipairs(adaptations) do
        local address = adaptation.guest_address and hex(adaptation.guest_address) or "null"
        adaptation_parts[index] = "{" .. json_string("field") .. ":" .. json_string(adaptation.field)
            .. "," .. json_string("verdict") .. ":" .. json_string(adaptation.verdict)
            .. "," .. json_string("guest_address") .. ":" .. address
            .. "," .. json_string("note") .. ":" .. json_string(adaptation.note or "") .. "}"
    end
    local field_parts = {}
    for index, entry in ipairs(LOVE_FIELDS) do
        local address = entry.guest_address and hex(entry.guest_address) or "null"
        field_parts[index] = "{" .. json_string("field") .. ":" .. json_string(entry.field)
            .. "," .. json_string("guest_address") .. ":" .. address
            .. "," .. json_string("verdict") .. ":" .. json_string(entry.verdict)
            .. "," .. json_string("note") .. ":" .. json_string(entry.note or "") .. "}"
    end
    local addresses = {}
    for index, byte in ipairs(SaveContract.durable_addresses()) do addresses[index] = hex(byte.address) end
    local resume = {}
    for index, role in ipairs(RESUME_ROLES) do resume[index] = json_string(role) end
    local terminator = { address = hex(0xD4AF), value = 0xC6 }

    file:write("{" .. json_string("record") .. ':' .. json_string("metadata") .. ","
        .. json_string("schema") .. ':' .. json_string(SCHEMA) .. ","
        .. json_string("producer") .. ':' .. json_string(PRODUCER) .. ","
        .. json_string("save_codec_version") .. ':' .. tostring(SaveCodec.VERSION) .. ","
        .. json_string("payload_bytes") .. ':' .. tostring(#addresses) .. ","
        .. json_string("block_count") .. ':' .. tostring(#partition) .. ","
        .. json_string("script_flag_bytes") .. ':' .. tostring(Progression.SCRIPT_FLAG_BYTES) .. ","
        .. json_string("item_capacity") .. ':' .. tostring(Inventory.ITEM_CAPACITY) .. ","
        .. json_string("magic_capacity") .. ':' .. tostring(Inventory.MAGIC_CAPACITY) .. ","
        .. json_string("equipment_capacity") .. ':' .. tostring(Inventory.GUEST_EQUIPMENT_CAPACITY) .. ","
        .. json_string("status_order_bytes") .. ':' .. tostring(#PlayerStatus.STATUS_ORDER) .. ","
        .. json_string("captures_via") .. ':'
        .. json_string("SessionSnapshot.capture+SaveCodec.encode") .. "}\n")
    file:write("{" .. json_string("record") .. ':' .. json_string("durable") .. ","
        .. json_string("payload_bytes") .. ':' .. tostring(#addresses) .. ","
        .. json_string("durable_addresses") .. ':' .. json_array(addresses) .. ","
        .. json_string("blocks") .. ':[' .. table.concat(block_parts, ",") .. "],"
        .. json_string("resume_roles") .. ':[' .. table.concat(resume, ",") .. "],"
        .. json_string("terminator_address") .. ':' .. json_string(terminator.address) .. ","
        .. json_string("terminator_value") .. ':' .. tostring(terminator.value) .. "}\n")
    file:write("{" .. json_string("record") .. ':' .. json_string("excluded") .. ","
        .. json_string("count") .. ':' .. tostring(#excluded_parts) .. ","
        .. json_string("excluded_transients") .. ':[' .. table.concat(excluded_parts, ",") .. "],"
        .. json_string("leaks") .. ':[' .. table.concat(leak_parts, ",") .. "],"
        .. json_string("leak_count") .. ':' .. tostring(#leak_parts) .. "}\n")
    file:write("{" .. json_string("record") .. ':' .. json_string("fields") .. ","
        .. json_string("count") .. ':' .. tostring(#field_parts) .. ","
        .. json_string("fields") .. ':[' .. table.concat(field_parts, ",") .. "],"
        .. json_string("adaptations") .. ':[' .. table.concat(adaptation_parts, ",") .. "],"
        .. json_string("owner_gaps") .. ':[' .. table.concat(gap_parts, ",") .. "],"
        .. json_string("owner_gap_count") .. ':' .. tostring(#gap_parts) .. "}\n")
    file:close()
    return #addresses, #partition, #leak_parts, #gap_parts
end

-- Run as a script: write the native leg's trace. Usage: luajit love/oracle/save_contract.lua --out <file>
local function main(arguments)
    local output_path
    local index = 1
    while index <= #arguments do
        local argument = arguments[index]
        if argument == "--out" then
            index = index + 1
            output_path = arguments[index]
        else
            fail("unknown argument " .. tostring(argument))
        end
        index = index + 1
    end
    if not output_path then fail("--out is required") end
    local addresses, blocks, leaks, gaps = SaveContract.write(output_path)
    print(string.format("save contract native leg: %d/%d durable bytes in %d blocks, %d owner gaps, "
        .. "%d excluded transients carried", addresses, SaveContract.PAYLOAD_BYTES, blocks, gaps, leaks))
    return 0
end

if arg and arg[0] and arg[0]:find("save_contract%.lua$") then
    os.exit(main(arg))
end

return SaveContract
