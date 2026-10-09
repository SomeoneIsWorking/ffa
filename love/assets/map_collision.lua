-- One guest map's metatile attributes and every room's 10x8 metatile grid, decoded the way loadMap
-- 00:26DC fills wRoomTiles: loadRoomMetaTilesRLE 00:242B for an RLE map, and for a templated map
-- loadRoomMetaTilesTemplated 00:255D (the map's RLE template, its door metatiles, then the room's own
-- tile overrides). The encoding byte of the map's room table picks the rule, not the map number.
local MapHeader = require("love.assets.map_header")

local Collision = {}

Collision.ROOM_METATILE_WIDTH = 10
Collision.ROOM_METATILE_HEIGHT = 8
Collision.ROOM_TILE_COUNT = Collision.ROOM_METATILE_WIDTH * Collision.ROOM_METATILE_HEIGHT
-- doorMetatileLocation 00:221D: the two wRoomTiles cells of the south, north, west and east doors.
Collision.DOOR_CELLS = {
    { 75, 74 }, -- south: (5,7), (4,7)
    { 5, 4 }, -- north: (5,0), (4,0)
    { 40, 30 }, -- west: (0,4), (0,3)
    { 49, 39 }, -- east: (9,4), (9,3)
}
-- Door bytes are stored east, west, north, south; bit 7 means the door draws no metatiles.
local DOOR_COUNT, NO_DOOR_BIT, OVERRIDE_END = MapHeader.DOOR_COUNT, 0x80, 0xFF
local PICTURE_COUNT = 4

local function failure(message)
    return nil, message
end

-- The two wRoomTiles cells of a door by getDoorLocationPointers' bit number (0 east, 1 west, 2 north, 3 south).
function Collision.door_cells(bit)
    return Collision.DOOR_CELLS[DOOR_COUNT - bit]
end

-- loadRoomMetaTilesRLE: a byte with bit 7 repeats its low seven bits wMapTileRLECount times.
local function decode_rle(rom, header, offset, name)
    local bank_end = (header.room_table.bank + 1) * 0x4000
    local tiles = {}
    while #tiles < Collision.ROOM_TILE_COUNT do
        if offset >= bank_end or offset >= #rom then
            return failure(string.format("%s tile stream runs past bank $%02x", name, header.room_table.bank))
        end
        local value = rom:byte(offset + 1)
        offset = offset + 1
        local count = value >= 0x80 and header.rle_count or 1
        value = value % 0x80
        if value >= header.metatiles.count then
            return failure(string.format("%s names metatile $%02x outside its table", name, value))
        end
        for _ = 1, count do
            if #tiles == Collision.ROOM_TILE_COUNT then break end
            tiles[#tiles + 1] = value
        end
    end
    return tiles
end

-- The 24 door-tile bytes after the template pointer: pair (picture * 4 + bit) is what drawDoorMetaTiles
-- 00:2281 writes, the first byte to the door's second cell. `pictures[picture + 1][bit + 1]` = { first, second }.
local function door_pictures(rom, header)
    local base = header.room_table.rom_offset + MapHeader.ROOM_TABLE_HEADER_BYTES + 2
    local pictures = {}
    for picture = 0, PICTURE_COUNT - 1 do
        pictures[picture + 1] = {}
        for bit = 0, DOOR_COUNT - 1 do
            local offset = base + (picture * DOOR_COUNT + bit) * 2
            local first, second = rom:byte(offset + 1, offset + 2)
            if second == nil then return failure(header.name .. " door tiles run past the ROM") end
            pictures[picture + 1][bit + 1] = { first, second }
        end
    end
    return pictures
end

-- A templated room's own bytes: its four door bytes and its (metatile, YX) overrides up to $ff.
local function templated_layout(rom, header, entry, name)
    local doors, doors_error = MapHeader.door_bytes(rom, header, entry)
    if not doors then return failure(doors_error) end
    local overrides, offset = {}, entry.tiles.rom_offset + DOOR_COUNT
    while true do
        local metatile = rom:byte(offset + 1)
        if metatile == nil then return failure(name .. " tile overrides run past the ROM") end
        if metatile == OVERRIDE_END then break end
        local position = rom:byte(offset + 2)
        if position == nil then return failure(name .. " tile override has no position") end
        offset = offset + 2
        local x, y = position % 16, math.floor(position / 16)
        if x >= Collision.ROOM_METATILE_WIDTH or y >= Collision.ROOM_METATILE_HEIGHT then
            return failure(string.format("%s overrides tile (%d,%d) outside the room", name, x, y))
        end
        overrides[#overrides + 1] = { index = y * Collision.ROOM_METATILE_WIDTH + x, metatile = metatile }
    end
    return { doors = doors, overrides = overrides }
end

-- loadRoomMetaTilesTemplated 00:255D: the template, each door's picture unless its byte has bit 7 or
-- `entered` (a direction bit, 0 for loadMap's A = 0) names it, then the room's overrides.
function Collision.templated_tiles(template, pictures, layout, entered)
    local tiles = {}
    for index, value in ipairs(template) do tiles[index] = value end
    for bit = 0, DOOR_COUNT - 1 do
        local value, mask = layout.doors[bit + 1], 2 ^ bit
        if value < NO_DOOR_BIT and math.floor((entered or 0) / mask) % 2 == 0 then
            local pair, cells = pictures[value % PICTURE_COUNT + 1][bit + 1], Collision.door_cells(bit)
            tiles[cells[1] + 1], tiles[cells[2] + 1] = pair[2], pair[1]
        end
    end
    for _, override in ipairs(layout.overrides) do tiles[override.index + 1] = override.metatile end
    return tiles
end

local function checked(tiles, header, name)
    for index, value in ipairs(tiles) do
        if value >= header.metatiles.count then
            return failure(string.format("%s cell %d names metatile $%02x outside its table", name, index - 1, value))
        end
    end
    return tiles
end

-- The map's template room, decoded once: its pointer is the table's first word after the header.
local function template_tiles(rom, header)
    local pointer_offset = header.room_table.rom_offset + MapHeader.ROOM_TABLE_HEADER_BYTES
    local low, high = rom:byte(pointer_offset + 1, pointer_offset + 2)
    local address = low + high * 0x100
    if address < 0x4000 or address >= 0x8000 then
        return failure(header.name .. " template pointer is outside its bank")
    end
    return decode_rle(rom, header, MapHeader.bank_offset(header.room_table.bank, address),
        header.name .. " template")
end

-- What a templated map shares between its rooms: the template grid and the door pictures.
local function templated_shared(rom, header)
    local template, template_error = template_tiles(rom, header)
    if not template then return failure(template_error) end
    local pictures, pictures_error = door_pictures(rom, header)
    if not pictures then return failure(pictures_error) end
    return { template = template, pictures = pictures }
end

local function room_source(rom, header, room_x, room_y, shared)
    local entry, entry_error = MapHeader.room_entry(rom, header, room_x, room_y)
    if not entry then return failure(entry_error) end
    local name = string.format("%s room (%d,%d)", header.name, room_x, room_y)
    if header.encoding == MapHeader.ENCODING_RLE then
        local tiles, tiles_error = decode_rle(rom, header, entry.tiles.rom_offset, name)
        if not tiles then return failure(tiles_error) end
        return { tiles = tiles }
    end
    local layout, layout_error = templated_layout(rom, header, entry, name)
    if not layout then return failure(layout_error) end
    local tiles, tiles_error = checked(Collision.templated_tiles(shared.template, shared.pictures, layout, 0),
        header, name)
    if not tiles then return failure(tiles_error) end
    return { tiles = tiles, layout = layout }
end

-- The 10x8 metatile grid of one room as loadMap draws it.
function Collision.room_tiles(rom, header, room_x, room_y)
    local shared
    if header.encoding ~= MapHeader.ENCODING_RLE then
        local shared_error
        shared, shared_error = templated_shared(rom, header)
        if not shared then return failure(shared_error) end
    end
    local source, source_error = room_source(rom, header, room_x, room_y, shared)
    if not source then return failure(source_error) end
    return source.tiles
end

-- A templated map also keeps its template, door pictures and each room's layout so a room can be
-- redrawn for the door the player entered through.
function Collision.decode(rom, map)
    local header, header_error = MapHeader.decode(rom, map)
    if not header then return failure(header_error) end
    local attributes = {}
    for index = 0, header.metatiles.count - 1 do
        local offset = header.metatiles.rom_offset + index * MapHeader.METATILE_BYTES + 4
        attributes[#attributes + 1] = rom:byte(offset + 1) + rom:byte(offset + 2) * 0x100
    end
    local shared
    if header.encoding == MapHeader.ENCODING_TEMPLATED then
        local shared_error
        shared, shared_error = templated_shared(rom, header)
        if not shared then return failure(shared_error) end
    end
    local rooms, layouts = {}, {}
    for room_y = 0, header.height - 1 do
        for room_x = 0, header.width - 1 do
            local source, source_error = room_source(rom, header, room_x, room_y, shared)
            if not source then return failure(source_error) end
            local index = MapHeader.room_index(header, room_x, room_y)
            rooms[index], layouts[index] = source.tiles, source.layout
        end
    end
    return { ok = true, map = map, header = header, width = header.width, height = header.height,
        metatile_attributes = attributes, rooms = rooms, metatile_source = header.metatiles,
        room_source = header.room_table, template = shared and shared.template,
        door_pictures = shared and shared.pictures, layouts = layouts }
end

-- A decoded room as loadMap draws it after entering through `entered`; nil for an RLE map's room.
function Collision.install_tiles(collision, room_x, room_y, entered)
    local layout = collision.layouts[MapHeader.room_index(collision.header, room_x, room_y)]
    if layout == nil then return nil end
    return Collision.templated_tiles(collision.template, collision.door_pictures, layout, entered)
end

-- The metatile pair a door's picture draws, { first, second } as drawDoorMetaTiles reads them.
function Collision.door_picture(collision, bit, picture)
    return collision.door_pictures[picture % PICTURE_COUNT + 1][bit + 1]
end

return Collision
