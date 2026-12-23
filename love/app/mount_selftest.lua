-- The Chocobot turns into a boat at the water's edge and back again on the land, through the real tile scripts
-- of map $00 ($0474), and swims where FFA's tiles are water and nowhere else.
local Activation = require("love.app.room_story_activation_selftest")
local App = require("love.app")
local Follower = require("love.app.follower")
local MapHeader = require("love.assets.map_header")
local PlayerForm = require("love.game.player_form")
local RoomFlow = require("love.app.room_flow")
local StoryOperations = require("love.app.story_operations")
local VisualEffects = require("love.game.room_story_visual_effects")
local Water = require("love.world.water")

local Selftest = {}

local KEYS = { { "right", 1, 0 }, { "left", -1, 0 }, { "up", 0, -1 }, { "down", 0, 1 } }
-- wScriptFlags0E.0: a boat; wScriptFlags04.1: the Chocobo has its robot legs.
local AFLOAT, CHOCOBOT_BUILT = 0x70, 0x21

local function operations(app)
    return StoryOperations.new(app, VisualEffects.new(), function() return { ok = true } end)
end

local function ride(app, form)
    local mounted = operations(app):mount(form)
    assert(mounted.ok, mounted.error)
end

local function idle(app)
    for _ = 1, 600 do
        if not RoomFlow.script_running(app) then return end
        app:update(App.FIXED_STEP_SECONDS)
    end
    error("a script on the shore did not end")
end

local function hold(app, key, ticks)
    app.input:keypressed(key)
    for _ = 1, ticks do app:update(App.FIXED_STEP_SECONDS) end
    app.input:keyreleased(key)
    idle(app)
end

-- The shore metatiles, land and water at once with a script, and a neighbour of each that is water alone.
local function shores(app)
    local found, collision = {}, app.map_collision
    local function word(x, z)
        local room = { x = math.floor(x / 10), z = math.floor(z / 8) }
        if not app.world:has_room(0, room) then return 0 end
        local tiles = collision.rooms[MapHeader.room_index(collision.header, room.x, room.z)]
        return collision.metatile_attributes[tiles[(z % 8) * 10 + x % 10 + 1] + 1]
    end
    for z = 0, collision.height * 8 - 1 do
        for x = 0, collision.width * 10 - 1 do
            if word(x, z) % 0x100 == 0xF0 and word(x, z) >= 0x8000 then
                for _, key in ipairs(KEYS) do
                    local nx, nz = x + key[2], z + key[3]
                    if word(nx, nz) % 0x100 == 0xC0 and math.floor(nx / 10) == math.floor(x / 10)
                        and math.floor(nz / 8) == math.floor(z / 8) then
                        found[#found + 1] = { x = x, z = z, out = key[1], dx = key[2], dz = key[3] }
                    end
                end
            end
        end
    end
    return found
end

local BACK = { right = "left", left = "right", up = "down", down = "up" }

local function assert_shore(app, shore)
    local at = { x = shore.x + 0.5, z = shore.z + 1 }
    at.y = app.world:floor_at(at)
    if not at.y then return false end
    local loaded = app.room_session:load({ map = 0, room = { x = math.floor(shore.x / 10), z = math.floor(shore.z / 8) } })
    assert(loaded.ok, loaded.error)
    assert(app.simulation:set_form(PlayerForm.NORMAL).ok)
    app.simulation:place(at)
    assert(require("love.app.room_area").install(app, loaded.current).ok)
    app.room_story_session = nil
    local simulation = app.simulation
    ride(app, PlayerForm.CHOCOBOT)
    -- From the water side it is a boat already; the walk onto the shore from land is the same script.
    ride(app, PlayerForm.CHOCOBOAT)
    assert(simulation.form == PlayerForm.CHOCOBOAT and simulation.speed == 2)
    assert(app.progression:set_script_flag(AFLOAT, true).ok)
    local where = string.format("shore %d,%d %s", shore.x, shore.z, shore.out)
    hold(app, shore.out, 12)
    assert(simulation.form == PlayerForm.CHOCOBOAT, where .. ": it stays a boat")
    assert((simulation.position.x - at.x) * shore.dx + (simulation.position.z - at.z) * shore.dz >= 1,
        where .. ": the boat does not leave the shore")
    assert(app.world:stage_at(simulation.position):lift(simulation.position), where .. ": the boat has no place in the stage")
    hold(app, BACK[shore.out], 16)
    assert(simulation.form == PlayerForm.CHOCOBOT, where .. ": it does not walk again on the land")
    return true
end

local function assert_rules()
    assert(Water.swims(0xC0, 0) and Water.swims(0xC0, 1) and Water.swims(0xF0, 1), "both bits are water throughout")
    assert(Water.swims(0x80, 0) and not Water.swims(0x80, 1), "bit 7 is the upper half")
    assert(not Water.swims(0x40, 0) and Water.swims(0x40, 1), "bit 6 is the lower half")
    assert(not Water.swims(0x30, 0) and not Water.swims(0x00, 1), "land is no water")
end

-- The first water cell of every room holds the boat in the stage, at the height its water has there.
local function assert_every_lake(app)
    local held, total = 0, 0
    for z = 0.5, app.map_collision.height * 8 do
        for x = 0.5, app.map_collision.width * 10 do
            local at = { x = x, z = z + 0.5 }
            if app.simulation.water:open_at(at) then
                total = total + 1
                at.y = app.simulation.water:floor_at(at)
                if at.y and app.world:stage_at(at):lift(at) then held = held + 1 end
            end
        end
    end
    return held, total
end

function Selftest.run(filesystem, rom)
    assert_rules()
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    assert(app.progression:set_script_flag(CHOCOBOT_BUILT, true).ok)
    assert(operations(app):execute({ op = "give_follower", operand = 8 }).ok)
    local played = 0
    local list = shores(app)
    for _, shore in ipairs(list) do if assert_shore(app, shore) then played = played + 1 end end
    assert(played >= 6, "map $00 has its landings, played " .. played)
    assert(Follower.current(app) == nil or Follower.current(app).out_of_view)
    local held, total = assert_every_lake(app)
    print(string.format("mounts: %d of %d ways off a shore swim and land again; %d of %d water places hold the boat",
        played, #list, held, total))
    return true
end

return Selftest
