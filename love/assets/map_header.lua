-- One guest map's header and room table, as loadMap 00:26DC reads them: the 11-byte MAP_HEADER at
-- mapHeader_00 + map * $0b (bank $08) names the tileset graphics, the metatile table and its count,
-- and the room table; the room table opens with encoding, RLE run, height and width. Every per-map
-- owner (collision, art, room scripts, title art) indexes rooms through `room_entry`, the one port of
-- getRoomPointerRLERoom 00:25F6 / getRoomPointerTemplatedRoom 00:25D1.
local MapHeader = {}

MapHeader.BANK = 0x08
MapHeader.ADDRESS = 0x4000
MapHeader.BYTES = 0x0B
MapHeader.MAP_COUNT = 0x10
MapHeader.METATILE_BYTES = 6
MapHeader.ROOM_TABLE_HEADER_BYTES = 4
MapHeader.ROOM_ENTRY_BYTES = 4
MapHeader.ENCODING_RLE = 0x00
MapHeader.ENCODING_TEMPLATED = 0x01
-- A templated table stores the template pointer and 24 door-tile bytes before its room entries;
-- getRoomPointerTemplatedRoom adds $1a to skip them.
MapHeader.TEMPLATE_BYTES = 0x1A
MapHeader.DOOR_TILE_BYTES = 24
local BANK_BYTES = 0x4000
-- MAP_HEADER asserts its graphics live in bank $0b or $0c and stores gfx - $4000 * (BANK(gfx) - $0b).
local GRAPHICS_BANK_BELOW_4000, GRAPHICS_BANK_AT_4000 = 0x0C, 0x0B

local function failure(message)
    return nil, message
end

local function u16(rom, offset)
    local low, high = rom:byte(offset + 1, offset + 2)
    if not high then return nil end
    return low + high * 0x100
end

local function valid_pointer(address)
    return type(address) == "number" and address >= 0x4000 and address < 0x8000
end

function MapHeader.bank_offset(bank, address)
    return bank * BANK_BYTES + address - 0x4000
end

local function source(bank, address)
    return { bank = bank, cpu_address = address, rom_offset = MapHeader.bank_offset(bank, address) }
end

function MapHeader.decode(rom, map)
    if type(map) ~= "number" or map ~= math.floor(map) or map < 0 or map >= MapHeader.MAP_COUNT then
        return failure(string.format("guest map %s is not one of the $%02x maps", tostring(map), MapHeader.MAP_COUNT))
    end
    local name = string.format("map $%02x", map)
    local header = MapHeader.bank_offset(MapHeader.BANK, MapHeader.ADDRESS + map * MapHeader.BYTES)
    if type(rom) ~= "string" or #rom < header + MapHeader.BYTES then
        return failure(name .. " header is outside the ROM")
    end
    local graphics_word = u16(rom, header)
    local metatile_address = u16(rom, header + 3)
    local metatile_count = rom:byte(header + 6)
    local table_bank = rom:byte(header + 7)
    local table_address = u16(rom, header + 7)
    local graphics = graphics_word < 0x4000
        and source(GRAPHICS_BANK_BELOW_4000, graphics_word + 0x4000) or source(GRAPHICS_BANK_AT_4000, graphics_word)
    if not valid_pointer(graphics.cpu_address) or not valid_pointer(metatile_address) or metatile_count == 0
        or table_bank == 0 or not valid_pointer(table_address) then
        return failure(name .. " header is malformed")
    end
    local metatiles = source(MapHeader.BANK, metatile_address)
    metatiles.count = metatile_count
    if metatiles.rom_offset + metatile_count * MapHeader.METATILE_BYTES > (MapHeader.BANK + 1) * BANK_BYTES then
        return failure(name .. " metatile table exceeds bank $08")
    end
    local room_table = source(table_bank, table_address)
    if room_table.rom_offset + MapHeader.ROOM_TABLE_HEADER_BYTES > #rom then
        return failure(name .. " room table is outside the ROM")
    end
    local encoding, rle_count, height, width = rom:byte(room_table.rom_offset + 1, room_table.rom_offset + 4)
    if encoding ~= MapHeader.ENCODING_RLE and encoding ~= MapHeader.ENCODING_TEMPLATED then
        return failure(string.format("%s room encoding $%02x is neither RLE nor templated", name, encoding))
    end
    if rle_count < 2 or rle_count > 0x7F or width == 0 or height == 0 then
        return failure(string.format("%s room table header (run %d, %dx%d rooms) is malformed", name,
            rle_count, width, height))
    end
    local entries = room_table.rom_offset + MapHeader.ROOM_TABLE_HEADER_BYTES
        + (encoding == MapHeader.ENCODING_TEMPLATED and MapHeader.TEMPLATE_BYTES or 0)
    if entries + width * height * MapHeader.ROOM_ENTRY_BYTES > (table_bank + 1) * BANK_BYTES
        or entries + width * height * MapHeader.ROOM_ENTRY_BYTES > #rom then
        return failure(name .. " room entries exceed their bank or the ROM")
    end
    return { map = map, name = name, source = source(MapHeader.BANK, MapHeader.ADDRESS + map * MapHeader.BYTES),
        graphics = graphics, metatiles = metatiles, room_table = room_table, encoding = encoding,
        rle_count = rle_count, width = width, height = height, entries_offset = entries }
end

-- Whether a room coordinate is inside the map's grid.
function MapHeader.contains(header, room_x, room_y)
    return type(room_x) == "number" and type(room_y) == "number" and room_x == math.floor(room_x)
        and room_y == math.floor(room_y) and room_x >= 0 and room_y >= 0
        and room_x < header.width and room_y < header.height
end

-- The room's position in every per-map room list: row-major over wMapWidth, one-based. Any decoded
-- bundle that carries its map's `width` (collision, art, room scripts) indexes through this.
function MapHeader.room_index(header, room_x, room_y)
    return room_y * header.width + room_x + 1
end

-- getRoomPointer*: the room's script-table pointer and tile-data pointer, both in the table's bank.
function MapHeader.room_entry(rom, header, room_x, room_y)
    if not MapHeader.contains(header, room_x, room_y) then
        return failure(string.format("%s has no room (%s,%s) in its %dx%d grid", header.name,
            tostring(room_x), tostring(room_y), header.width, header.height))
    end
    local entry = header.entries_offset + (MapHeader.room_index(header, room_x, room_y) - 1)
        * MapHeader.ROOM_ENTRY_BYTES
    local script_address, tile_address = u16(rom, entry), u16(rom, entry + 2)
    if not valid_pointer(script_address) or not valid_pointer(tile_address) then
        return failure(string.format("%s room (%d,%d) entry points outside bank $%02x", header.name, room_x,
            room_y, header.room_table.bank))
    end
    local bank = header.room_table.bank
    return { entry = source(bank, header.room_table.cpu_address + entry - header.room_table.rom_offset),
        script = source(bank, script_address), tiles = source(bank, tile_address) }
end

-- A templated room's tile data opens with its four door bytes, east, west, north, south
-- (loadRoomMetaTilesTemplated 00:256F reads them; getDoorStatus 00:23D9 indexes them by direction).
MapHeader.DOOR_COUNT = 4

function MapHeader.door_bytes(rom, header, entry)
    if header.encoding ~= MapHeader.ENCODING_TEMPLATED then
        return failure(header.name .. " is not templated, so its rooms have no door bytes")
    end
    local offset = entry.tiles.rom_offset
    local bytes = { rom:byte(offset + 1, offset + MapHeader.DOOR_COUNT) }
    if #bytes ~= MapHeader.DOOR_COUNT then return failure(header.name .. " door bytes are outside the ROM") end
    return bytes
end

return MapHeader
