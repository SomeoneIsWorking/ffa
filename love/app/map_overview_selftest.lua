-- The map screen through the menu of the shipping App: the land's own picture, a dungeon's seen rooms with their
-- ways out, the marker on the player's room, and any button back to the room.
local Activation = require("love.app.room_story_activation_selftest")
local App = require("love.app")
local MapHeader = require("love.assets.map_header")
local MapOverview = require("love.app.map_overview")
local Overview = require("love.assets.overview")
local RoomFlow = require("love.app.room_flow")

local Selftest = {}

local function step(app, count)
    for _ = 1, count or 1 do app:update(App.FIXED_STEP_SECONDS) end
end

local function press(app, key)
    app.input:keypressed(key)
    step(app)
    app.input:keyreleased(key)
    step(app)
end

local function differing(picture, other, left, top)
    local count = 0
    for y = 0, 7 do
        for x = 0, 7 do
            local at = (top + y) * Overview.WIDTH + left + x + 1
            if picture.pixels[at] ~= other.pixels[at] then count = count + 1 end
        end
    end
    return count
end

local function assert_pictures(rom)
    local none = function() return false end
    for map = 0, MapHeader.MAP_COUNT - 1 do
        local picture, refused = Overview.picture(rom, map, { x = 1, z = 1 }, none)
        assert(Overview.WITHOUT[map] and refused or #picture.pixels == 160 * 128, refused)
    end
    local land = Overview.picture(rom, 0, { x = 7, z = 4 }, none)
    assert(land.marker.x == 72 and land.marker.y == 32, "room (7,4) of the land")
    local shades = {}
    for _, shade in ipairs(land.pixels) do shades[shade] = true end
    assert(shades[0] and shades[3], "the land's sheet is drawn")
    assert(Overview.ways_out({ 0, 2, 0, 2 }) == 5 and Overview.ways_out({ 2, 2, 2, 2 }) == 0)
    local empty = Overview.picture(rom, 4, { x = 2, z = 1 }, none)
    local seen = Overview.picture(rom, 4, { x = 2, z = 1 }, function(room) return room.x == 2 and room.z == 1 end)
    assert(empty.marker.x == 64 and empty.marker.y == 40)
    assert(differing(empty, seen, 64, 40) > 0 and differing(empty, seen, 72, 40) == 0, "only the seen room is drawn")
end

local function assert_through_menu(app)
    press(app, "m")
    press(app, "left")
    local menu = app.player_menu
    for _ = 1, #menu:entries() do
        if menu:entries()[menu.cursor].operation ~= "map" then press(app, "down") end
    end
    press(app, "z")
    assert(not app.player_menu:is_open() and RoomFlow.script_running(app), "Map closes the menu and runs script $1F")
    for _ = 1, 100 do
        if app.map_overview and app.map_overview.frames > 0 then break end
        step(app)
    end
    assert(app.map_overview and MapOverview.marker_shown(app.map_overview))
    step(app, MapOverview.MARKER_FRAMES)
    assert(not MapOverview.marker_shown(app.map_overview), "the marker blinks")
    press(app, "z")
    for _ = 1, 100 do
        if not RoomFlow.script_running(app) then break end
        step(app)
    end
    assert(not app.map_overview and not RoomFlow.script_running(app) and not app.message_controller:is_active(),
        "a button brings the room back")
end

function Selftest.run(filesystem, rom)
    assert_pictures(rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    local history, room = app.room_session.history, app.room_session.active_room
    assert(history:contains(0, room) and not history:contains(1, room) and not history:contains(0, { x = 15, z = 15 }))
    assert_through_menu(app)
    print("map screen: twelve maps' sheets, seen rooms with their ways out, the blinking marker and the way back")
    return true
end

return Selftest
