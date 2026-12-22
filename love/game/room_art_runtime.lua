local MapArt = require("love.assets.map_art")
local MapHeader = require("love.assets.map_header")

local RoomArtRuntime = {}
RoomArtRuntime.__index = RoomArtRuntime

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8

local function failure(message)
    return { ok = false, error = message }
end

local function integer(value)
    return type(value) == "number" and value == math.floor(value)
end

function RoomArtRuntime.new(art)
    if type(art) ~= "table" or type(art.rooms) ~= "table"
        or type(art.metatiles) ~= "table" or type(art.metatile_count) ~= "number" then
        return nil, "room art runtime requires a decoded map art bundle"
    end
    return setmetatable({ base = art, rooms = art.rooms, view = art, version = 0,
        mutations = {} }, RoomArtRuntime)
end

function RoomArtRuntime:current()
    return self.view
end

function RoomArtRuntime:set_tile(room_x, room_z, x, z, metatile)
    if not integer(room_x) or not integer(room_z) or not MapArt.room(self.view, room_x, room_z) then
        return failure("room art mutation names a room outside the map")
    end
    if not integer(x) or x < 0 or x >= ROOM_WIDTH
        or not integer(z) or z < 0 or z >= ROOM_HEIGHT then
        return failure("room art mutation names a tile outside the 10x8 room art grid")
    end
    if not integer(metatile) or metatile < 0 or metatile >= self.base.metatile_count
        or not self.base.metatiles[metatile + 1] then
        return failure("room art mutation names an undecoded metatile")
    end
    local room_index = MapHeader.room_index(self.base, room_x, room_z)
    local previous_room = self.rooms[room_index]
    if type(previous_room) ~= "table" or #previous_room ~= ROOM_WIDTH * ROOM_HEIGHT then
        return failure("room art mutation found a malformed source room")
    end
    local room = {}
    for index, value in ipairs(previous_room) do room[index] = value end
    local tile_index = z * ROOM_WIDTH + x + 1
    local previous = room[tile_index]
    room[tile_index] = metatile
    self:_replace_room(room_index, room)
    local mutation = { room_x = room_x, room_z = room_z, x = x, z = z,
        previous = previous, metatile = metatile, version = self.version }
    self.mutations[#self.mutations + 1] = mutation
    return { ok = true, mutation = mutation, art = self.view }
end

function RoomArtRuntime:_replace_room(room_index, room)
    local rooms = {}
    for index, value in ipairs(self.rooms) do rooms[index] = value end
    rooms[room_index] = room
    self.rooms, self.version = rooms, self.version + 1
    self.view = { map = self.base.map, width = self.base.width, height = self.base.height,
        metatiles = self.base.metatiles, rooms = rooms, metatile_count = self.base.metatile_count,
        attributes = self.base.attributes, base = self.base, version = self.version }
end

-- loadMap redrawing a room from the ROM on entry: its tiles replace any earlier writes. A room that
-- already holds `tiles` keeps its view and version.
function RoomArtRuntime:install_room(room_x, room_z, tiles)
    local current = MapArt.room(self.view, room_x, room_z)
    if not current then return failure("room art install names a room outside the map") end
    if type(tiles) ~= "table" or #tiles ~= ROOM_WIDTH * ROOM_HEIGHT then
        return failure("room art install requires a 10x8 room")
    end
    local same = true
    for index, value in ipairs(tiles) do
        if not self.base.metatiles[value + 1] then return failure("room art install names an undecoded metatile") end
        same = same and current[index] == value
    end
    if same then return { ok = true, changed = false, art = self.view } end
    local room = {}
    for index, value in ipairs(tiles) do room[index] = value end
    self:_replace_room(MapHeader.room_index(self.base, room_x, room_z), room)
    return { ok = true, changed = true, art = self.view }
end

return RoomArtRuntime
