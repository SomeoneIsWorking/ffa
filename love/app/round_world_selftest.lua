-- The overworld goes on over its edges: a hero who walks on comes in at the other side, in the room FFA's own nibbles name, by
-- the way back too; and the land drawn over the edge meets the ground before it.
local Activation = require("love.app.room_story_activation_selftest")
local Door = require("love.game.room_door")
local RoundWorld = require("love.world.round_world")
local Simulation = require("love.game.simulation")

local Selftest = {}

local WAYS = {
    { from = { x = 136, z = 127.5 }, press = "down", back = "up", room = { x = 13, z = 0 }, entered = Door.NORTH },
    { from = { x = 159.5, z = 3.5 }, press = "right", back = "left", room = { x = 0, z = 0 }, entered = Door.WEST },
    { from = { x = 159.5, z = 12.5 }, press = "right", back = "left", room = { x = 0, z = 1 }, entered = Door.WEST },
}
local TICKS = 24

local function walk(simulation, button)
    for _ = 1, TICKS do assert(simulation:tick({ [button] = true }), "the way over the edge is shut") end
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local world = app.world
    local stage = assert(world:stage_at({ x = 136, y = 0, z = 1 }))
    for _, way in ipairs(WAYS) do
        local from = { x = way.from.x, z = way.from.z }
        from.y = assert(world:ground_at({ x = from.x, y = 0, z = from.z }), "no ground at the edge")
        local simulation = Simulation.new(from, world, nil)
        local left = world:room_position(from)
        walk(simulation, way.press)
        local room = world:room_position(simulation.position)
        assert(room.x == way.room.x and room.z == way.room.z, "the edge leads to another room")
        assert(Door.entered_through(left, room) == way.entered, "the room over the edge is entered by the wrong side")
        walk(simulation, way.back)
        assert(simulation.position.x == from.x and simulation.position.z == from.z, "the way back leads elsewhere")

        -- One of the copies lays the far side's edge against this one.
        local horizontal = way.press == "right"
        local here = horizontal and { x = 159.5, z = from.z } or { x = from.x, z = 127.5 }
        local there = horizontal and { x = 0.5, z = from.z } or { x = from.x, z = 0.5 }
        here.y, there.y = world:floor_at({ x = here.x, y = 0, z = here.z }), world:floor_at({ x = there.x, y = 0, z = there.z })
        local before, beyond, joined = stage:lift(here), stage:lift(there), false
        for _, shift in ipairs(RoundWorld.copies(here)) do
            local x, z = beyond.x + shift.x - before.x, beyond.z + shift.z - before.z
            joined = joined or x == (horizontal and 1 or 0) and z == (horizontal and 0 or 1)
        end
        assert(joined and math.abs(beyond.y - before.y) <= 0.5, "the land over the edge does not meet the ground before it")
    end
    print("round world: the beach goes on to the northern island and the island to the north-western shore, and back")
    return true
end

return Selftest
