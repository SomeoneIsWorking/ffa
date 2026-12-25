-- The player's touch triggers in the live session. moveObject probes the player's step from its
-- room-local source pixels (Terrain:source_pixel_position), love/game/room_touch_trigger.lua answers
-- the script its probes reach over the room's live metatiles, and the story it hands back starts with
-- the probe's direction byte and the player's collision flags as runScriptByIndex's A and C.
local LockedDoor = require("love.app.locked_door")
local MetatileAttributes = require("love.game.room_metatile_attributes")
local PictureRoom = require("love.app.picture_room")
local PlayerForm = require("love.game.player_form")
local RoomFlow = require("love.app.room_flow")
local Touch = require("love.game.room_touch_trigger")

local RoomTouch = {}

local function failure(message)
    return { ok = false, error = message }
end

-- Whether the port can carry a touch through: every operation of its programs is ported, and every room
-- they load is authored or a picture (a scene may cut to the black room). A place that is not built yet is a closed door, not a failure of the game.
function RoomTouch.is_open(app, story)
    if not story.programs[story.source.rom_offset] then return false end
    for _, program in pairs(story.programs) do
        if program.unsupported then return false end
        for _, instruction in ipairs(program.instructions) do
            local to = instruction.room_x and { map = instruction.map, room = { x = instruction.room_x, z = instruction.room_y } }
            if to and not app.room_session:authors(to) and not PictureRoom.shows(app, to) then return false end
        end
    end
    return true
end

-- `previous` is the player's authored position before this tick's move.
function RoomTouch.after_move(app, previous)
    -- $0A1E: no probe while a script runs (wMainGameStateFlags bit 1).
    if app.room_session.runner:is_active()
        or app.room_story_session ~= nil and app.room_story_session:is_active() then
        return { ok = true }
    end
    local world, position = app.world, app.simulation.position
    local room, previous_room = world:room_position(position), world:room_position(previous)
    -- Guest positions are room-local; a step across a room edge is the scroll, not a probe.
    if not room or not previous_room or room.x ~= previous_room.x or room.z ~= previous_room.z then
        return { ok = true }
    end
    local probes, probe_error = Touch.probes(Touch.beside_wall(world:source_pixel_position(previous),
        world:source_pixel_position(position)))
    if not probes then return failure(probe_error) end
    if #probes == 0 then return { ok = true } end
    local art, words = app.room_art_runtime:current(), app.map_collision.metatile_attributes
    local found = Touch.find(probes, function(tile_x, tile_y)
        return MetatileAttributes.word(art, words, room, tile_x, tile_y)
    end, app.room_session:record(room))
    if not found.ok or not found.touch then return found end
    if found.touch.unused then
        return failure(string.format("map $%02X room (%d,%d) touch trigger $%02X names the unused script $ffff",
            app.room_session.map, room.x, room.z, found.touch.position))
    end
    if not RoomTouch.is_open(app, found.touch.story) then
        -- The player is held at the threshold; one already on the metatile walks off it freely.
        if found.direction < Touch.LEAVING then assert(app.simulation:place(previous)) end
        return { ok = true, closed = true }
    end
    return { ok = true, touch = found.touch, direction = found.direction, story = LockedDoor.special(found.touch.story, app.inventory),
        trigger = { player_facing = found.direction, collision_flags = PlayerForm.source_collision_flags(app.simulation.form) } }
end

-- A tile script that something other than the player set off, run once the tick is over: the first one of the tick
-- (runScriptByIndex 00:31AD drops the rest).
-- `lasting`: happens once only, like a death, and waits for a script that comes in between.
function RoomTouch.queue(app, story, trigger, lasting)
    if not app.queued_story and not RoomFlow.script_running(app) then
        app.queued_story = { story = story, trigger = trigger, room = lasting and app.room_session.current }
    end
end

-- Before the move, what has waited since an earlier tick: a shut door the hero leans on takes every tick it can get (issue 0234).
function RoomTouch.start_waiting(app)
    if app.queued_story and app.queued_story.waited then RoomTouch.start_queued(app) end
end

function RoomTouch.start_queued(app)
    local queued = app.queued_story
    app.queued_story = nil
    if not queued or queued.waited and queued.room ~= app.room_session.current then return end
    if RoomFlow.script_running(app) then
        if queued.room then queued.waited, app.queued_story = true, queued end
        return
    end
    local started = RoomFlow.start_story(app, app.room_session.current, queued.story, queued.trigger)
    assert(started.ok, started.error)
end

-- The script tiles under an object's probes, with its own collision flags as runScriptByIndex's C.
function RoomTouch.object_probes(app, room, probes, collision_flags)
    if RoomFlow.script_running(app) then return end
    local art, words = app.room_art_runtime:current(), app.map_collision.metatile_attributes
    local found = Touch.find(probes, function(tile_x, tile_y)
        return MetatileAttributes.word(art, words, room, tile_x, tile_y)
    end, app.room_session:record(room))
    assert(found.ok, found.error)
    if found.touch and found.touch.story and RoomTouch.is_open(app, found.touch.story) then
        RoomTouch.queue(app, found.touch.story,
            { player_facing = found.direction, collision_flags = collision_flags })
    end
end

return RoomTouch
