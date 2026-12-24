-- The player's door scripts in the live session (issue 0171). Before the player's move, the request's
-- direction and the player's room-local source pixels go through love/game/room_door.lua over the
-- room's live metatiles and wDoorStates (RoomSession.doors); a door that runs a script refuses the
-- move, turns the player and hands back the story to start with the door's direction as A and $C9 as C.
local Follower = require("love.app.follower")
local Door = require("love.game.room_door")
local LockedDoor = require("love.app.locked_door")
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
    -- Here the hero may stand half over a wall, where FFA lets nobody; a door asks only who walks into it, not who walks along it.
    if not found or found.trigger ~= DIRECTION_BITS[facing] then return { ok = true, started = false } end
    local story = doors.stories[found.script_index]
    if not story then
        return failure(string.format("map $%02X room (%d,%d) door script %d has no decoded story",
            app.room_session.map, room.x, room.z, found.script_index))
    end
    if found.script_index == LockedDoor.KEY_SCRIPT then story = LockedDoor.ask(story, app.inventory) end
    app.simulation:face(facing)
    return { ok = true, started = true, story = story, script_index = found.script_index,
        trigger = { player_facing = found.trigger, collision_flags = RoomDoor.TRIGGER_FLAGS } }
end

-- $E0-$E7: openDoor 00:235B and closeDoor 00:22FE. Closing pushes the player standing in the doorway
-- back into the room (call_00_22bb, then updatePlayerPostion 01:498E).
function RoomDoor.execute(app, command)
    local set = app.room_session:set_door(command.direction, command.open)
    if not set.ok or not set.changed or command.open then return set end
    local world, position = app.world, app.simulation.position
    local room, source = world:room_position(position), world:source_pixel_position(position)
    if not room or not source then return failure("closeDoor has no source projection of the player") end
    -- 00:2346: a companion standing in the doorway is pushed out of it as well.
    local follower = Follower.current(app)
    local follower_source = follower and world:source_pixel_position(follower.position)
    local follower_pushed = follower_source and Door.close_push(command.direction, follower_source)
    local clear = follower_pushed and world:position_from_source(room, follower_pushed)
    if clear then follower.position, follower.y = clear, clear.y end
    local pushed = Door.close_push(command.direction, source)
    if not pushed then return set end
    local target = world:position_from_source(room, pushed)
    if not target or not app.simulation:place(target) then
        return failure(string.format("closeDoor pushes the player to source (%d,%d), which has no authored floor",
            pushed.x, pushed.y))
    end
    return set
end

-- loadSRAMInitScriptOpenDoorIfInDoorway 02:7ABF: a loaded save standing in a doorway opens that door.
function RoomDoor.restore_doorway(app)
    local world = app.world
    local source = world:source_pixel_position(app.simulation.position)
    if not source then return failure("a loaded save has no source projection of the player") end
    local direction = Door.doorway(source)
    if not direction then return { ok = true, changed = false } end
    return app.room_session:set_door(direction, true)
end

return RoomDoor
