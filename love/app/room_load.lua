-- The final setup of a script room load: loadMapInstantFinalSetup 01:43EE and
-- loadMapWithShutterFinalSetup 01:43A3, with drawRoomFromMap's loadMap (applied here, see
-- love/game/room_load_sequence.lua). The room session moves the location; this composes the player,
-- the attack table and the live area around it.
local Follower = require("love.app.follower")
local RoomArea = require("love.app.room_area")
local PictureRoom = require("love.app.picture_room")
local PlayerPlacement = require("love.app.player_placement")
local WorldMapInstall = require("love.app.world_map_install")

local RoomLoad = {}

local function failure(message)
    return { ok = false, error = message }
end

RoomLoad.player_source = PlayerPlacement.source_of_tile

-- `command` carries the decoded operands: map, room_x, room_y, tile_x, tile_y.
function RoomLoad.place(app, command)
    return RoomLoad.enter(app, { map = command.map, room = { x = command.room_x, z = command.room_y } },
        RoomLoad.player_source(command.tile_x, command.tile_y))
end

-- A script's move into `location` with the player on room-local source pixels: a load's final setup, or
-- the end of a scripted scroll (love/app/story_scroll.lua).
function RoomLoad.enter(app, location, source)
    -- Offstage the player keeps its last authored position; nothing simulates or draws it there.
    local position, out_of_view
    if app.room_session:authors(location) then
        position, out_of_view = PlayerPlacement.locate(app.world_maps:entry(location.map).world, location.room, source)
        if not position then
            return failure(string.format("room load target map $%02x room (%d,%d) source (%d,%d) has no authored floor",
                location.map, location.room.x, location.room.z, source.x, source.y))
        end
    end
    local loaded = app.room_session:load(location)
    if not loaded.ok then return loaded end
    if loaded.map_changed then
        WorldMapInstall.install(app, app.world_maps:entry(location.map))
        -- The map came back with every doorway closed, the ones out of this room among them.
        local redrawn = app.room_session:install_room(loaded.current.room, 0)
        if not redrawn.ok then return redrawn end
    end
    if position and not app.simulation:place(position) then
        return failure("room load could not place the player")
    end
    app.simulation.out_of_view = out_of_view
    local pictured = PictureRoom.enter(app, loaded.location, loaded.offstage)
    if not pictured.ok then return pictured end
    local installed = RoomArea.install(app, loaded.current)
    if not installed.ok then return installed end
    Follower.enter_room(app)
    app.curtain = false
    return { ok = true, offstage = loaded.offstage, location = loaded.location, current = loaded.current,
        source = source }
end

return RoomLoad
