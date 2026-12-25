-- What the port makes handier than FFA (docs/plans/0195), through the shipping App by its buttons: things of a kind in one
-- stack, doors that ask for a key or say which they need, the Mattock's button, and the weapon and magic wheels.
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local Inventory = require("love.game.inventory")
local LockedDoor = require("love.app.locked_door")
local MattockButton = require("love.app.mattock_button")
local RoomFlow = require("love.app.room_flow")
local RoomLoad = require("love.app.room_load")
local ScriptEvents = require("love.game.script_events")
local Vendor = require("love.game.vendor")

local Selftest = {}

local CANDY, BATTLE_AXE, SICKLE, FIRE, CURE = 0x1D, 2, 3, 5, 1

local function step(app, count)
    for _ = 1, count or 1 do app:update(App.FIXED_STEP_SECONDS) end
end

-- After a tick with nothing held, which a window waits for.
local function press(app, key)
    step(app)
    app.input:keypressed(key)
    step(app, 2)
    app.input:keyreleased(key)
    step(app, 2)
end

local function amount(app, id)
    local uses, slots = 0, 0
    for slot, stored in ipairs(app.inventory.item_slots) do
        if stored % 0x80 == id then uses, slots = uses + app.inventory.item_amounts[slot], slots + 1 end
    end
    return uses, slots
end

local function put(filesystem, rom, map, x, z, tile_x, tile_y)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    local placed = RoomLoad.place(app, { map = map, room_x = x, room_y = z, tile_x = tile_x, tile_y = tile_y })
    assert(placed.ok, placed.error)
    return app
end

-- Holds a direction until something is said or `ticks` are over, and answers what stands in the window once it waits.
local function walk_and_read(app, key, ticks)
    app.input:keypressed(key)
    for _ = 1, ticks do
        step(app)
        if app.message_controller:is_active() then break end
    end
    app.input:keyreleased(key)
    local view
    for _ = 1, 600 do
        view = app.message_controller:view()
        if view.awaiting_input or view.choice then break end
        step(app)
    end
    return view
end

local function finish(app)
    for _ = 1, 600 do
        if not RoomFlow.script_running(app) and not app.message_controller:is_active() then return end
        step(app)
    end
    error("the story does not end")
end

local function assert_stacks(app)
    local inventory = app.inventory
    for _ = 1, 3 do assert(inventory:give_item(CANDY).added) end
    local uses, slots = amount(app, CANDY)
    assert(uses == 3 and slots == 1, "three candies share a slot")
    assert(inventory:equip_item(CANDY) and inventory:consume_equipped_item().remaining == 2 and inventory.equipped_item_id ~= 0,
        "eating one leaves the rest in hand")
    inventory:remove_item(CANDY)
    inventory:consume_equipped_item()
    assert(amount(app, CANDY) == 0 and inventory.equipped_item_id == 0)
    inventory:give_item(LockedDoor.KEY)
    local each = amount(app, LockedDoor.KEY)
    while inventory:give_item(LockedDoor.KEY).added do end
    uses, slots = amount(app, LockedDoor.KEY)
    assert(slots == 1 and uses <= 99 and uses + each > 99, "a full stack takes no more")
    -- A save from before stacks holds one slot a thing.
    inventory.item_slots[1], inventory.item_amounts[1], inventory.item_slots[2], inventory.item_amounts[2] = CANDY, 1, CANDY, 1
    for slot = 3, #inventory.item_slots do inventory.item_slots[slot], inventory.item_amounts[slot] = 0, 0 end
    inventory:combine_items()
    uses, slots = amount(app, CANDY)
    assert(uses == 2 and slots == 1, "an older save's things are put together")
end

-- What only the story asks for: a page of its own, beside a full pack, never in the shop's hands, and found by the scripts.
local function assert_key_items(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local inventory, menu, BONE, MIRROR, OIL, RUBY = app.inventory, app.player_menu, 0x20, 0x27, 0x2D, 0x3F
    for slot = 1, Inventory.ITEM_CAPACITY do inventory.item_slots[slot], inventory.item_amounts[slot] = CANDY, 99 end
    assert(not inventory:give_item(RUBY).added, "the Ruby is there to be sold and needs a place")
    for _, id in ipairs({ BONE, MIRROR, OIL, OIL }) do assert(inventory:give_item(id).added, "a full pack has room for the story's things") end
    assert(table.concat(inventory.key_items, ",") == "32,39,45", "one of each is kept")
    local tables = { items = inventory.item_definitions, equipment = inventory.equipment_definitions }
    for _, entry in ipairs(Vendor.sell_list(tables, inventory)) do
        assert(entry.kind ~= "item" or not Inventory.KEY_ITEMS[entry.id], "a shop is not offered the story's things")
    end
    app.progression.money = 1000
    local again = Vendor.buy({ kind = "item", id = OIL, name = "Oil", price = 500 }, app.progression, inventory)
    assert(again.outcome == "have_one" and app.progression.money == 1000, "a second one is not paid for")
    menu.open, menu.page = true, menu.KEYS
    local view = menu:view(inventory.item_definitions, inventory.spell_definitions, inventory.equipment_definitions)
    assert(#view.options == 3 and view.options[2].label:find("^Mirror") and view.options[1].icon == "KEY")
    menu:close()
    -- The story asks for it in hand and takes it away (sIF_EQUIPED, sTAKE_EQUIPED_ITEM; sTAKE_ITEM).
    local events = ScriptEvents.new(app.progression, inventory)
    assert(events:execute({ op = "if_equipped", conditions = { OIL } }).matched and inventory:consume_item(inventory.asked_item_id).ok)
    assert(events:execute({ op = "remove_item", table_index = MIRROR - 9 }).removed)
    assert(not events:execute({ op = "if_equipped", conditions = { OIL } }).matched and table.concat(inventory.key_items, ",") == "32")
    -- A save from before the page has them among the items, one perhaps in hand.
    local old = inventory:snapshot()
    old.key_items, old.equipped_item_id = nil, OIL
    old.item_slots[2], old.item_amounts[2], old.item_slots[5], old.item_amounts[5] = OIL, 1, BONE, 1
    assert(inventory:restore(old).ok)
    inventory:combine_items()
    assert(table.concat(inventory.key_items, ",") == "45,32" and inventory.item_slots[2] == 0 and inventory.item_slots[5] == 0
        and inventory.equipped_item_id == 0, "an older save's story things move to their page")
end

-- 09(0,1)'s east door is an ordinary locked one.
local function assert_key_door(filesystem, rom)
    local app = put(filesystem, rom, 0x09, 0, 1, 12, 7)
    local function open() return app.room_session.doors.states % 2 == 1 end
    local view = walk_and_read(app, "right", 300)
    assert(view.text:find("Locked") and not view.choice and not open(), "without a key the door is only locked")
    press(app, "z"); finish(app)
    app.inventory:give_item(LockedDoor.KEY)
    local uses = amount(app, LockedDoor.KEY)
    press(app, "left")
    view = walk_and_read(app, "right", 300)
    assert(view.choice and view.text:find("Use a Key?", 1, true), "with one it asks, whatever is in hand")
    press(app, "x"); finish(app)
    assert(not open() and amount(app, LockedDoor.KEY) == uses, "No spends nothing")
    press(app, "left")
    assert(walk_and_read(app, "right", 300).choice)
    press(app, "z"); finish(app)
    assert(open() and amount(app, LockedDoor.KEY) == uses - 1, "Yes opens it for one use")
end

-- 00(14,8)'s cave wants the Bronze Key.
local function assert_special_door(filesystem, rom)
    local app = put(filesystem, rom, 0x00, 14, 8, 10, 6)
    local view = walk_and_read(app, "up", 200)
    assert(view.text:find("special key", 1, true) and not view.choice, "a cave with a key of its own says so, not: " .. view.text)
    press(app, "z"); finish(app)
    app.inventory:give_item(LockedDoor.BRONZE_KEY)
    app.input:keypressed("down"); step(app, 24); app.input:keyreleased("down")
    app.input:keypressed("up")
    for _ = 1, 600 do
        if app.room_session.location.map == 0x09 then break end
        step(app)
    end
    app.input:keyreleased("up")
    assert(app.room_session.location.map == 0x09 and app.inventory.equipped_item_id == 0, "and opens for the key in the pack, unasked")
    assert(app.inventory:contains_item(LockedDoor.BRONZE_KEY), "which is kept")
end

-- 0D(0,5): a rock at (3,3), with open floor west of it.
local function assert_mattock(filesystem, rom)
    local app = put(filesystem, rom, 0x0D, 0, 5, 2, 7)
    app.inventory:give_item(MattockButton.ITEM)
    local uses = amount(app, MattockButton.ITEM)
    press(app, "left")
    press(app, "s")
    assert(amount(app, MattockButton.ITEM) == uses and not app.attack_runtime:is_active(), "a press with no rock before it does nothing")
    app.input:keypressed("right")
    for _ = 1, 120 do step(app) if MattockButton.rock_ahead(app) then break end end
    app.input:keyreleased("right")
    step(app, 10)
    assert(MattockButton.ready(app), "the rock is before the player")
    press(app, "s")
    step(app, 60)
    assert(amount(app, MattockButton.ITEM) == uses - 1 and not MattockButton.rock_ahead(app), "a press breaks the rock for one use")
    assert(app.inventory.equipped_item_id == 0, "with nothing taken in hand")
end

local function assert_wheels(app)
    local inventory, wheel = app.inventory, app.quick_wheel
    local sword = inventory.equipped_weapon_id
    app.input:keypressed("d")
    step(app)
    assert(not wheel:is_open(), "a wheel with nothing in it stays shut")
    app.input:keyreleased("d")
    inventory:give_equipment(BATTLE_AXE); inventory:give_equipment(SICKLE)
    app.input:keypressed("a")
    step(app)
    assert(wheel:is_open() and #wheel.entries == 3 and wheel.entries[wheel.cursor].id == sword, "the wheel opens on what is in hand")
    local at = app.simulation.position
    app.input:keypressed("right"); step(app, 8); app.input:keyreleased("right")
    assert(app.simulation.position == at, "the game stands still behind it")
    assert(inventory.equipped_weapon_id == sword)
    local pointed = wheel.entries[wheel.cursor].id
    app.input:keyreleased("a")
    step(app)
    assert(pointed ~= sword and not wheel:is_open() and inventory.equipped_weapon_id == pointed
        and app.player_combat.weapon_id == pointed, "letting go takes the pointed weapon in hand")
    app.input:keypressed("a"); step(app); press(app, "z"); press(app, "x")
    app.input:keyreleased("a"); step(app)
    assert(inventory.equipped_weapon_id == pointed, "B leaves it be")
    inventory:give_magic(CURE); inventory:give_magic(FIRE)
    app.input:keypressed("d"); step(app); app.input:keypressed("down"); step(app, 2)
    app.input:keyreleased("down"); app.input:keyreleased("d"); step(app)
    assert(inventory.equipped_magic_id == FIRE, "the magic wheel chooses what the cast button casts")
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    assert_stacks(app)
    assert_wheels(app)
    assert_key_items(filesystem, rom)
    assert_key_door(filesystem, rom)
    assert_special_door(filesystem, rom)
    assert_mattock(filesystem, rom)
    print("handier than FFA: things stack, a locked door asks for its key or says it needs a special one, the Mattock's button "
        .. "breaks only a rock, and two wheels choose weapon and magic")
    return true
end

return Selftest
