-- The options menu over the shipping App: Escape and the title's own entry open it, its rows change and persist the
-- settings, and the input it takes never reaches what stands behind it.
local App = require("love.app")
local Input = require("love.input")
local OptionsMenu = require("love.app.options_menu")
local Settings = require("love.app.settings")
local TitleScreen = require("love.game.title_screen")

local Selftest = {}

local function press(app, key)
    app:keypressed(key)
    app:update(0)
    app.input:keyreleased(key)
end

function Selftest.run()
    local store, app = Settings.memory_store(nil), App.new()
    app.settings, app.rom_ready = Settings.load(store), true
    app.audio_session = { play_on = function() end }
    app.title_screen:open()

    press(app, "escape")
    assert(app.options_menu:is_open(), "Escape opens the options")
    for _, row in ipairs(OptionsMenu.ROWS) do
        local before = app.settings:get(row.key)
        press(app, "right")
        assert(app.settings:get(row.key) ~= before, row.key .. " changes in its row")
        assert(Settings.load(store):get(row.key) == app.settings:get(row.key), row.key .. " persists")
        press(app, "left")
        assert(app.settings:get(row.key) == before, row.key .. " changes back")
        press(app, "z")
        assert(app.settings:get(row.key) ~= before, row.key .. " changes with the button too")
        press(app, "left")
        press(app, "down")
    end
    assert(app.options_menu.cursor == 1, "the cursor wraps round")
    for _, option in ipairs(app.options_menu:view(app.settings).options) do
        assert(type(option.value) == "string", option.label .. " names its value")
    end
    assert(app.title_screen.cursor == 1 and not app.title_screen:current_decision(), "the title behind the options takes no input")
    press(app, "x")
    assert(not app.options_menu:is_open(), "X closes the options")

    press(app, "up")
    assert(TitleScreen.OPTIONS[app.title_screen.cursor].kind == "options", "the title offers the options last")
    press(app, "z")
    assert(app.options_menu:is_open() and app.title_screen:is_active(), "the title's entry opens the options over it")
    press(app, "escape")
    assert(not app.options_menu:is_open(), "Escape closes the options")
    assert(app.input:consume_frame().newly_pressed_buttons == 0, "no press is left over for the game")

    app.player_menu.open, app.player_menu.page = true, app.player_menu.SYSTEM
    for index, entry in ipairs(app.player_menu:entries()) do
        if entry.operation == "options" then app.player_menu.cursor = index end
    end
    local action = app.player_menu:handle(Input.A)
    assert(action.kind == "options" and not app.player_menu:is_open(), "the game menu's system page offers the options")
    return true
end

return Selftest
