-- The vendor window and its trade rules over the ROM's own tables: vendor 0's stock and prices
-- (vendorInventories 02:64EA, itemDataTable offsets $E-$F), a purchase taking the price after the give,
-- the refusals (not enough GP, a full inventory, an empty entry), the sell list's price and cannot-sell
-- bit, a sale saturating at $FFFF, and the window returning to the greeting after every transaction.
local Input = require("love.input")
local Inventory = require("love.game.inventory")
local ItemTables = require("love.assets.item_tables")
local Progression = require("love.game.progression")
local ShopWindow = require("love.game.shop_window")
local FullPack = require("love.game.full_pack")
local Vendor = require("love.game.vendor")
local VendorInventories = require("love.assets.vendor_inventories")

local Selftest = {}

local KEY, MATTOCK, CURE, BATTLE_AXE, BROAD_SWORD = 0x1F, 0x3E, 0x09, 2, 1

local function fixture(rom, money)
    local tables = assert(ItemTables.decode_tables(rom))
    local vendors = assert(VendorInventories.decode(rom))
    local inventory = assert(Inventory.new(tables.items, tables.spells, tables.equipment))
    local progression = assert(Progression.new(1, 0, money))
    local sounds = {}
    local window = assert(ShopWindow.new(vendors, tables, function(id)
        sounds[#sounds + 1] = id
        return true
    end))
    window:bind(inventory, progression)
    return window, inventory, progression, sounds, tables, vendors
end

-- One fresh press of `button`, then its release.
local function press(window, button)
    local pressed = window:tick(button)
    assert(pressed.ok, pressed.error)
    if window:is_open() then
        local released = window:tick(0)
        assert(released.ok, released.error)
    end
    return pressed
end

local function choose(window, row)
    for _ = 2, row do press(window, Input.DOWN) end
    return press(window, Input.A)
end

local function check_stock(tables, vendors)
    local stock = assert(Vendor.stock(vendors, tables, 0))
    local expected = { { "Cure", 40 }, { "Pure", 30 }, { "Eyedrp", 60 }, { "Key", 15 } }
    for index, row in ipairs(expected) do
        assert(stock[index].name == row[1] and stock[index].price == row[2],
            string.format("vendor 0 entry %d must be %s at %d GP, not %s at %s", index, row[1], row[2],
                tostring(stock[index].name), tostring(stock[index].price)))
    end
    assert(stock[5].empty and stock[6].empty and stock[7].empty, "vendor 0 sells four things")
    local shop1 = assert(Vendor.stock(vendors, tables, 1))
    assert(shop1[5].kind == "item" and shop1[5].id == MATTOCK and shop1[5].price == 60, "vendor 1 adds the Mattock")
    local armory = assert(Vendor.stock(vendors, tables, 11))
    assert(armory[1].kind == "equipment", "buy IDs from $3A run on into equipmentDataTable")
    return stock
end

function Selftest.run(rom)
    local window, inventory, progression, sounds, tables, vendors = fixture(rom, 50)
    local stock = check_stock(tables, vendors)

    -- The talk that opened the window is still held: it is not a press.
    assert(window:open(0, Input.A).ok and window:is_open() and window.state == ShopWindow.OPTIONS)
    assert(window:tick(Input.A).ok and window.state == ShopWindow.OPTIONS, "a held button is not a press")
    assert(window:tick(0).ok)
    choose(window, 1)
    assert(window.state == ShopWindow.BUY)
    local bought = choose(window, 4)
    assert(bought.outcome == "bought" and progression.money == 35 and inventory:contains_item(KEY),
        "buying the Key takes 15 GP and gives the Key")
    assert(window:view().message == "Bought Key.")
    press(window, Input.B)
    assert(window.state == ShopWindow.OPTIONS, "any button leaves the result for the greeting")

    -- Not enough GP: nothing is given and nothing taken.
    choose(window, 1)
    progression.money = 20
    local short = choose(window, 3)
    assert(short.outcome == "not_enough_money" and progression.money == 20
        and window:view().message == ShopWindow.NOT_ENOUGH_MONEY)
    press(window, Input.A)

    -- An empty entry plays the window error sound and returns to the greeting.
    choose(window, 1)
    local empty = choose(window, 5)
    assert(empty.ok and #sounds == 1 and sounds[1] == Vendor.ERROR_SOUND and window.state == ShopWindow.OPTIONS)

    -- A full inventory refuses before any money is taken.
    for slot = 1, Inventory.ITEM_CAPACITY do
        if inventory.item_slots[slot] == Inventory.EMPTY_ID then
            -- A slot of something the shop does not add to: like things share one.
            inventory.item_slots[slot], inventory.item_amounts[slot] = CURE + 0x18 + slot, 1
        end
    end
    progression.money = 100
    local full = Vendor.buy(stock[1], progression, inventory)
    assert(full.ok and full.outcome == "cannot_carry" and progression.money == 100)
    assert(FullPack.line(full.definition, full.kind_full) == "Pack is full!")
    inventory.item_slots[1], inventory.item_amounts[1] = KEY, 98
    local many = Vendor.buy(stock[4], progression, inventory)
    assert(many.outcome == "cannot_carry" and FullPack.line(many.definition, many.kind_full) == "No more Keys!" and progression.money == 100)

    -- Sell prices: half the table price over the use count, times the uses held.
    local sell_window, sell_inventory, sell_progression = fixture(rom, 0xFFF0)
    assert(sell_inventory:give_item(KEY).added and sell_inventory:give_equipment(BATTLE_AXE).added
        and sell_inventory:give_equipment(BROAD_SWORD).added and sell_inventory:give_item(CURE).added)
    assert(sell_inventory:equip_item(CURE))
    local list = Vendor.sell_list(tables, sell_inventory)
    assert(#list == 2 and list[1].id == KEY and list[1].quantity == 4 and list[1].price == 4
        and list[2].kind == "equipment" and list[2].id == BROAD_SWORD and list[2].price == 30,
        "the sell list holds the Key (15/2/4*4) and the Broad sword (60/2), not the equipped Cure or the unsellable axe")
    assert(sell_window:open(0, 0).ok)
    choose(sell_window, 2)
    assert(sell_window.state == ShopWindow.SELL)
    choose(sell_window, 2)
    assert(sell_window.state == ShopWindow.CONFIRM_SELL)
    choose(sell_window, 1)
    assert(sell_progression.money == 0xFFFF and not sell_inventory:contains_equipment(BROAD_SWORD)
        and sell_window.state == ShopWindow.OPTIONS, "a sale saturates the purse at $FFFF and clears its slot")
    choose(sell_window, 3)
    assert(not sell_window:is_open(), "Exit closes the window")
    print(string.format("shop window: vendor 0 sells Cure/Pure/Eyedrp/Key at %d/%d/%d/%d GP; the Key costs 15 of 50 GP; "
        .. "refusals for GP, capacity and an empty entry; the Key sells for 4 GP and a sale saturates at $FFFF",
        stock[1].price, stock[2].price, stock[3].price, stock[4].price))
    return true
end

return Selftest
