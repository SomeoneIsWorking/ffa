-- A vendor's trade rules (bank02's wVendor* tables): the buy list call_02_55c6 builds, purchaseFromVendor
-- 02:5086 and finalizePurchase 02:50B5, the sell list jp_02_54a6 builds and sellToVendor 02:51FB with
-- vendorRemoveSoldItem 02:523C. Buy IDs are one-based over itemDataTable and run on into
-- equipmentDataTable from $3A (the two tables are contiguous at 02:5E5A and 02:61EA).
local GearUpgrade = require("love.game.gear_upgrade")
local Inventory = require("love.game.inventory")

local Vendor = {}

-- A buy ID + 8 is the unified inventory ID: the eight spells come first.
Vendor.UNIFIED_ID_OFFSET = 8
-- playWindowErrorSound 02:7A1F.
Vendor.ERROR_SOUND = 0x0E

-- The definition, inventory kind and inventory ID a buy ID names.
function Vendor.lookup(item_tables, buy_id)
    local kind, id = Inventory.resolve_unified(buy_id + Vendor.UNIFIED_ID_OFFSET)
    if kind == "equipment" then return item_tables.equipment[id], kind, id end
    return item_tables.items[id], kind, id
end

-- call_02_55c6: the seven entries, each priced by getBuyFromVendorPrice 02:56B1 (offsets $E-$F).
function Vendor.stock(vendors, item_tables, vendor_number)
    local buy_ids = vendors[vendor_number]
    if not buy_ids then return nil, string.format("vendor %d is not in vendorInventories", vendor_number) end
    local entries = {}
    for index, buy_id in ipairs(buy_ids) do
        if buy_id == 0 then
            entries[index] = { empty = true }
        else
            local definition, kind, id = Vendor.lookup(item_tables, buy_id)
            if not definition then
                return nil, string.format("vendor %d buy ID $%02x has no decoded record", vendor_number, buy_id)
            end
            entries[index] = { buy_id = buy_id, kind = kind, id = id, name = definition.name, icon = definition.icon,
                price = definition.price }
        end
    end
    return entries
end

-- purchaseFromVendor and finalizePurchase: money is checked before the give, a full inventory refuses
-- before any money is taken, and the price is taken only after the give lands.
function Vendor.buy(entry, progression, inventory)
    if entry.empty then return { ok = true, outcome = "empty", sound = Vendor.ERROR_SOUND } end
    if progression.money < entry.price then return { ok = true, outcome = "not_enough_money" } end
    if Inventory.KEY_ITEMS[entry.id] and entry.kind == "item" and inventory:contains_item(entry.id) then
        return { ok = true, outcome = "have_one" }
    end
    local given
    if entry.kind == "item" then
        given = inventory:give_item(entry.id)
    else
        given = GearUpgrade.give(inventory, entry.id)
    end
    if not given.ok then return given end
    if not given.added then return { ok = true, outcome = "cannot_carry", definition = given.definition, kind_full = given.kind_full } end
    local taken = progression:take_money(entry.price)
    if not taken.ok then return taken end
    if given.gold then
        local gained = progression:add_money(given.gold)
        if not gained.ok then return gained end
    end
    return { ok = true, outcome = "bought", name = entry.name, money = progression.money, replaced = given.replaced }
end

-- Inventory slots the guest's inventories do not hold: the port keeps equipped gear and the equipped
-- item in their slots, where the guest moves them out to wEquipped*.
local function equipped_slots(slots, equipped_ids)
    local skipped = {}
    for _, equipped in ipairs(equipped_ids) do
        if equipped ~= 0 then
            for slot, stored in ipairs(slots) do
                if not skipped[slot] and stored == equipped then
                    skipped[slot] = true
                    break
                end
            end
        end
    end
    return skipped
end

-- 02:5572-02:55AA: half the table price, divided by the item's use count (divMod 00:2B8B leaves the
-- value whole for a zero divisor), times the amount held; MultiplyHL_by_A keeps sixteen bits.
local function sell_price(definition, quantity)
    local price = math.floor(definition.price / 2)
    if definition.default_amount ~= 0 then price = math.floor(price / definition.default_amount) end
    return price * quantity % 0x10000
end

-- jp_02_54a6's Sell branch: every item then every equipment entry without the cannot-sell bit, in slot
-- order. An item held with zero uses still sells as one.
function Vendor.sell_list(item_tables, inventory)
    local entries = {}
    local skipped = equipped_slots(inventory.item_slots, { inventory.equipped_item_id })
    for slot, stored in ipairs(inventory.item_slots) do
        local id = stored % 0x80
        local definition = id ~= 0 and not skipped[slot] and item_tables.items[id]
        if definition and not definition.unsellable then
            -- One of a stack is sold at a time.
            local quantity = math.max(1, math.min(inventory.item_amounts[slot], math.max(1, definition.default_amount)))
            entries[#entries + 1] = { kind = "item", slot = slot, id = id, name = definition.name, icon = definition.icon,
                quantity = quantity, price = sell_price(definition, quantity) }
        end
    end
    skipped = equipped_slots(inventory.equipment_slots, { inventory.equipped_weapon_id,
        inventory.equipped_armor_id, inventory.equipped_helm_id, inventory.equipped_shield_id })
    for slot, id in ipairs(inventory.equipment_slots) do
        local definition = id ~= 0 and not skipped[slot] and item_tables.equipment[id]
        if definition and not definition.unsellable then
            entries[#entries + 1] = { kind = "equipment", slot = slot, id = id, name = definition.name, icon = definition.icon,
                quantity = 1, price = sell_price(definition, 1) }
        end
    end
    return entries
end

-- sellToVendor: the price saturates at $FFFF and the sold slot is cleared in place.
function Vendor.sell(entry, progression, inventory)
    local cleared
    if entry.kind == "item" then
        cleared = { ok = inventory:remove_item(entry.id), error = "the item to sell is gone" }
    else
        cleared = inventory:clear_equipment_slot(entry.slot)
    end
    if not cleared.ok then return cleared end
    local gained = progression:add_money(entry.price)
    if not gained.ok then return gained end
    return { ok = true, outcome = "sold", money = progression.money }
end

return Vendor
