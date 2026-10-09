-- The final setup of a script room load: loadMapInstantFinalSetup 01:43EE and
-- loadMapWithShutterFinalSetup 01:43A3, with drawRoomFromMap's loadMap (applied here, see
-- love/game/room_load_sequence.lua). The room session moves the location; this composes the player,
-- the attack table and the live area around it.
local RoomArea = require("love.app.room_area")
local WorldMapInstall = require("love.app.world_map_install")

local RoomLoad = {}

local function failure(message)
    return { ok = false, error = message }
end

-- showPlayerAtTile 01:44A5: 8-bit x = tile x * 8 + 8, y = tile y * 8 + 16, room-local source pixels.
function RoomLoad.player_source(tile_x, tile_y)
    return { x = (tile_x * 8 + 8) % 0x100, y = (tile_y * 8 + 16) % 0x100 }
end

-- `command` carries the decoded operands: map, room_x, room_y, tile_x, tile_y.
function RoomLoad.place(app, command)
    local location = { map = command.map, room = { x = command.room_x, z = command.room_y } }
    local source = RoomLoad.player_source(command.tile_x, command.tile_y)
    -- Offstage the player keeps its last authored position; nothing simulates or draws it there.
    local position
    if app.room_session:authors(location) then
        position = app.world_maps:entry(location.map).world:position_from_source(location.room, source)
        if not position then
            return failure(string.format("room load target map $%02x room (%d,%d) source (%d,%d) has no authored floor",
                command.map, command.room_x, command.room_y, source.x, source.y))
        end
    end
    local loaded = app.room_session:load(location)
    if not loaded.ok then return loaded end
    if loaded.map_changed then WorldMapInstall.install(app, app.world_maps:entry(location.map)) end
    if position and not app.simulation:place(position) then
        return failure("room load could not place the player")
    end
    -- playerAttackDestroy 01:4417 (instant) and 01:43E7 (shutter).
    app.attack_runtime:destroy_all()
    local installed = RoomArea.install(app, loaded.current)
    if not installed.ok then return installed end
    return { ok = true, offstage = loaded.offstage, location = loaded.location, current = loaded.current,
        source = source }
end

return RoomLoad
