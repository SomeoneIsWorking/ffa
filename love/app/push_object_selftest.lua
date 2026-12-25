-- A snowman and an emptied chest pushed by the hero over the shipping App in 08 (2,5), whose plate at metatile (1,1) opens the
-- south door for as long as something lies on it; and one pushed against another.
local Activation = require("love.app.room_story_activation_selftest")
local App = require("love.app")
local PushObject = require("love.app.push_object")
local RoomLoad = require("love.app.room_load")

local Selftest = {}
local ROOM, SOUTH = { map = 0x08, x = 2, z = 5 }, 4

local function step(app, count) for _ = 1, count do app:update(App.FIXED_STEP_SECONDS) end end

local function walk(app, key, ticks)
    app.input:keypressed(key)
    step(app, ticks)
    app.input:keyreleased(key)
end

local function spot(app, tile_x, tile_y)
    local at = { x = ROOM.x * 10 + tile_x + 1, z = ROOM.z * 8 + tile_y + 1 }
    at.y = assert(app.world:floor_at(at), "no floor there")
    return at
end

local function south_is_open(app) return math.floor(app.room_session.doors.states / SOUTH) % 2 == 1 end

local function enter(filesystem, rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    assert(RoomLoad.place(app, { map = ROOM.map, room_x = ROOM.x, room_y = ROOM.z, tile_x = 8, tile_y = 8 }).ok)
    Activation.finish_story(app)
    for index = #app.targets, 1, -1 do
        local id = app.targets[index].object_id
        assert(app.room_npc_lifecycle:release_source_actor(id).ok and app.npc_runtime:retire_defeated_source(id).ok)
    end
    return app
end

local function snowman(app, at)
    local created = app.room_npc_lifecycle:add_source_actor(app.room_session.npcs, { kind = "source_npc", actor_id = 0, position = at,
        direction = "south", direction_index = 3, initial_direction = 8 })
    assert(created.ok, created.error)
    assert(app.npc_runtime:attach_actor(created.entry).ok)
    return created.entry
end

local function chest(app, at)
    local created = app.room_npc_lifecycle:add_empty_chest(at)
    assert(created.ok, created.error)
    return created.chest
end

-- Pushed west along the plate's row from four metatiles to its east.
local function assert_plate(filesystem, rom, make, what)
    local app = enter(filesystem, rom)
    local thing = make(app, spot(app, 3, 1))
    app.simulation.position, app.simulation.facing = spot(app, 5, 1), "west"
    assert(PushObject.is_pushable(thing), what .. " is not a thing to push")
    assert(not south_is_open(app), "the door is open before anything lies on the plate")
    local from = thing.position.x
    app.input:keypressed("left")
    for _ = 1, 400 do
        step(app, 1)
        if thing.position.x <= ROOM.x * 10 + 2 then break end
    end
    app.input:keyreleased("left")
    assert(thing.position.x < from, what .. " does not move")
    step(app, 30)
    assert(south_is_open(app), what .. " on the plate opens no door")
    return app
end

local function assert_against(filesystem, rom)
    local app = enter(filesystem, rom)
    local pushed, still = snowman(app, spot(app, 4, 4)), chest(app, spot(app, 2, 4))
    app.simulation.position = spot(app, 6, 4)
    walk(app, "left", 400)
    assert(math.abs(pushed.position.x - still.position.x - 1) < 1 / 16, string.format("a snowman pushed against a chest stops at %.3f, the chest at %.3f",
        pushed.position.x, still.position.x))
    local x = app.simulation.position.x
    walk(app, "right", 30)
    assert(app.simulation.position.x > x + 0.5, "the two hold the hero fast")
end

function Selftest.run(filesystem, rom)
    assert_plate(filesystem, rom, snowman, "a snowman")
    assert_plate(filesystem, rom, chest, "an empty chest")
    assert_against(filesystem, rom)
    print("pushed objects: a snowman and an empty chest each hold down the plate of 08 (2,5), and one stops against the other")
    return true
end

return Selftest
