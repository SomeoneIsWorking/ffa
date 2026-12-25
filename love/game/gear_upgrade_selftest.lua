-- Which gear takes the place of which, on the ROM's own table, and what comes of it at a chest and in the shop (plan 0195).
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local Codes = require("love.assets.ffa_text_codes")
local GearUpgrade = require("love.game.gear_upgrade")
local RoomFlow = require("love.app.room_flow")
local Runner = require("love.game.npc_chest_script_runner")
local Scripts = require("love.assets.room_scripts")
local ScriptEvents = require("love.game.script_events")
local Vendor = require("love.game.vendor")

local Selftest = {}

-- What each piece takes the place of; every other piece of the forty takes nobody's.
local REPLACES = { [7] = "2", [13] = "2 7", [9] = "1", [10] = "1", [18] = "17", [19] = "17 18", [20] = "17 18", [21] = "17 18 20 25",
    [22] = "17 18 20 25", [23] = "17 18 20 25", [24] = "17 18 20 23 25", [25] = "17 18 20", [29] = "28", [30] = "28 29", [31] = "28 29",
    [32] = "28 29 35", [33] = "28 29 35", [34] = "28 29 31 32 33 35 36", [35] = "28 29", [36] = "28 29 31 35", [40] = "39",
    [41] = "39 40", [42] = "39 40", [43] = "39 40 42", [44] = "39 40 42 43" }

local function assert_table(definitions)
    for new_id in pairs(definitions) do
        local worse = {}
        for old_id = 1, #definitions do
            if GearUpgrade.is_upgrade(definitions, new_id, old_id) then worse[#worse + 1] = old_id end
        end
        assert(table.concat(worse, " ") == (REPLACES[new_id] or ""), "gear " .. new_id .. " replaces " .. table.concat(worse, " "))
    end
end

-- What a chest with this piece says, window by window, for a hero with a purse of 1000.
local function open_chest(app, equipment_id)
    app.progression.money = 1000
    local events = ScriptEvents.new(app.progression, app.inventory)
    local chest = Runner.new({ programs = { { instructions = { { op = "give_equipment", operand = equipment_id - 1 },
        { op = "message", bytes = "Found" }, { op = "end" } } } } }, events, app.random_state)
    assert(chest:start(1).ok)
    local said = {}
    for _ = 1, 20 do
        local step = chest:tick()
        assert(step.ok, step.error)
        if step.state == Runner.COMPLETED then return said end
        if step.state == Runner.WAITING_MESSAGE then
            said[#said + 1] = step.pending.bytes
            assert(chest:acknowledge_message().ok)
        end
    end
    error("the chest does not end")
end

-- FFA's own script of the chest with the Dragon armour, by the App and its buttons.
local function assert_story_chest(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    app.touched_object_id = app.room_npc_lifecycle:collision_targets()[1].object_id
    local money, said = app.progression.money, {}
    assert(RoomFlow.start_story(app, app.room_session.current, assert(Scripts.story_for_index(rom, 0x432)),
        { player_facing = 0, collision_flags = 0xC9 }).ok)
    for tick = 1, 1200 do
        local view = app.message_controller:view()
        if view.awaiting_input and said[#said] ~= view.text then said[#said + 1] = view.text end
        if tick % 20 == 0 then app.input:keypressed("z") elseif tick % 20 == 4 then app.input:keyreleased("z") end
        app:update(App.FIXED_STEP_SECONDS)
        if not app.room_story_session:is_active() then break end
    end
    assert(table.concat(said, "|") == "Found [ARMOR]Dragon!|Replaces [ARMOR]Bronze.\nYou get 55 GP.", table.concat(said, "|"))
    assert(app.inventory.equipped_armor_id == 23 and app.player_combat.armor_id == 23 and app.progression.money == money + 55)
end

function Selftest.run(filesystem, rom)
    assert_story_chest(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local inventory, combat = app.inventory, app.player_combat
    assert_table(inventory.equipment_definitions)

    -- Bronze is worn at the start, Iron lies in the pack: both go for the Dragon armour, which is put on.
    assert(inventory.equipped_armor_id == 17 and inventory:give_equipment(18).added and inventory:give_equipment(19).added)
    local said = open_chest(app, 23)
    assert(#said == 2 and said[1] == "Found" and said[2]:find(Codes.encode_lines("Iron.\nYou get 157 GP."), 1, true)
        and said[2]:find(Codes.encode_lines("Bronze.\nYou get 55 GP."), 1, true), "the second window names both")
    assert(inventory.equipped_armor_id == 23 and combat.armor_id == 23 and app.progression.money == 1000 + 157 + 55)
    assert(not inventory:contains_equipment(17) and not inventory:contains_equipment(18) and inventory:contains_equipment(19),
        "Silver, which Gaia asks for, stays")
    -- Less, or other, gear lies down beside what is worn and says nothing.
    assert(#open_chest(app, 21) == 1 and inventory.equipped_armor_id == 23 and inventory:contains_equipment(21))

    -- The axes: no shop takes the Battle Axe, so nothing is paid; who asks for it finds the better one.
    local events, BATTLE = ScriptEvents.new(app.progression, inventory), 0x43
    assert(not events:execute({ op = "if_inventory", conditions = { BATTLE } }).matched)
    assert(inventory:give_equipment(2).added)
    said = open_chest(app, 7)
    assert(#said == 2 and said[2]:find(Codes.encode_lines("Battle."), 1, true) and not said[2]:find(Codes.encode_lines("GP"), 1, true)
        and app.progression.money == 1000)
    assert(events:execute({ op = "if_inventory", conditions = { BATTLE } }).matched and not inventory:contains_equipment(2))
    assert(not events:execute({ op = "if_equipped", conditions = { BATTLE } }).matched, "gear asked for in hand is that gear")

    -- The Broad Sword in hand goes for the Blood Sword, and that for nothing.
    assert(inventory.equipped_weapon_id == 1 and #open_chest(app, 9) == 2 and inventory.equipped_weapon_id == 9 and combat.weapon_id == 9)
    assert(#open_chest(app, 10) == 1 and inventory.equipped_weapon_id == 9)

    -- The shop says it in one line.
    app.progression.money = 1000
    local before = inventory.equipped_helm_id
    local bought = Vendor.buy({ kind = "equipment", id = 42, name = "Gold", price = 680 }, app.progression, inventory)
    assert(before == 39 and bought.outcome == "bought" and inventory.equipped_helm_id == 42 and app.progression.money == 1000 - 680 + 32)
    assert(GearUpgrade.line(bought) == " Replaces Bronze. You get 32 GP.", GearUpgrade.line(bought))
    print("gear upgrade: the ROM's forty pieces replace what they should, worn and in the pack, at a chest and in the shop")
    return true
end

return Selftest
