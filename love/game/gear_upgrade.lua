-- New gear that is better in every way takes the place of what it is better than, worn or in the pack (plan 0195). The old piece
-- pays what a shop gives for it. FFA keeps every piece until it is sold.
local Codes = require("love.assets.ffa_text_codes")
local Inventory = require("love.game.inventory")

local GearUpgrade = {}

-- Never gone and never in another's place: the Sickle, the Chain and the Morning Star, which clear or pull what nothing else does;
-- the Rusty Sword, which becomes the Excalibur.
local TOOLS = { [3] = true, [4] = true, [8] = true, [14] = true }
-- Never gone: the Silver pieces, which Gaia's mouth opens for when worn (script_027a), and the Blood Sword, which heals who strikes
-- with it (love/game/attack_hit.lua).
local KEPT = { [5] = true, [9] = true, [19] = true, [30] = true, [41] = true }
local WORN_FIELDS = { "equipped_weapon_id", "equipped_armor_id", "equipped_helm_id", "equipped_shield_id" }

-- textCtrlCodes: open the window, wait for a press, clear it, close it.
local OPEN, WAIT, CLEAR, CLOSE = "\x10", "\x12", "\x1B", "\x11"

-- Whether every bit of `part` is in `whole`.
local function covers(whole, part)
    for bit = 0, 7 do
        local value = 2 ^ bit
        if math.floor(part / value) % 2 == 1 and math.floor(whole / value) % 2 == 0 then return false end
    end
    return true
end

-- Whether gear `new_id` does all that `old_id` does, and more. FFA's picture tells the kind; a shield is as good as the elements
-- it stops, everything else as its power, and a weapon strikes with the same element.
function GearUpgrade.is_upgrade(definitions, new_id, old_id)
    local new, old = definitions[new_id], definitions[old_id]
    if not new or not old or new_id == old_id or TOOLS[new_id] or TOOLS[old_id] or KEPT[old_id] then return false end
    if new.category_flags ~= old.category_flags or new.icon ~= old.icon or not covers(new.bonus_mask, old.bonus_mask) then return false end
    if new.category_flags % (Inventory.CATEGORY_SHIELD * 2) >= Inventory.CATEGORY_SHIELD then
        return new.element_mask ~= old.element_mask and covers(new.element_mask, old.element_mask)
    end
    -- Armour and helmets carry their power in the element byte again.
    local strikes = new.category_flags % (Inventory.CATEGORY_WEAPON * 2) == Inventory.CATEGORY_WEAPON
    return new.power > old.power and (not strikes or new.element_mask == old.element_mask)
end

-- Gives a piece of gear. `replaced` lists what went for it, each { definition, gold }, and `gold` is what the caller has to pay.
function GearUpgrade.give(inventory, equipment_id)
    local given = inventory:give_equipment(equipment_id)
    if not given.ok or not given.added then return given end
    local definitions = inventory.equipment_definitions
    for _, field in ipairs(WORN_FIELDS) do
        if GearUpgrade.is_upgrade(definitions, equipment_id, inventory[field]) then
            -- The worn piece trades places with the new one, and goes from the pack below.
            inventory:equip_equipment(equipment_id)
            local refreshed = inventory.worn_changed and inventory.worn_changed()
            if refreshed and not refreshed.ok then return refreshed end
        end
    end
    for slot, old_id in ipairs(inventory.equipment_slots) do
        if GearUpgrade.is_upgrade(definitions, equipment_id, old_id) then
            local old = definitions[old_id]
            local gold = old.unsellable and 0 or math.floor(old.price / 2)
            inventory:clear_equipment_slot(slot)
            given.replaced = given.replaced or {}
            given.replaced[#given.replaced + 1] = { definition = old, gold = gold }
            given.gold = (given.gold or 0) + gold
        end
    end
    return given
end

-- Whether the player owns something better than gear a story asks after; `id` is a unified inventory ID.
function GearUpgrade.stands_for(inventory, id)
    local kind, equipment_id = Inventory.resolve_unified(id)
    if kind ~= "equipment" then return false end
    local owned = { unpack(inventory.equipment_slots) }
    for _, field in ipairs(WORN_FIELDS) do owned[#owned + 1] = inventory[field] end
    for _, own in ipairs(owned) do
        if GearUpgrade.is_upgrade(inventory.equipment_definitions, own, equipment_id) then return true end
    end
    return false
end

-- FFA's letters have no plus.
local function paid(gold) return "You get " .. gold .. " GP." end

-- The window after a gift's own, a page for each piece that went; nil when none did.
function GearUpgrade.message(result)
    if not result.replaced then return nil end
    local pages = {}
    for index, piece in ipairs(result.replaced) do
        pages[index] = Codes.encode_lines("Replaces ") .. (piece.definition.icon and Codes.icon_text(piece.definition.icon) or "")
            .. Codes.encode_lines(piece.definition.name:match("^%s*(.-)%s*$") .. "." .. (piece.gold > 0 and "\n" .. paid(piece.gold) or ""))
    end
    return { kind = "message", bytes = OPEN .. table.concat(pages, WAIT .. CLEAR) .. WAIT .. CLOSE }
end

-- The shop's, behind "Bought ....": empty when nothing went.
function GearUpgrade.line(result)
    local names, gold = {}, 0
    for index, piece in ipairs(result.replaced or {}) do
        names[index], gold = piece.definition.name:match("^%s*(.-)%s*$"), gold + piece.gold
    end
    if #names == 0 then return "" end
    return " Replaces " .. table.concat(names, " and ") .. "." .. (gold > 0 and " " .. paid(gold) or "")
end

return GearUpgrade
