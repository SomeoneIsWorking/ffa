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

local function failure(message)
    return nil, message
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

-- loadRoomMetaTilesTemplated with A = 0, as loadMap calls it.
local function decode_templated(rom, header, template, entry, name)
    local tiles = {}
    for index, value in ipairs(template) do tiles[index] = value end
    local doors, doors_error = MapHeader.door_bytes(rom, header, entry)
    if not doors then return failure(doors_error) end
    local offset = entry.tiles.rom_offset + DOOR_COUNT
    -- The 24 door-tile bytes follow the template pointer.
    local door_tiles = header.room_table.rom_offset + MapHeader.ROOM_TABLE_HEADER_BYTES + 2
    for door = DOOR_COUNT, 1, -1 do
        local value = doors[DOOR_COUNT - door + 1]
        if value < NO_DOOR_BIT then
            local pair = door_tiles + ((value % 4) * DOOR_COUNT + DOOR_COUNT - door) * 2
            local first, second = rom:byte(pair + 1, pair + 2)
            local cells = Collision.DOOR_CELLS[door]
            tiles[cells[1] + 1], tiles[cells[2] + 1] = second, first
        end
    end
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
        tiles[y * Collision.ROOM_METATILE_WIDTH + x + 1] = metatile
    end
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

-- The 10x8 metatile grid of one room.
function Collision.room_tiles(rom, header, room_x, room_y, template)
    local entry, entry_error = MapHeader.room_entry(rom, header, room_x, room_y)
    if not entry then return failure(entry_error) end
    local name = string.format("%s room (%d,%d)", header.name, room_x, room_y)
    if header.encoding == MapHeader.ENCODING_RLE then
        return decode_rle(rom, header, entry.tiles.rom_offset, name)
    end
    if not template then
        local template_error
        template, template_error = template_tiles(rom, header)
        if not template then return failure(template_error) end
    end
    return decode_templated(rom, header, template, entry, name)
end

function Collision.decode(rom, map)
    local header, header_error = MapHeader.decode(rom, map)
    if not header then return failure(header_error) end
    local attributes = {}
    for index = 0, header.metatiles.count - 1 do
        local offset = header.metatiles.rom_offset + index * MapHeader.METATILE_BYTES + 4
        attributes[#attributes + 1] = rom:byte(offset + 1) + rom:byte(offset + 2) * 0x100
    end
    local template
    if header.encoding == MapHeader.ENCODING_TEMPLATED then
        local template_error
        template, template_error = template_tiles(rom, header)
        if not template then return failure(template_error) end
    end
    local rooms = {}
    for room_y = 0, header.height - 1 do
        for room_x = 0, header.width - 1 do
            local tiles, tiles_error = Collision.room_tiles(rom, header, room_x, room_y, template)
            if not tiles then return failure(tiles_error) end
            rooms[MapHeader.room_index(header, room_x, room_y)] = tiles
        end
    end
    return { ok = true, map = map, header = header, width = header.width, height = header.height,
        metatile_attributes = attributes, rooms = rooms, metatile_source = header.metatiles,
        room_source = header.room_table }
end

return Collision
