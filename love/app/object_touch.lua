-- The player's move against the area's class-$8x objects: checkNpcsForCollisions 02:4244 from
-- moveObject, friendlyCollisionHandling 03:4574 and playerCollisionHandling .scriptOnTouch 01:5010.
-- A push moves the object and the scan goes on; a script refuses the move, faces the two off and runs
-- the object's script (NPC data +$14) with A = the player's side and C = $81. A start on the idle or
-- blocked path is dropped (runScriptByIndex 00:31AD with wMainGameStateFlags bit 1), the face-off is not.
local Direction = require("love.game.collision_direction")
local Playfield = require("love.game.playfield")
local PlayerForm = require("love.game.player_form")
local RoomFlow = require("love.app.room_flow")
local ScriptedChest = require("love.app.scripted_chest")
local Scripts = require("love.assets.room_scripts")
local SecretWall = require("love.app.secret_wall")
local Touch = require("love.game.player_script_touch")

local ObjectTouch = {}

-- runScriptByIndex's C for a talk (03:45F1).
ObjectTouch.TRIGGER_COLLISION_FLAGS = 0x81

local FACING_BITS = { east = Direction.EAST, west = Direction.WEST, north = Direction.NORTH,
    south = Direction.SOUTH }

local function failure(message)
    return { ok = false, error = message }
end

-- The class-$8x candidates in scan order (object IDs 7..$13).
local function talk_targets(lifecycle)
    local targets = {}
    for _, target in ipairs(lifecycle:collision_targets()) do
        if target.active ~= false and type(target.collision_flags) == "number"
            and math.floor(target.collision_flags / 16) * 16 == Touch.CLASS then
            targets[#targets + 1] = target
        end
    end
    table.sort(targets, function(a, b) return a.object_id < b.object_id end)
    return targets
end

-- What is pushed out of the room's picture, or off its floor, goes there all the same: FFA asks no tile (03:460F sets
-- wMainGameStateFlags bits 1-3 for the move). It keeps its height.
local function place(app, room, target, source)
    local position = app.world:position_from_source(room, source)
        or { x = room.x * 10 + source.x / 16, y = target.position.y, z = room.z * 8 + source.y / 16 }
    target.position, target.y = position, position.y
end

-- Runs the script the touched object carries, or its scripted chest's; `side` is the player's side of it.
function ObjectTouch.start_script(app, target, side)
    if type(target.open_script_index) == "number" then
        return app.chest_session:start(target.object_id, target.open_script_index)
    end
    local script_index = target.definition and target.definition.script_index
    script_index = type(script_index) == "number" and ScriptedChest.resolve(app, script_index) or nil
    if not script_index then return { ok = true, started = false } end
    app.touched_object_id = target.object_id
    local story, story_error = Scripts.story_for_index(app.rom_bytes, script_index)
    if not story then return failure(string.format("object $%02x script %d: %s", target.object_id,
        script_index, story_error)) end
    return RoomFlow.start_story(app, app.room_session.current, story,
        { player_facing = side, collision_flags = ObjectTouch.TRIGGER_COLLISION_FLAGS })
end

local function face_off(app, room, target, before, side, stepped)
    local placed = Touch.face_off(before, Playfield.source_of(app.world, target.position),
        FACING_BITS[app.simulation.facing])
    if not placed.ok then return placed end
    -- In a doorway the grid's nearest place may be past the room's edge: the player then stays where it stands.
    local player = app.world:position_from_source(room, placed.player_source)
    if player then assert(app.simulation:place(player)) end
    place(app, room, target, placed.object_source)
    target.direction = placed.object_facing
    if not stepped then return { ok = true, touched = true, started = false } end
    local started = ObjectTouch.start_script(app, target, side)
    if not started.ok then return started end
    return { ok = true, touched = true, started = started.started ~= false, object_id = target.object_id }
end

-- `before` is the player's position before this tick's move; `stepped` whether the move went ahead.
function ObjectTouch.after_move(app, before, stepped)
    if PlayerForm.source_collision_flags(app.simulation.form) ~= Touch.PLAYER_COLLISION_FLAGS
        or app.player_hurt and app.player_hurt.timer > 0 -- $C1 while it blinks (01:4F9E), and only $C9 touches
        or not app.room_npc_lifecycle or RoomFlow.script_running(app)
        or app.chest_session and app.chest_session:is_active() then
        return { ok = true, touched = false }
    end
    local room = app.world:room_position(before)
    local from = app.world:source_pixel_position(before)
    local to = app.world:source_pixel_position(app.simulation.position)
    if not room or not from or not to then return failure("object touch has no source projection") end
    local direction_byte = stepped and Touch.STEPPING + FACING_BITS[app.simulation.facing] or 0
    for _, target in ipairs(talk_targets(app.room_npc_lifecycle)) do
        local at = Playfield.source_of(app.world, target.position)
        if at and Touch.overlaps(to, at) and not SecretWall.walled_in(app, target) then
            local decided = Touch.decide(from, at, direction_byte, target.direction)
            if not decided.ok then return decided end
            if decided.action == "script" then
                return face_off(app, room, target, from, decided.direction, stepped)
            end
            place(app, room, target, { x = at.x + decided.delta.x, y = at.y + decided.delta.y })
            target.object_direction_byte = decided.object_direction
            -- call_03_4e15: what it was doing is over and it chooses anew on its next tick.
            target.action_dropped, target.behavior_delay = true, 1
            target.collision_flags = target.default_collision_flags or target.collision_flags
        end
    end
    return { ok = true, touched = false }
end

return ObjectTouch
