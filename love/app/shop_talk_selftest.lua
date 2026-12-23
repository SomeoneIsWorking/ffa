-- Topple's item shop through App:update (issue 0177): walking north into the salesman at 02(0,0) talks
-- (object touch, A = $08 from the south, C = $81), script_0260 opens vendor 0 or 1 by flag 01.4, and the
-- shop sells the Key and the Mattock. At location 1 (0E.7) the salesman offers the Battle Axe through
-- script_0549's `<13>` Yes / No: Yes takes 150 GP and gives it, and once it is owned sIF_INVENTORY
-- skips the offer.
local App = require("love.app")
local Inventory = require("love.game.inventory")
local Reach = require("love.game.navigation_reach")
local RoomTouch = require("love.app.room_touch_selftest")
local ScriptPointers = require("love.assets.script_pointers")
local Topple = require("love.app.topple_interiors_selftest")

local Selftest = {}

local SALESMAN_SCRIPT, AXE_OFFER_SCRIPT = 0x0260, 0x0549
local BELOW_SALESMAN = { room_x = 0, room_z = 0, x = 112, y = 80 }
local KEY, MATTOCK, INV_AXE_BATTLE = 0x1F, 0x3E, 0x43
local FLAG_MATTOCK_STOCK, FLAG_LOCATION_6, FLAG_LOCATION_7 = 0x0C, 0x76, 0x77

local function tick(app, frames)
    for _ = 1, frames do app:update(App.FIXED_STEP_SECONDS) end
end

local function press(app, key)
    app.input:keypressed(key)
    tick(app, 2)
    app.input:keyreleased(key)
    tick(app, 2)
end

-- Answers every wait and choice with A (Yes) until `done` holds.
local function run_until(app, done, what)
    for _ = 1, 400 do
        if done() then return end
        press(app, "z")
        tick(app, 20)
    end
    error("the salesman's story never reached " .. what)
end

local function talk(app, rom)
    app.input:keypressed("up")
    for _ = 1, 64 do
        tick(app, 1)
        if app.room_story_session and app.room_story_session:is_active() then break end
    end
    app.input:keyreleased("up")
    local session = assert(app.room_story_session, "walking into the salesman must talk")
    local source = assert(ScriptPointers.source_for_index(rom, SALESMAN_SCRIPT))
    assert(session:is_active() and session.runner.frames[1].source_key == source.rom_offset,
        "the salesman runs script_0260")
    assert(session.runner.trigger.player_facing == 0x08 and session.runner.trigger.collision_flags == 0x81,
        "a talk from the south runs with A = $08 and C = $81")
end

local function shop_open(app)
    return function() return app.shop_window:is_open() end
end

local function story_done(app)
    return function() return not app.room_story_session:is_active() and not app.message_controller:view().active end
end

-- From the greeting: Buy, then the `row`th entry, then any button back to the greeting.
local function buy(app, row)
    press(app, "z")
    for _ = 2, row do press(app, "down") end
    press(app, "z")
    local bought = app.shop_window:view().message
    press(app, "z")
    return bought
end

local function exit_shop(app)
    press(app, "x")
    assert(not app.shop_window:is_open(), "B at the greeting leaves the shop")
end

local function walk_below_salesman(app)
    local directions = assert(RoomTouch.path_to(app, BELOW_SALESMAN, function() return false end),
        "no authored path reaches the tile below the salesman")
    for _, direction in ipairs(directions) do
        app.input:keypressed(direction)
        tick(app, Reach.LATTICE_TICKS)
        app.input:keyreleased(direction)
    end
    local at = app.world:source_pixel_position(app.simulation.position)
    assert(at.x == BELOW_SALESMAN.x and at.y == BELOW_SALESMAN.y, "the walk did not reach the salesman")
end

function Selftest.run(filesystem, rom)
    local app = RoomTouch.walk_into_topple(filesystem, rom)
    Topple.enter_house(app, rom, Topple.SHOP_HOUSE)
    assert(app.progression:add_money(400).ok)
    walk_below_salesman(app)

    -- A player still blinking from a blow is class $C1, and only $C9 talks (01:4F9E).
    local below = app.simulation.position
    app.input:keypressed("up")
    for _ = 1, 24 do
        app.player_hurt.timer = 2
        tick(app, 1)
        assert(not (app.room_story_session and app.room_story_session:is_active()), "a hurt player talks")
    end
    app.input:keyreleased("up")
    app.player_hurt:clear()
    assert(app.simulation:place(below))
    talk(app, rom)
    run_until(app, shop_open(app), "the shop")
    local money = app.progression.money
    assert(app.shop_window.vendor_number == 0 and buy(app, 4) == "Bought Key."
        and app.progression.money == money - 15 and app.inventory:contains_item(KEY), "vendor 0 sells the Key for 15 GP")
    exit_shop(app)
    run_until(app, story_done(app), "its end")

    assert(app.progression:set_script_flag(FLAG_MATTOCK_STOCK, true).ok)
    talk(app, rom)
    run_until(app, shop_open(app), "the shop")
    money = app.progression.money
    -- The item table spells it "Mattok".
    assert(app.shop_window.vendor_number == 1 and buy(app, 5) == "Bought Mattok."
        and app.progression.money == money - 60 and app.inventory:contains_item(MATTOCK),
        "with 01.4 set the salesman opens vendor 1, which sells the Mattock for 60 GP")
    exit_shop(app)
    run_until(app, story_done(app), "its end")

    -- Location 1: 0E.6 clear, 0E.7 set.
    assert(app.progression:set_script_flag(FLAG_LOCATION_6, false).ok
        and app.progression:set_script_flag(FLAG_LOCATION_7, true).ok)
    talk(app, rom)
    local offer = assert(ScriptPointers.source_for_index(rom, AXE_OFFER_SCRIPT))
    money = app.progression.money
    run_until(app, function() return app.message_controller:view().choice ~= nil end, "the Battle Axe offer")
    assert(app.room_story_session.runner.frames[2].source_key == offer.rom_offset, "the offer is script_0549")
    run_until(app, shop_open(app), "the shop after the offer")
    assert(app.progression.money == money - 150 and app.inventory:owns(INV_AXE_BATTLE)
        and app.shop_window.vendor_number == 1, "Yes takes 150 GP, gives the Battle Axe and opens vendor 1")
    exit_shop(app)
    run_until(app, story_done(app), "its end")

    talk(app, rom)
    run_until(app, shop_open(app), "the shop")
    assert(app.progression.money == money - 150, "an owned Battle Axe skips the offer")
    exit_shop(app)
    run_until(app, story_done(app), "its end")
    assert(app.inventory:contains_equipment(INV_AXE_BATTLE - Inventory.LAST_ITEM_ID))
    print("shop talk: walking into Topple's salesman runs script_0260 (A = $08, C = $81); vendor 0 sells the "
        .. "Key for 15 GP, vendor 1 (01.4) the Mattock for 60; at location 1 the <13> offer's Yes takes 150 GP "
        .. "for the Battle Axe, and an owned axe skips it")
    return true
end

return Selftest
