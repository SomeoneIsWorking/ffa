-- The opening through the shipping App: New Game asks for two names on FFA's own letter grid, and script
-- $0003 then loads the arena, walks the hero in and lets Jackal loose. Where the arena is not built yet,
-- New Game starts as it did, and only the naming screen and the script's first steps are proven.
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local NameEntryRender = require("love.render.name_entry")
local Opening = require("love.app.opening")

local Selftest = {}

local function press(app, key)
    app.input:keypressed(key)
    app:update(App.FIXED_STEP_SECONDS)
    app.input:keyreleased(key)
    app:update(App.FIXED_STEP_SECONDS)
end

local function enter_names(app)
    for _ = 1, 10 do
        if app.name_entry then break end
        app:update(App.FIXED_STEP_SECONDS)
    end
    local entry = assert(app.name_entry, "script $0003 opens the naming screen")
    local letters = entry:view().letters
    assert(table.concat(letters):sub(1, 9) == "ABCDEFGHI" and letters[28] == "a" and letters[73] == "5",
        "the grid is the ROM's own")
    assert(entry:view().name == "Sumo" and entry:view().row == -1, "the hero's own name stands there, the cursor on the OK")
    for _ = 1, 4 do press(app, "x") end
    press(app, "m")
    press(app, "z")
    assert(entry:view().label == "Boy" and entry:view().name == "", "neither Start nor the OK keeps an empty name")
    press(app, "down")
    press(app, "z")
    press(app, "right")
    press(app, "z")
    press(app, "down")
    press(app, "z")
    press(app, "z")
    assert(entry:view().name == "ABKK" and entry:view().row == -1, "a full name leads to the OK")
    press(app, "x")
    assert(entry:view().name == "ABK", "B rubs the last letter out")
    press(app, "m")
    assert(entry:view().label == "Girl" and entry:view().name == "Fuji")
    -- A finger: the middle of the last row's first letter, then the OK (640 x 576 is four pixels to one of FFA's).
    local column, row = NameEntryRender.at(entry:view(), 640, 576, 2.5 * 32, (4 + 0.9 + 8 * 1.22 + 0.5) * 32)
    assert(column == 0 and row == 8)
    entry:tap(column, row)
    app:update(App.FIXED_STEP_SECONDS)
    assert(entry:view().name == "5", "the first letter replaces the name that stood there")
    column, row = NameEntryRender.at(entry:view(), 640, 576, 16 * 32, 1.75 * 32)
    assert(row == -1 and NameEntryRender.at(entry:view(), 640, 576, 5 * 32, 1.75 * 32) == nil)
    entry:tap(column, row)
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.name_entry == nil and app.message_controller.names.hero == "ABK"
        and app.message_controller.names.heroine == "5", "both names are kept")
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    app.skips_opening = false
    local built = Opening.available(app)
    local started = Opening.start(app)
    assert(started.ok, started.error)
    assert(app.curtain)
    enter_names(app)
    assert(not app.player_menu:is_open(), "the button that keeps a name opens no menu")
    if built then
        for _ = 1, 4000 do
            app:update(App.FIXED_STEP_SECONDS)
            if app.boss_fight and not app.room_story_session:is_active() then break end
        end
        assert(app.boss_fight and app.boss_fight.runtime.definition.id == 16, "Jackal is loose in the arena")
        assert(not app.curtain and app.room_session.location.map == Opening.ARENA.map
            and app.world:source_pixel_position(app.simulation.position), "the hero stands in the arena")
    end
    print("opening: two names from the ROM's letter grid, then script $0003 "
        .. (built and "puts the hero before Jackal in the arena" or "waits for the arena to be built"))
    return true
end

return Selftest
