-- A secret wall through the shipping App: 09(3,2)'s west side has a keeper no sword hurts; a Mattock kills it, its script opens
-- the wall (love/app/npc_death_script.lua), and the player walks through and back.
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local RoomFlow = require("love.app.room_flow")
local RoomLoad = require("love.app.room_load")

local Selftest = {}

local MATTOCK, WEST = 0x3E, 1

local function step(app, count)
    for _ = 1, count or 1 do app:update(App.FIXED_STEP_SECONDS) end
end

local function press(app, key)
    app.input:keypressed(key); step(app, 2)
    app.input:keyreleased(key); step(app, 60)
end

-- Leaves the room its keepers only: where its monsters stand is chance, and they would fight the player in the way through.
local function send_monsters_away(app)
    local keeper
    for _, target in ipairs({ unpack(app.targets) }) do
        if target.collision_flags == 0x81 then keeper = target
        else
            assert(app.room_npc_lifecycle:release_source_actor(target.object_id).ok)
            assert(app.npc_runtime:retire_defeated_source(target.object_id).ok)
        end
    end
    return keeper
end

local function open(app) return math.floor(app.room_session.doors.states / 2 ^ WEST) % 2 == 1 end

-- 08(2,7)'s wall is to the north. A hero who leans on it, from wherever along it, leaves its keeper there (issue 0230).
local function assert_leaning_keeps_it(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    assert(RoomLoad.place(app, { map = 0x08, room_x = 2, room_y = 7, tile_x = 9, tile_y = 7 }).ok)
    assert(RoomFlow.activate(app, true).ok)
    Activation.finish_story(app)
    local keeper = send_monsters_away(app)
    assert(keeper, "the wall has its keeper")
    for sixteenth = -8, 8 do
        app.simulation.position = { x = 25 + sixteenth / 16, y = app.simulation.position.y, z = 58.5 }
        app.input:keypressed("up"); step(app, 40); app.input:keyreleased("up"); step(app, 4)
        assert(not RoomFlow.script_running(app) and app.room_npc_lifecycle:source_actor(keeper.object_id),
            string.format("leaning on the wall %d pixels off its middle takes its keeper away", sixteenth))
    end
end

-- The door's script runs on every other tick while the hero leans on the wall; a press opens it on either (issues 0233, 0234).
local function assert_press_while_leaning(filesystem, rom)
    for lean = 60, 61 do
        local app = Activation.new_session(filesystem, rom)
        Activation.finish_story(app)
        assert(RoomLoad.place(app, { map = 0x09, room_x = 3, room_y = 2, tile_x = 4, tile_y = 7 }).ok)
        assert(RoomFlow.activate(app, true).ok)
        Activation.finish_story(app)
        send_monsters_away(app)
        app.inventory:give_item(MATTOCK)
        app.input:keypressed("left"); step(app, lean)
        app.input:keypressed("s"); step(app); app.input:keyreleased("s")
        for _ = 1, 300 do if open(app) then break end step(app) end
        assert(open(app), "a Mattock swung while leaning on the wall leaves it shut")
    end
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    assert(RoomLoad.place(app, { map = 0x09, room_x = 3, room_y = 2, tile_x = 4, tile_y = 7 }).ok)
    assert(RoomFlow.activate(app, true).ok)
    Activation.finish_story(app)
    local keeper = send_monsters_away(app)
    assert(keeper, "the wall has its keeper")
    app.input:keypressed("left"); step(app, 60); app.input:keyreleased("left"); step(app, 10)
    press(app, "z")
    step(app, 60)
    assert(not open(app), "a sword leaves the wall shut")
    press(app, "s")
    assert(not open(app), "without a Mattock its button does nothing")
    app.inventory:give_item(MATTOCK)
    press(app, "s")
    for _ = 1, 300 do if open(app) then break end step(app) end
    assert(open(app), "a Mattock opens the wall")
    step(app, 60)
    app.input:keypressed("left")
    for _ = 1, 20 do
        step(app, 10)
        send_monsters_away(app)
    end
    app.input:keyreleased("left")
    local room = app.world:room_position(app.simulation.position)
    assert(room.x == 2 and room.z == 2, "the player goes through")
    app.input:keypressed("right"); step(app, 260); app.input:keyreleased("right")
    room = app.world:room_position(app.simulation.position)
    assert(room.x == 3 and room.z == 2, "and comes back past the new keeper")
    assert_leaning_keeps_it(filesystem, rom)
    assert_press_while_leaning(filesystem, rom)
    return true
end

return Selftest
