local App = require("love.app")

local app

function love.load(arguments)
    app = App.new(nil, arguments)
    app:load()
end

function love.update(delta_seconds)
    app:update(delta_seconds)
end

function love.draw()
    app:draw()
end

function love.keypressed(key)
    app.input:keypressed(key)
end

function love.keyreleased(key)
    app.input:keyreleased(key)
end
