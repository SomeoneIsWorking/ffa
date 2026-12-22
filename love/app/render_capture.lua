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

-- The hand-designed hillside, the player standing at a picture cell of it.
local function hillside(cell_x, cell_row, facing)
    return function(rom)
        local app = new_game(rom)
        local position = { x = cell_x + 0.5, z = cell_row + 0.5 }
        position.y = assert(app.world:floor_at(position), "the capture's place has no ground")
        assert(app.simulation:place(position))
        app.simulation.facing = facing or "south"
        return app
    end
end

-- Bogard's house, entered through the hut's door; `ticks` more are walked north toward the shutter.
local function bogards_house(ticks)
    return function(rom)
        local app = hillside(67, 36, "north")(rom)
        local function walk(count)
            app.input:keypressed("up")
            for _ = 1, count do app:update(app.FIXED_STEP_SECONDS) end
            app.input:keyreleased("up")
        end
        walk(100)
        assert(app.room_session.location.map == 0x06, "the hut's door does not lead to Bogard's house")
        walk(ticks)
        return app
    end
end

-- The whole stage in one picture: 48 screen pixels a cell, centred on its middle.
local function hillside_whole(rom)
    local app = hillside(74, 33)(rom)
    local stage = app.world:stage_at(app.simulation.position)
    local width, height = stage.x1 - stage.x0 + 1, 51
    assert(love.window.setMode(width * 48, height * 48, { depth = true }))
    app.whole_view = { x = (stage.x0 + stage.x1) / 2, y = 7, z = (stage.z0 + stage.z1) / 2, width = width, height = height }
    return app
end

RenderCapture.SCENES = {
    ["hill-whole"] = hillside_whole,
    ["hill-hut"] = hillside(68, 36),
    ["hill-landing"] = hillside(70, 43),
    ["hill-ledges"] = hillside(74, 34),
    ["hill-east"] = hillside(82, 42),
    ["hill-meadow"] = hillside(77, 46),
    ["hill-woods"] = hillside(68, 46),
    ["hill-lake"] = hillside(66, 30, "north"),
    ["hill-desert"] = hillside(83, 37),
    ["hill-stairs"] = hillside(65, 27, "north"),
    ["hill-south-exit"] = hillside(77, 49, "north"),
    ["meadow-bridge"] = hillside(84, 52),
    ["meadow-wood"] = hillside(66, 51),
    ["meadow-field"] = hillside(84, 58),
    ["meadow-pond"] = hillside(85, 61),
    ["meadow-lake"] = hillside(64, 59),
    ["hill-vine"] = hillside(68, 39, "north"),
    ["bogards-house"] = bogards_house(45),
    ["bogards-shutter"] = bogards_house(180),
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
