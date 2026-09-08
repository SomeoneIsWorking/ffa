local Input = require("love.input")
local Simulation = require("love.game.simulation")
local Attack = require("love.game.attack")
local Terrain = require("love.world.terrain")
local Props = require("love.world.props")
local Diorama = require("love.render.diorama")

local App = {}
App.__index = App
App.FIXED_STEP_SECONDS = 1 / 59.727500569606

local function default_filesystem()
    return {
        read = function(_, path)
            local data, error_message = love.filesystem.read(path)
            assert(data, error_message or ("cannot read " .. path))
            return data
        end,
        list = function(_, path)
            return love.filesystem.getDirectoryItems(path)
        end,
        exists = function(_, path)
            return love.filesystem.getInfo(path) ~= nil
        end,
    }
end

function App.new(filesystem)
    return setmetatable({
        filesystem = filesystem or default_filesystem(),
        input = Input.new(),
        attack = Attack.new(),
        accumulator = 0,
        world = nil,
        props = {},
        simulation = nil,
        error_message = nil,
    }, App)
end

function App:load()
    local ok, world_or_error = pcall(function()
        local world = Terrain.from_filesystem(self.filesystem, "data/diorama/terrain")
        local props = {}
        local props_path = "data/diorama/native-props.txt"
        if self.filesystem:exists(props_path) then
            local loaded_props, props_error = Props.from_filesystem(self.filesystem, props_path,
                "data/diorama/voxels")
            assert(loaded_props, props_error)
            props = loaded_props
        end
        return { world = world, props = props }
    end)
    if not ok then
        self.error_message = world_or_error
        return
    end
    self.world = world_or_error.world
    self.props = world_or_error.props
    self.simulation = Simulation.new(self.world.spawn, self.world)
end

function App:update(delta_seconds)
    if not self.simulation then
        return
    end
    self.accumulator = self.accumulator + math.max(0, delta_seconds)
    local tick_limit = 8
    local ticks = 0
    while self.accumulator >= App.FIXED_STEP_SECONDS and ticks < tick_limit do
        local frame = self.input:consume_frame()
        self.attack:route_input(frame.newly_pressed_buttons, false, 0)
        self.simulation:tick(frame.actions)
        self.accumulator = self.accumulator - App.FIXED_STEP_SECONDS
        ticks = ticks + 1
    end
    if ticks == tick_limit then
        self.accumulator = 0
    end
end

function App:draw()
    local width, height = love.graphics.getDimensions()
    if self.error_message then
        love.graphics.clear(0.035, 0.047, 0.075, 1)
        love.graphics.setColor(1, 0.45, 0.4, 1)
        love.graphics.printf("LÖVE2D migration could not load authored terrain:\n" .. tostring(self.error_message),
            32, height * 0.4, width - 64, "center")
        return
    end
    Diorama.draw(self.world, self.simulation, width, height, self.props)
    love.graphics.setColor(0.93, 0.95, 0.90, 1)
    love.graphics.print("FFA — LÖVE2D migration slice", 24, 20)
    love.graphics.print("Arrow keys move  |  authored 1/16 step  |  fixed tick " .. self.simulation.tick_count,
        24, height - 46)
    love.graphics.print(string.format("position %.3f, %.3f, %.3f  facing %s",
        self.simulation.position.x, self.simulation.position.y, self.simulation.position.z,
        self.simulation.facing), 24, height - 26)
    love.graphics.print("attack state " .. self.attack.state, width - 150, height - 26)
end

return App
