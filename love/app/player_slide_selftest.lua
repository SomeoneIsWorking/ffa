-- A step runs to the 8px grid once begun, and a carrying tile takes the player along, in the shipping App on the
-- whirl of the marsh cave's room (0,1).
local Activation = require("love.app.room_story_activation_selftest")
local App = require("love.app")
local LiveTiles = require("love.app.live_tiles")
local NpcSlide = require("love.game.npc_slide")
local RoomLoad = require("love.app.room_load")
local Slide = require("love.game.object_slide")

local Selftest = {}

local function assert_ways()
    local tiles = {}
    local function word_at(x, y) return tiles[y * 20 + x] end
    local function way(left, right, carried)
        tiles[5 * 20 + 3], tiles[5 * 20 + 4] = left, right
        return Slide.way({ x = 32, y = 48 }, carried, "north", word_at)
    end
    assert(way(0x4530, 0x4530) == "east" and way(0x5530, 0x5530) == "west" and way(0x6530, 0x6530) == "north"
        and way(0x7530, 0x7530) == "south", "bits 12-13 are the way")
    assert(way(0x0530, 0x4530) == nil and way(0x3530, 0x3530) == nil, "both tiles carry or none does; spikes do not")
    assert(way(0x4530, 0x7530, "south") == "south" and way(0x4530, 0x7530) == "north",
        "two ways keep the one it goes, or else the one it faces")
end

local function assert_stride(app)
    local simulation = app.simulation
    assert(simulation:snap_to_grid().ok)
    simulation.slide = nil
    local before = simulation.position
    for key, axis in pairs({ right = "x", left = "x" }) do
        app.input:keypressed(key)
        app:update(App.FIXED_STEP_SECONDS)
        app.input:keyreleased(key)
        for _ = 1, 20 do app:update(App.FIXED_STEP_SECONDS) end
        assert(simulation.position[axis] * 16 % 8 == 0 and not simulation.stride, "a tap ends on the grid")
    end
    assert(math.abs(simulation.position.x - before.x) <= 0.5, "a tap is one step of eight pixels")
    -- A ride begun a pixel past a line would run on over floor that carries nobody (issue 0231).
    local on, north = simulation.position, function() return 0x6530 end
    simulation:settle_slide(false, north)
    assert(simulation.slide == "north", "a floor takes the hero who stands on it")
    simulation.slide, simulation.position = nil, { x = on.x, y = on.y, z = on.z + 1 / 16 }
    simulation:settle_slide(false, north)
    assert(not simulation.slide, "a ride begins between two lines of the grid")
    simulation.position = on
end

local function assert_whirl(app)
    local loaded = RoomLoad.place(app, { map = 0x0A, room_x = 0, room_y = 1, tile_x = 10, tile_y = 1 })
    assert(loaded.ok, loaded.error)
    app.room_story_session = nil
    app.npc_runtime.actors = {}
    local simulation, ways, facing = app.simulation, {}, app.simulation.facing
    for _ = 1, 600 do
        app:update(App.FIXED_STEP_SECONDS)
        if simulation.slide then ways[simulation.slide] = true end
    end
    assert(ways.west and ways.south and ways.east and ways.north, "the whirl carries round all four sides")
    assert(simulation.facing == facing, "it does not turn the one it carries")
end

-- An NPC set down where the whirl carried the player goes the same round at the same two pixels a tick.
local function assert_carried_npc(app)
    local simulation = app.simulation
    while simulation.position.x * 16 % 8 ~= 0 or simulation.position.z * 16 % 8 ~= 0 do app:update(App.FIXED_STEP_SECONDS) end
    local entry = { position = simulation.position, y = simulation.position.y, collision_flags = 0x81, direction = 8 }
    local words, ways, ticks = LiveTiles.words(app), {}, 0
    simulation.slide = nil
    simulation:settle_slide(false, words)
    NpcSlide.settle(entry, app.world, words)
    assert(entry.slide and entry.slide == simulation.slide, "the same tiles carry both the same way")
    for _ = 1, 600 do
        ways[entry.slide] = true
        local from = entry.position
        NpcSlide.tick(entry, app.world, nil, words)
        ticks = ticks + 1
        assert(math.abs(entry.position.x - from.x) + math.abs(entry.position.z - from.z) == 2 / 16)
        if not entry.slide then break end
    end
    assert(ticks == 600 and ways.west and ways.south and ways.east and ways.north, "it goes round and round")
    entry.collision_flags = 0x83
    NpcSlide.settle(entry, app.world, words)
    assert(entry.slide == nil, "what flies is not carried")
end

-- The mine's rail leaves the dwarfs' cave by its west door, where the cart stands on it and stays.
local function assert_npc_stays_in_room(app)
    local loaded = RoomLoad.place(app, { map = 0x0A, room_x = 5, room_y = 5, tile_x = 4, tile_y = 8 })
    assert(loaded.ok, loaded.error)
    local entry = { position = { x = 50.5, y = app.simulation.position.y, z = 44 }, collision_flags = 0x81, direction = 8 }
    local words = LiveTiles.words(app)
    NpcSlide.settle(entry, app.world, words)
    assert(entry.slide == "west", "the doorway's rail leads west")
    NpcSlide.tick(entry, app.world, nil, words)
    assert(entry.position.x == 50.5 and not entry.slide, "the rail carried the cart out of its room")
    entry.position.x, entry.slide = 51, "west"
    for _ = 1, 20 do if entry.slide then NpcSlide.tick(entry, app.world, nil, words) end end
    assert(entry.position.x == 50.5, "it is carried up to the room's edge")
end

function Selftest.run(filesystem, rom)
    assert_ways()
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    assert_stride(app)
    assert_whirl(app)
    assert_carried_npc(app)
    assert_npc_stays_in_room(app)
    print("player steps: a tap walks eight pixels, and the marsh cave's whirl carries player and NPC round")
    return true
end

return Selftest
