local Equipment = require("love.assets.equipment")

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

return PlayerCombat
