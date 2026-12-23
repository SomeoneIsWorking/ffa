-- scriptOpCodePlayerJump 00:0D1B: objectJumpHandler 01:76AB for the player, one phase at a time. A running
-- script holds wMainGameStateFlags bit 3 (00:31A5), so the flight meets no tile (moveGridlessObject 00:0919).
-- The hop itself is height (simulation.jump_height).
local JumpHandler = require("love.game.npc_object_jump_handler")
local NpcObjectJump = require("love.game.npc_object_jump")
local PlayerPlacement = require("love.app.player_placement")

local PlayerJump = {}
PlayerJump.__index = PlayerJump

-- playerJumpInit 00:0D51 holds the first phase one frame and every later one eight (00:0D47).
PlayerJump.PHASE_FRAMES = 8
local DIRECTIONS = { east = 1, west = 2, north = 4, south = 8 }
local PIXEL, ROOM_WIDTH, ROOM_DEPTH = 1 / 16, 10, 8

function PlayerJump.start(app, action)
    if not JumpHandler.is_action(action) then
        return nil, string.format("$8B PlayerJump argument $%02x is outside objectJumpHandler", action)
    end
    return setmetatable({ app = app, action = action, phase = 0, frames = 1,
        room = app.world:room_position(app.simulation.position) }, PlayerJump)
end

function PlayerJump:_land()
    local simulation, world = self.app.simulation, self.app.world
    simulation.jump_height = nil
    local position = simulation.position
    local floor = world:floor_at(position)
    if floor then
        simulation.position = { x = position.x, y = floor, z = position.z }
        return { ok = true, complete = true }
    end
    local placed, out_of_view = PlayerPlacement.locate(world, self.room,
        { x = (position.x - self.room.x * ROOM_WIDTH) / PIXEL, y = (position.z - self.room.z * ROOM_DEPTH) / PIXEL })
    if not placed then return { ok = false, error = "a player's jump ended in a room without a floor" } end
    simulation:place(placed)
    simulation.out_of_view = out_of_view
    return { ok = true, complete = true }
end

function PlayerJump:tick()
    self.frames = self.frames - 1
    if self.frames > 0 then return { ok = true, complete = false } end
    local simulation = self.app.simulation
    local step = NpcObjectJump.dispatch_unobstructed_profile(self.action - 0x20, self.action, self.phase,
        DIRECTIONS[simulation.facing], simulation.position)
    if not step.ok then return step end
    if step.complete then return self:_land() end
    local rise = JumpHandler.rise(self.action, self.phase) or 0
    step.position.z = step.position.z - rise * PIXEL
    simulation.position, simulation.jump_height = step.position, (simulation.jump_height or 0) + rise
    self.phase, self.frames = step.action_result, PlayerJump.PHASE_FRAMES
    return { ok = true, complete = false }
end

return PlayerJump
