-- The player against a snowman or an empty chest (class $Ax): pushableCollisionHandling 00:2D22. The object goes one
-- pixel the way it is pushed and the player, whose own move of the tick is refused, follows on the next. Off the
-- 8 px grid it keeps the way it was going (processPhysicsForObject 00:06AD). On a tile with a script it runs it, as
-- its own collision flags ask (moveObject 00:09C5): the snowman that holds a switch down.
local CollisionDirection = require("love.game.collision_direction")
local PlayerForm = require("love.game.player_form")
local PlayerHurt = require("love.game.player_hurt")
local Playfield = require("love.game.playfield")
local RoomFlow = require("love.app.room_flow")
local RoomTouch = require("love.app.room_touch")
local ScriptTouch = require("love.game.player_script_touch")
local Touch = require("love.game.room_touch_trigger")
local Walkability = require("love.world.walkability")

local PushObject = {}

PushObject.CLASS = 0xA0

local STEPS = { east = { 1, 0 }, west = { -1, 0 }, north = { 0, -1 }, south = { 0, 1 } }

function PushObject.is_pushable(target)
    local flags = target.collision_flags
    return target.active ~= false and type(flags) == "number" and flags - flags % 0x10 == PushObject.CLASS
end

-- One pixel of `target` toward `facing`; whether it moved.
local function push(app, target, facing)
    local world, step, from = app.world, STEPS[facing], target.position
    local source = Playfield.source_of(world, from)
    if not source then return false end
    if source.x % 8 ~= 0 or source.y % 8 ~= 0 then
        facing = target.pushed_facing or facing
        step = STEPS[facing]
    end
    local x, y = source.x + step[1], source.y + step[2]
    if x < Playfield.MIN_X or x > Playfield.MAX_X or y < Playfield.MIN_Y or y > Playfield.MAX_Y then return false end
    local to = { x = from.x + step[1] / 16, y = from.y, z = from.z + step[2] / 16 }
    to.y = Walkability.floor_for_step(world, app.prop_collision, from, to)
    if not to.y then return false end
    target.position, target.y, target.pushed_facing = to, to.y, facing
    local probes = assert(Touch.probes(source, { x = x, y = y }))
    if #probes > 0 then RoomTouch.object_probes(app, Playfield.room_of(world, to), probes, target.collision_flags) end
    return true
end

-- `before` is the player's position before this tick's move, `stepped` whether the move went ahead.
function PushObject.after_move(app, before, stepped)
    if not stepped or app.simulation.form ~= PlayerForm.NORMAL or RoomFlow.script_running(app) then return end
    local world, position = app.world, app.simulation.position
    local at, room, left = world:source_pixel_position(position), world:room_position(position), world:room_position(before)
    if not at or room.x ~= left.x or room.z ~= left.z then return end
    for _, target in ipairs(app.targets) do
        local source = PushObject.is_pushable(target) and Playfield.source_of(world, target.position)
        if source and ScriptTouch.overlaps(at, source) then
            local side = CollisionDirection.between(before, target.position, 0)
            local facing = PlayerHurt.facing_of(side)
            -- An object made on top of the player lets it walk off.
            if facing ~= app.simulation.facing then return end
            -- Before what gives no way the step begun is over, or it would go on against it for ever.
            if not push(app, target, facing) then app.simulation.stride = nil end
            app.simulation.position = before
            return
        end
    end
end

return PushObject
