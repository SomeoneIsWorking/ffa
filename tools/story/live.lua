-- Plays the shipping App by hand, a few key presses at a time: from a save, or the title screen, it presses the keys written down
-- so far, tick for tick the same each time, and pictures what the last of them led to. tools/live_play.py drives it.
local RomSource = require("love.assets.rom_source")
local SaveStore = require("love.game.save_store")
local Settings = require("love.app.settings")
local Saves = require("tools.story.saves")

local Live = {}
Live.__index = Live

-- Drawn this long before a picture, so the camera has come to rest.
local SETTLE_SECONDS = 0.8
local TAP_TICKS = 3

-- The game's own saves stay in this run, away from the player's.
local function keep_saves_in_memory()
    local files, store = {}, SaveStore.new
    SaveStore.new = function()
        return store({ create_directory = function() return true end, exists = function(_, path) return files[path] ~= nil end,
            read = function(_, path) return files[path] end, write = function(_, path, bytes) files[path] = bytes return true end })
    end
end

function Live.value(arguments, name)
    for index, argument in ipairs(arguments or {}) do if argument == name then return arguments[index + 1] end end
end

function Live.from_arguments(arguments)
    local folder = Live.value(arguments, "--live")
    if not folder then return nil end
    return setmetatable({ folder = folder, rom_path = assert(Live.value(arguments, "--live-rom")), save = Live.value(arguments, "--live-save"),
        keep = Live.value(arguments, "--live-keep"), colour_mode = Live.value(arguments, "--live-colour") or "colour", pictures = 0 }, Live)
end

-- "right:40" holds a key that many ticks, "up+z:6" two, "z" taps one, "wait:30" presses nothing, "look" takes a picture.
local function steps_of(text)
    local steps = {}
    for word in text:gmatch("%S+") do
        local names, ticks = word:match("^([%a+]+):?(%d*)$")
        assert(names, "no step reads " .. word)
        local keys = {}
        if names ~= "wait" and names ~= "look" then for key in names:gmatch("%a+") do keys[#keys + 1] = key end end
        steps[#steps + 1] = { look = names == "look", keys = keys, ticks = tonumber(ticks) or TAP_TICKS }
    end
    return steps
end

function Live:stage()
    keep_saves_in_memory()
    local App = require("love.app")
    local rom = RomSource.read_path(self.rom_path)
    assert(rom.ok, rom.error)
    local app = App.new()
    app:load(rom.bytes)
    assert(app.rom_ready and not app.error_message, app.error_message)
    app.settings = Settings.load(Settings.memory_store("colour_mode " .. self.colour_mode .. "\n"))
    self.app, self.tick_seconds, self.counts = app, App.FIXED_STEP_SECONDS, {}
    if self.save then
        app.input:keypressed("z")
        app:update(self.tick_seconds)
        app.input:keyreleased("z")
        self.counts = Saves.load(app, self.save)
    end
    if not self.pictures then return app end -- a film has no written keys
    local file = assert(io.open(self.folder .. "/keys", "r"))
    self.steps, self.at = steps_of(file:read("*a")), 0
    file:close()
    return app
end

-- Presses on to the next picture; the last step ends in one.
function Live:update()
    if self.settling then return end
    while self.at < #self.steps do
        self.at = self.at + 1
        local step = self.steps[self.at]
        if step.look then break end
        for _, key in ipairs(step.keys) do self.app:keypressed(key) end
        for _ = 1, step.ticks do self.app:update(self.tick_seconds) end
        for _, key in ipairs(step.keys) do self.app.input:keyreleased(key) end
    end
    self.settling = love.timer.getTime() + SETTLE_SECONDS
end

function Live:where()
    local app = self.app
    if not app.simulation then return "at the title screen" end
    local location, at = app.room_session.location, app.simulation.position
    local boss = app.boss_fight and app.boss_fight.runtime
    return string.format("map %02X room (%d,%d) tile (%.1f,%.1f), HP %d, MP %d%s", location.map, location.room.x, location.room.z,
        at.x - location.room.x * 10, at.z - location.room.z * 8, app.player_vitals.current_hp, app.player_mana.current_mana,
        boss and string.format(", boss HP %d", boss.hp) or "")
end

function Live:after_draw()
    if self.taking or not self.settling or love.timer.getTime() < self.settling then return end
    self.taking = true
    love.graphics.captureScreenshot(function(image)
        self.pictures = self.pictures + 1
        local file = assert(io.open(string.format("%s/look-%d.png", self.folder, self.pictures), "wb"))
        file:write(image:encode("png"):getString())
        file:close()
        print(string.format("look-%d: %s", self.pictures, self:where()))
        self.settling, self.taking = nil, nil
        if self.at < #self.steps then return end
        if self.keep then Saves.write(self.app, self.keep, self.counts) end
        love.event.quit(0)
    end)
end

return Live
