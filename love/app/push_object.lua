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

-- What stands in a pushed object's way: another that can be pushed, or an enemy behind its shield (class $Bx), 16 pixels each way
-- (checkNpcsForCollisions 02:4247, 00:2D22, 00:0A33). It goes through people and monsters as in FFA. One that is in another already
-- may be pushed off it.
local function in_the_way(app, target, to)
    local from = target.position
    for _, other in ipairs(app.room_npc_lifecycle and app.room_npc_lifecycle:collision_targets() or {}) do
        local flags, at = other.collision_flags, other.position
        if other ~= target and other.active ~= false and at and type(flags) == "number" and flags >= 0xA0 and flags < 0xC0
            and math.abs(at.x - to.x) < 1 and math.abs(at.z - to.z) < 1
            and math.abs(at.x - to.x) + math.abs(at.z - to.z) < math.abs(at.x - from.x) + math.abs(at.z - from.z) then
            return true
        end
    end
    return false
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
    if not to.y or in_the_way(app, target, to) then return false end
    target.position, target.y, target.pushed_facing = to, to.y, facing
    local probes = assert(Touch.probes(source, { x = x, y = y }))
    if #probes > 0 then RoomTouch.object_probes(app, Playfield.room_of(world, to), probes, target.collision_flags) end
    return true
end

-- The way a move went, or `facing` of none.
local function heading(from, to, facing)
    local dx, dz = to.x - from.x, to.z - from.z
    if dx == 0 and dz == 0 then return facing end
    if math.abs(dx) > math.abs(dz) then return dx > 0 and "east" or "west" end
    return dz > 0 and "south" or "north"
end

-- `before` is the player's position before this tick's move, `stepped` whether the move went ahead. Answers true when something
-- that cannot be pushed holds the player up.
function PushObject.after_move(app, before, stepped)
    if not stepped or app.simulation.form ~= PlayerForm.NORMAL or RoomFlow.script_running(app) then return end
    local world, position = app.world, app.simulation.position
    local at, room, left = world:source_pixel_position(position), world:room_position(position), world:room_position(before)
    if not at or room.x ~= left.x or room.z ~= left.z then return end
    for _, target in ipairs(app.room_npc_lifecycle and app.room_npc_lifecycle:collision_targets() or {}) do
        local source = PushObject.is_pushable(target) and Playfield.source_of(world, target.position)
        if source and ScriptTouch.overlaps(at, source) then
            local side = CollisionDirection.between(before, target.position, 0)
            local facing, way = PlayerHurt.facing_of(side), heading(before, position, app.simulation.facing)
            -- An object made on top of the player lets it walk off. A floor may carry the player another way than it faces.
            if facing ~= way then return end
            app.simulation.position = before
            if push(app, target, facing) then
                -- Set back between two lines of the grid, the hero still walks the step begun to its end.
                local from = world:source_pixel_position(before)
                local along = (way == "east" or way == "west") and from.x or from.y
                if not app.simulation.slide and along % 8 ~= 0 then app.simulation.stride = way end
                return
            end
            -- Before what gives no way the step begun is over, or it would go on against it for ever; a floor lets the pad try too.
            app.simulation.stride, app.simulation.slide = nil, nil
            return true
        end
    end
end

return PushObject
