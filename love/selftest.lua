package.path = "./?.lua;./?/init.lua;" .. package.path

local Input = require("love.input")
local Simulation = require("love.game.simulation")
local Terrain = require("love.world.terrain")
local App = require("love.app")
local Attack = require("love.game.attack")

local files = {
    ["data/diorama/terrain/00-00-00.terrain"] = "level-row 0 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 1 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 2 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 3 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 4 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 5 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 6 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 7 0 0 0 0 0 0 0 0 0 0\n",
    ["data/diorama/terrain/00-map.terrain"] = "support ground level=0 wall=$00 projection=world 0 0 1 0 1 1 0 1\n",
    ["data/diorama/native-start.txt"] = "spawn 1 1 0\n",
}
local fs = {
    read = function(_, path) assert(files[path], "missing fixture " .. path); return files[path] end,
    list = function() return { "00-00-00.terrain", "00-map.terrain" } end,
    exists = function(_, path) return files[path] ~= nil end,
}

local world = Terrain.from_filesystem(fs, "data/diorama/terrain")
assert(world:floor_at({ x = 1, y = 0, z = 1 }) == 0)
local simulation = Simulation.new(world.spawn, world)
assert(simulation:tick({ right = true, left = true, up = true, down = true }))
assert(simulation.position.x == 1 + Simulation.STEP)
assert(simulation.facing == Simulation.FACING.east)
local input = Input.new()
input:keypressed("right")
input:keypressed("left")
assert(input:actions().right and input:actions().left)
input:keyreleased("right")
assert(not input:actions().right and input:actions().left)
local attack = Attack.new()
assert(attack:route_input(Input.A, false, 0) and attack.state == Attack.ATTACK)
assert(attack:finish_dispatch(false) == Attack.NORMAL)
assert(not attack:route_input(Input.A, true, 0))
assert(not attack:route_input(Input.A, false, Attack.MOOGLE_FLAG))
assert(attack:route_input(Input.B, false, 0))
assert(attack:finish_dispatch(true) == Attack.ATTACK)
local app = App.new(fs)
app:load()
assert(app.simulation ~= nil and app.world ~= nil)
app.input:keypressed("z")
app:update(1 / 59.727500569606)
assert(app.simulation.tick_count == 1 and app.attack.state == Attack.ATTACK)
print("love selftest: authored terrain, priority movement, and input mapping passed")
