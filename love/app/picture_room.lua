-- Rooms that are no place to stand in: the title map's pictures (map $07; the ending's last is "The End" and the
-- seedling) and the wholly black room, map $0F (5,5), that scenes talk over. They are shown flat, as the map
-- screen is, and `app.picture_room` holds the one the story is at.
local MapCollision = require("love.assets.map_collision")
local MapHeader = require("love.assets.map_header")
local MapOverviewRender = require("love.render.map_overview")
local Overview = require("love.assets.overview")

local PictureRoom = {}

local function is_blank(rom, location)
    local header = MapHeader.decode(rom, location.map)
    local tiles = header and MapCollision.room_tiles(rom, header, location.room.x, location.room.z)
    if not tiles then return false end
    for _, tile in ipairs(tiles) do if tile ~= tiles[1] then return false end end
    return true
end

-- Whether a location is shown as a picture, with no place built for it.
function PictureRoom.shows(app, location)
    return location.map == Overview.SHEET_MAP or is_blank(app.rom_bytes, location)
end

-- After a load: `offstage` when no stage is built there.
function PictureRoom.enter(app, location, offstage)
    app.picture_room = nil
    if not offstage then return { ok = true } end
    if location.map == Overview.SHEET_MAP then
        local picture, picture_error = Overview.room_picture(app.rom_bytes, location.room)
        if not picture then return { ok = false, error = picture_error } end
        -- lcdcLetterboxEffect 01:4050 hides the top and bottom rows, where the sparkle's four frames lie ready.
        for _, first in ipairs({ 0, picture.width * (picture.height - 16) }) do
            for index = 1, picture.width * 16 do picture.pixels[first + index] = 3 end
        end
        app.picture_room = { picture = picture }
    elseif is_blank(app.rom_bytes, location) then
        app.picture_room = {}
    end
    return { ok = true }
end

-- sSET_ROOM_TILE there only changes the picture.
function PictureRoom.set_tile(app, command)
    local shown = app.picture_room and app.picture_room.picture
    if not shown or not Overview.set_metatile(shown, command.x, command.y, command.tile) then
        return { ok = false, error = string.format("sSET_ROOM_TILE $%02x at (%d,%d) has no picture to change",
            command.tile, command.x, command.y) }
    end
    shown.version = (shown.version or 0) + 1
    return { ok = true, closed = false }
end

-- Draws the room; true when it is a picture with nothing over it.
function PictureRoom.draw(app, width, height)
    if app.picture_room.picture then
        MapOverviewRender.draw(app.picture_room.picture, false, app:colour_scheme():hud_ramp(), width, height)
        return true
    end
    love.graphics.clear(0, 0, 0, 1)
    return false
end

return PictureRoom
