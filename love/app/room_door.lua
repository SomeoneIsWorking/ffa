-- The player's door scripts in the live session (issue 0171). Before the player's move, the request's
-- direction and the player's room-local source pixels go through love/game/room_door.lua over the
-- room's live metatiles and wDoorStates (RoomSession.doors); a door that runs a script refuses the
-- move, turns the player and starts the script with the door's direction as A and $C9 as C.
local Door = require("love.game.room_door")
local MetatileAttributes = require("love.game.room_metatile_attributes")
local PlayerForm = require("love.game.player_form")
local Simulation = require("love.game.simulation")

local RoomDoor = {}

local DIRECTION_BITS = { east = Door.EAST, west = Door.WEST, north = Door.NORTH, south = Door.SOUTH }
-- runScriptAndStopKnockback 01:51C2 hands every door script C = $C9.
RoomDoor.TRIGGER_FLAGS = 0xC9

local function failure(message)
    return { ok = false, error = message }
end

-- `actions` is this tick's movement request.
function RoomDoor.before_move(app, actions)
    local doors, facing = app.room_session.doors, Simulation.requested_facing(actions)
    -- 00:07EF: no door script while a script runs (wMainGameStateFlags bit 1).
    if not doors or not facing or app.room_session.runner:is_active()
        or app.room_story_session ~= nil and app.room_story_session:is_active() then
        return { ok = true, started = false }
    end
    local world, position = app.world, app.simulation.position
    local room, source = world:room_position(position), world:source_pixel_position(position)
    if not room or not source then return failure("door check has no source projection of the player") end
    local art, words = app.room_art_runtime:current(), app.map_collision.metatile_attributes
    local attribute_error
    local view = { bytes = doors.bytes, states = doors.states, attribute = function(tile_y, tile_x)
        local word, word_error = MetatileAttributes.word(art, words, room, tile_x, tile_y)
        attribute_error = attribute_error or word_error
        return word or 0
    end }
    local found = Door.script(view, source, DIRECTION_BITS[facing],
        PlayerForm.source_collision_flags(app.simulation.form))
    if attribute_error then return failure(attribute_error) end
    if not found then return { ok = true, started = false } end
    local story = doors.stories[found.script_index]
    if not story then
        return failure(string.format("map $%02X room (%d,%d) door script %d has no decoded story",
            app.room_session.map, room.x, room.z, found.script_index))
    end
    app.simulation:face(facing)
    local started = app:start_room_story(app.room_session.current, story,
        { player_facing = found.trigger, collision_flags = RoomDoor.TRIGGER_FLAGS })
    if not started.ok then return started end
    return { ok = true, started = true, script_index = found.script_index, trigger = found.trigger }
end

return RoomDoor
