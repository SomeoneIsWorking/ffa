local App = require("love.app")

local app
local engine_smoke = false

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

function love.load(arguments)
    engine_smoke = has_argument(arguments, "--engine-smoke")
    app = App.new(nil, arguments)
    app:load()
end

function love.update(delta_seconds)
    app:update(delta_seconds)
end

function love.draw()
    app:draw()
    if engine_smoke then
        love.event.quit(0)
    end
end

function love.keypressed(key)
    app.input:keypressed(key)
end

function love.keyreleased(key)
    app.input:keyreleased(key)
end
