local App = require("love.app")
local Input = require("love.input")
local Pace = require("love.app.pace")
local RenderCapture = require("love.app.render_capture")

local app
local engine_smoke = false
local capture = nil

local function has_argument(arguments, wanted)
    if type(arguments) ~= "table" then
        return false
    end
    for _, argument in ipairs(arguments) do
        if argument == wanted then
            return true
        end
    end
    return false
end

local function argument_value(arguments, wanted)
    if type(arguments) ~= "table" then
        return nil
    end
    for index = 1, #arguments - 1 do
        if arguments[index] == wanted then
            return arguments[index + 1]
        end
    end
    return nil
end

function love.load(arguments)
    engine_smoke = has_argument(arguments, "--engine-smoke")
    capture = RenderCapture.from_arguments(arguments)
    -- A maintainer's hand at the keys (tools/live_play.py); the shipped game has no tools folder.
    if has_argument(arguments, "--live") then capture = require("tools.story.live").from_arguments(arguments) end
    if has_argument(arguments, "--film") then capture = require("tools.story.film").from_arguments(arguments) end
    if has_argument(arguments, "--album") then capture = require("tools.story.album").from_arguments(arguments) end
    if has_argument(arguments, "--teaser") then capture = require("tools.story.teaser").from_arguments(arguments) end
    if capture then
        require("love.render.stage_workshop").patient = true
        assert(love._hidden, "scene capture runs only in the fork's --hidden mode")
        app = capture:stage()
        return
    end
    app = App.new(nil, arguments)
    app:load()
    Pace.open()
    if has_argument(arguments, "--probe") then
        local engine_probe = require("love.probe")
        local raw_port = argument_value(arguments, "--probe-port")
        local requested_port = raw_port == nil and 0 or tonumber(raw_port)
        assert(requested_port, "probe port must be an integer between 0 and 65535")
        assert(requested_port >= 0 and requested_port <= 65535,
            "probe port must be between 0 and 65535")
        assert(engine_probe.start(requested_port), "could not start the LÖVE probe server")
        local ProbeController = require("love.app.probe")
        local probe_controller = ProbeController.new(engine_probe)
        app:attach_control(probe_controller)
        probe_controller:publish(app)
    end
end

function love.update(delta_seconds)
    -- A captured scene is held at the tick its route stopped on.
    if capture then
        if capture.update then capture:update() end
        -- A sheet of several scenes goes on to its next one.
        app = capture.next_app or app
        return
    end
    Pace.count(delta_seconds, app:resting())
    app:update(delta_seconds)
    if engine_smoke and love._headless then
        if app.rom_bytes then require("love.game.engine_chip_selftest").run(app.rom_bytes) end
        love.event.quit((app.error_message or (app.rom_path and not app.rom_ready)) and 1 or 0)
    end
end

function love.draw()
    app:draw()
    if not capture then Pace.hold() end
    if capture then
        capture:after_draw()
    elseif engine_smoke then
        love.event.quit((app.error_message or (app.rom_path and not app.rom_ready)) and 1 or 0)
    end
end

function love.keypressed(key)
    -- Android's own way back.
    if key == "appback" then key = "escape" else app.glass:rest() end
    app:keypressed(key)
end

function love.keyreleased(key)
    app.input:keyreleased(key == "appback" and "escape" or key)
end

-- A controller plays by the keys its buttons stand for (love/input.lua).
function love.gamepadpressed(_, button)
    local key = Input.PAD_KEYS[button]
    app.glass:rest()
    if key then app:keypressed(key) end
end

function love.gamepadreleased(_, button)
    local key = Input.PAD_KEYS[button]
    if key then app.input:keyreleased(key) end
end

function love.gamepadaxis(_, axis, value)
    app.input:stick(axis, value)
end

function love.touchpressed(id, x, y) app.glass:pressed(id, x, y) end
function love.touchmoved(id, x, y) app.glass:moved(id, x, y) end
function love.touchreleased(id) app.glass:released(id) end

-- The first screen has one thing to click; the game itself has none.
function love.mousepressed(_, _, _, is_touch)
    if not is_touch and not app.rom_ready then app.rom_setup:open_picker() end
end

function love.textinput(text)
    app:textinput(text)
end

function love.filedropped(file)
    app:filedropped(file)
end

function love.quit()
    if app then app:release() end
end
