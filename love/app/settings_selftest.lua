-- The settings owner: defaults, the F1 colour toggle's persisted round trip through the App's one
-- scheme selection, and refusal of malformed files.
local App = require("love.app")
local ColourScheme = require("love.render.colour_scheme")
local Settings = require("love.app.settings")

local Selftest = {}

function Selftest.run()
    local store = Settings.memory_store(nil)
    local settings = Settings.load(store)
    for key, value in pairs(Settings.DEFAULTS) do
        assert(settings:get(key) == value, "a store without a settings file yields the defaults")
    end
    assert(settings:get("colour_mode") == "gb", "the game starts in the Game Boy shades")

    local colours = setmetatable({ mode = "colour" }, ColourScheme)
    local app = { settings = settings, colours = colours }
    assert(App.colour_scheme(app) == ColourScheme.GAME_BOY, "gb mode draws through the GB scheme")
    assert(settings:handle_key("f1") == "colour", "F1 switches to the colour mode")
    assert(App.colour_scheme(app) == colours, "colour mode draws through the authored scheme")
    assert(store.read(Settings.PATH):match("colour_mode colour\n"), "the toggle persists at once")
    local reloaded = Settings.load(store)
    assert(reloaded:get("colour_mode") == "colour", "the persisted mode survives a reload")
    assert(reloaded:handle_key("f1") == "gb", "F1 again returns to the Game Boy shades")
    assert(Settings.load(store):get("colour_mode") == "gb", "the round trip ends where it started")

    assert(reloaded:handle_key("f2") == false and Settings.load(store):get("tilt_shift") == false,
        "F2 toggles and persists the tilt-shift blur")
    assert(reloaded:handle_key("x") == nil, "a key that is not a settings key is left to the game")

    assert(not pcall(Settings.load, Settings.memory_store("colour_mode sepia\n")), "an unknown mode is refused")
    assert(not pcall(Settings.load, Settings.memory_store("brightness 3\n")), "an unknown setting is refused")
    assert(not pcall(Settings.load, Settings.memory_store("tilt_shift yes\n")), "a non-boolean switch is refused")
    return true
end

return Selftest
