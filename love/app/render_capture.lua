-- Maintainer scene capture for the fork's --hidden mode: stages a named scene through the shipping App
-- along the routes the App selftests walk, draws it and writes one PNG. tools/capture_scene.py drives it.
local RomSource = require("love.assets.rom_source")
local Settings = require("love.app.settings")

local RenderCapture = {}
RenderCapture.__index = RenderCapture

-- Frames drawn before the capture, so first-use GPU uploads have settled.
RenderCapture.SETTLE_FRAMES = 2

local function new_game(rom)
    local Activation = require("love.app.room_story_activation_selftest")
    local app = Activation.new_session(nil, rom)
    Activation.finish_story(app)
    return app
end

local function topple(rom)
    return (require("love.app.room_touch_selftest").walk_into_topple(nil, rom))
end

local function topple_inn(rom)
    local app = topple(rom)
    require("love.app.topple_interiors_selftest").enter_house(app, rom, 1)
    return app
end

local function cave(rom)
    return (require("love.app.cave_route_selftest").walk_into_cave(nil, rom))
end

RenderCapture.SCENES = {
    spawn = new_game,
    topple = topple,
    ["topple-inn"] = topple_inn,
    cave = cave,
}

local function argument_value(arguments, wanted)
    for index = 1, #arguments - 1 do
        if arguments[index] == wanted then return arguments[index + 1] end
    end
    return nil
end

-- nil when the command line asks for no capture; a capture names its scene, ROM and output together.
function RenderCapture.from_arguments(arguments)
    local scene = argument_value(arguments or {}, "--capture-scene")
    if not scene then return nil end
    assert(RenderCapture.SCENES[scene], "unknown capture scene " .. scene)
    local capture = setmetatable({
        scene = scene,
        rom_path = assert(argument_value(arguments, "--capture-rom"), "--capture-scene needs --capture-rom PATH"),
        output = assert(argument_value(arguments, "--capture-output"), "--capture-scene needs --capture-output PATH"),
        colour_mode = argument_value(arguments, "--capture-colour") or Settings.DEFAULTS.colour_mode,
        frames = 0,
    }, RenderCapture)
    return capture
end

-- The App standing in the scene. The ROM is read and validated, never installed into the player's
-- storage, and the settings are the defaults with the asked colour mode, never the player's file.
function RenderCapture:stage()
    local validation = RomSource.read_path(self.rom_path)
    assert(validation.ok, validation.error)
    local app = RenderCapture.SCENES[self.scene](validation.bytes)
    app.settings = Settings.load(Settings.memory_store("colour_mode " .. self.colour_mode .. "\n"))
    return app
end

-- Called after each drawn frame; the capture's callback writes the PNG and quits.
function RenderCapture:after_draw()
    self.frames = self.frames + 1
    if self.frames ~= RenderCapture.SETTLE_FRAMES then return end
    local output = self.output
    love.graphics.captureScreenshot(function(image_data)
        local file = assert(io.open(output, "wb"))
        assert(file:write(image_data:encode("png"):getString()))
        assert(file:close())
        love.event.quit(0)
    end)
end

return RenderCapture
