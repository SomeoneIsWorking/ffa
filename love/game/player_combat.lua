local Equipment = require("love.assets.equipment")
local PlayerStatus = require("love.game.player_status")

local PlayerCombat = {}

PlayerCombat.WEAPON_ID = 1
PlayerCombat.HELM_ID = 39
PlayerCombat.ARMOR_ID = 17
PlayerCombat.SHIELD_ID = 28
PlayerCombat.CATEGORY_WEAPON = 0x01
PlayerCombat.CATEGORY_ARMOR = 0x02
PlayerCombat.CATEGORY_HELM = 0x04
PlayerCombat.CATEGORY_SHIELD = 0x08
PlayerCombat.STARTING_HP = 19
local EQUIPPED_FIELDS = { "weapon_id", "helm_id", "armor_id", "shield_id" }

local function failure(message)
    return nil, message
end

local function require_category(definitions, item_id, category, label)
    local definition = definitions[item_id]
    if not definition then
        return nil, string.format("new-game %s ID %d is missing from the decoded equipment table",
            label, item_id)
    end
    if math.floor(definition.category_flags / category) % 2 ~= 1 then
        return nil, string.format("new-game %s ID %d has the wrong FFA category", label, item_id)
    end
    return definition
end

function PlayerCombat.from_equipment(definitions)
    if type(definitions) ~= "table" then
        return failure("player combat requires decoded equipment definitions")
    end
    local weapon, weapon_error = require_category(definitions, PlayerCombat.WEAPON_ID,
        PlayerCombat.CATEGORY_WEAPON, "weapon")
    if not weapon then
        return failure(weapon_error)
    end
    local helm, helm_error = require_category(definitions, PlayerCombat.HELM_ID,
        PlayerCombat.CATEGORY_HELM, "helm")
    if not helm then
        return failure(helm_error)
    end
    local armor, armor_error = require_category(definitions, PlayerCombat.ARMOR_ID,
        PlayerCombat.CATEGORY_ARMOR, "armor")
    if not armor then
        return failure(armor_error)
    end
    local shield, shield_error = require_category(definitions, PlayerCombat.SHIELD_ID,
        PlayerCombat.CATEGORY_SHIELD, "shield")
    if not shield then
        return failure(shield_error)
    end
    local total_ap = (2 + weapon.power) % 256
    local total_dp = (2 + helm.power + armor.power) % 256
    return {
        definitions = definitions,
        weapon_id = PlayerCombat.WEAPON_ID,
        helm_id = PlayerCombat.HELM_ID,
        armor_id = PlayerCombat.ARMOR_ID,
        shield_id = PlayerCombat.SHIELD_ID,
        attack_power = total_ap,
        total_ap = total_ap,
        total_dp = total_dp,
        attack_elements = weapon.element_mask,
        weapon_bonus_elements = weapon.bonus_mask,
        elemental_resistances = armor.bonus_mask,
        shield_elements = shield.element_mask,
        main_game_state = 0,
        will_charge = 1,
        player_hp = PlayerCombat.STARTING_HP,
    }
end

function PlayerCombat.from_rom(rom)
    local tables, error_message = Equipment.decode_tables(rom)
    if not tables then
        return failure(error_message)
    end
    return PlayerCombat.from_equipment(tables.equipment)
end

-- bank02 moogleTempZeroDP $78b5-$78c5 exposes zero defense while the Moogle bit is set, and the
-- equipment recompute at $4f79-$4f8f re-runs that zero every time it derives a new base. `status` is
-- the authoritative player-status owner; nothing is persisted here, so the base is always re-derived
-- from the current stats and equipment and a clear or an expiry restores exactly that latest value.
local function moogle_active(status)
    if status == nil then return false end
    if type(status) == "number" then
        if status ~= math.floor(status) or status < 0 or status > 0xFF then
            return nil, "player status flags must be an unsigned byte"
        end
        return math.floor(status / PlayerStatus.MOOGLE) % 2 == 1
    end
    if type(status.has) ~= "function" then
        return nil, "player status consequence needs the player status owner"
    end
    return status:has(PlayerStatus.MOOGLE)
end

function PlayerCombat.refresh(combat, stats, status)
    if type(combat) ~= "table" or type(stats) ~= "table"
        or type(stats.power) ~= "number" or stats.power ~= math.floor(stats.power)
        or stats.power < 0 or stats.power > 0xFF or type(stats.stamina) ~= "number"
        or stats.stamina ~= math.floor(stats.stamina) or stats.stamina < 0 or stats.stamina > 0xFF then
        return { ok = false, error = "combat refresh requires bounded Power and Stamina" }
    end
    local moogle, moogle_error = moogle_active(status)
    if moogle == nil then
        return { ok = false, error = moogle_error }
    end
    local definitions = combat.definitions
    local weapon, helm, armor, shield = definitions[combat.weapon_id], definitions[combat.helm_id],
        definitions[combat.armor_id], definitions[combat.shield_id]
    if not weapon or not helm or not armor or not shield then
        return { ok = false, error = "combat refresh requires the equipped definitions" }
    end
    combat.total_ap = (stats.power + weapon.power) % 256
    combat.attack_power = combat.main_game_state == 5 and math.floor(combat.total_ap * 3 / 4)
        or combat.total_ap
    local base_dp = (stats.stamina + helm.power + armor.power) % 256
    combat.total_dp = moogle and 0 or base_dp
    combat.attack_elements, combat.weapon_bonus_elements = weapon.element_mask, weapon.bonus_mask
    combat.elemental_resistances, combat.shield_elements = armor.bonus_mask, shield.element_mask
    return { ok = true, total_ap = combat.total_ap, attack_power = combat.attack_power,
        base_dp = base_dp, total_dp = combat.total_dp, moogle_active = moogle }
end

function PlayerCombat.refresh_from_inventory(combat, inventory, stats, status)
    if type(combat) ~= "table" or type(combat.definitions) ~= "table" or type(inventory) ~= "table" then
        return { ok = false, error = "combat refresh requires the inventory owner" }
    end
    local loadout = { weapon_id = inventory.equipped_weapon_id, helm_id = inventory.equipped_helm_id,
        armor_id = inventory.equipped_armor_id, shield_id = inventory.equipped_shield_id }
    local categories = { weapon_id = PlayerCombat.CATEGORY_WEAPON, helm_id = PlayerCombat.CATEGORY_HELM,
        armor_id = PlayerCombat.CATEGORY_ARMOR, shield_id = PlayerCombat.CATEGORY_SHIELD }
    -- bank02 jp_02_5877 $5877-$587d stores the menu's new function and only then calls calulateAPDP
    -- $57d6-$57fd, so the guest re-derives AP and DP once the whole equipped set is in place. Every
    -- slot is therefore validated before any of them is committed, so a rejected loadout cannot
    -- leave the projections half-re-derived from a mixture of two sets.
    for _, field in ipairs(EQUIPPED_FIELDS) do
        local definition = combat.definitions[loadout[field]]
        if not definition or math.floor(definition.category_flags / categories[field]) % 2 ~= 1 then
            return { ok = false, error = "inventory loadout has an invalid " .. field }
        end
    end
    for _, field in ipairs(EQUIPPED_FIELDS) do
        combat[field] = loadout[field]
    end
    return PlayerCombat.refresh(combat, stats, status)
end

function PlayerCombat.resolve_magic_power(equipped_id, spell_definitions, wisdom, level_up_wisdom)
    if type(equipped_id) ~= "number" or equipped_id < 1 or equipped_id > 0x41
        or type(wisdom) ~= "number" or wisdom < 0 or wisdom > 0xFF
        or type(level_up_wisdom) ~= "number" or level_up_wisdom < 0 or level_up_wisdom > 0xFF then
        return { ok = false, error = "magic selection and Wisdom inputs are outside source byte ranges" }
    end
    local base_power
    if equipped_id >= 0x17 and equipped_id <= 0x1C then
        base_power = equipped_id
    elseif equipped_id <= 8 and spell_definitions[equipped_id] then
        base_power = spell_definitions[equipped_id].power
    else
        return { ok = false, error = "magic selection has no decoded source power" }
    end
    local current = (base_power + level_up_wisdom) % 256
    return { ok = true, base_power = base_power, current_magic_power = current,
        total_magic_power = math.min(current + wisdom, 0xFF) }
end

return PlayerCombat
