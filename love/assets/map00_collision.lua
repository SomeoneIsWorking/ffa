local Collision = {}

Collision.MAP_HEADER_BANK = 0x08
Collision.MAP_HEADER_OFFSET = Collision.MAP_HEADER_BANK * 0x4000
Collision.MAP_HEADER_BYTES = 0x0B
Collision.METATILE_BYTES = 6
Collision.ROOM_WIDTH = 16
Collision.ROOM_HEIGHT = 16
Collision.ROOM_COUNT = Collision.ROOM_WIDTH * Collision.ROOM_HEIGHT
Collision.ROOM_METATILE_WIDTH = 10
Collision.ROOM_METATILE_HEIGHT = 8
Collision.ROOM_TILE_COUNT = Collision.ROOM_METATILE_WIDTH * Collision.ROOM_METATILE_HEIGHT

local function failure(message)
    return nil, message
end

local function u16(rom, offset)
    local low, high = rom:byte(offset + 1, offset + 2)
    if not high then return nil end
    return low + high * 0x100
end

local function bank_offset(bank, address)
    return bank * 0x4000 + address - 0x4000
end

local function valid_pointer(address)
    return type(address) == "number" and address >= 0x4000 and address < 0x8000
end

local function decode_room(rom, bank, address, repeat_count, metatile_count)
    if not valid_pointer(address) then
        return failure(string.format("map $00 room tile pointer $%04x is outside its bank", address or -1))
    end
    local cursor = bank_offset(bank, address)
    local bank_end = (bank + 1) * 0x4000
    local tiles = {}
    while #tiles < Collision.ROOM_TILE_COUNT do
        if cursor >= bank_end or cursor >= #rom then
            return failure(string.format("map $00 room tile stream runs past bank $%02x", bank))
        end
        local value = rom:byte(cursor + 1)
        cursor = cursor + 1
        local count = value >= 0x80 and repeat_count or 1
        value = value % 0x80
        if value >= metatile_count then
            return failure(string.format("map $00 room names metatile $%02x outside its table", value))
        end
        for _ = 1, count do
            if #tiles == Collision.ROOM_TILE_COUNT then break end
            tiles[#tiles + 1] = value
        end
    end
    return { ok = true, tiles = tiles }
end

function Collision.decode(rom)
    if type(rom) ~= "string" or #rom < Collision.MAP_HEADER_OFFSET + Collision.MAP_HEADER_BYTES then
        return failure(string.format("ROM has %d bytes; map $00 header is incomplete",
            type(rom) == "string" and #rom or 0))
    end
    local header = Collision.MAP_HEADER_OFFSET
    local metatile_address = u16(rom, header + 3)
    local metatile_count = rom:byte(header + 6)
    local room_bank = rom:byte(header + 7)
    local room_address = u16(rom, header + 7)
    if not valid_pointer(metatile_address) or not metatile_count or metatile_count == 0 then
        return failure("map $00 metatile header is malformed")
    end
    local metatile_offset = bank_offset(Collision.MAP_HEADER_BANK, metatile_address)
    local metatile_end = metatile_offset + metatile_count * Collision.METATILE_BYTES
    if metatile_offset < 0 or metatile_end > #rom then
        return failure("map $00 metatile table exceeds the ROM")
    end
    local attributes = {}
    for index = 0, metatile_count - 1 do
        local offset = metatile_offset + index * Collision.METATILE_BYTES + 4
        attributes[#attributes + 1] = rom:byte(offset + 1) + rom:byte(offset + 2) * 0x100
    end
    if not room_bank or room_bank == 0 or not valid_pointer(room_address) then
        return failure("map $00 room header is malformed")
    end
    local room_offset = bank_offset(room_bank, room_address)
    local room_table_end = room_offset + 4 + Collision.ROOM_COUNT * 4
    if room_offset < 0 or room_table_end > #rom then
        return failure("map $00 room table exceeds the ROM")
    end
    if rom:byte(room_offset + 1) ~= 0 or rom:byte(room_offset + 2) < 2
        or rom:byte(room_offset + 3) ~= Collision.ROOM_HEIGHT
        or rom:byte(room_offset + 4) ~= Collision.ROOM_WIDTH then
        return failure("map $00 room encoding is not the expected 16x16 RLE grid")
    end
    local repeat_count = rom:byte(room_offset + 2)
    local rooms = {}
    for room_index = 0, Collision.ROOM_COUNT - 1 do
        local entry = room_offset + 4 + room_index * 4
        local tile_address = u16(rom, entry + 2)
        local grid, grid_error = decode_room(rom, room_bank, tile_address, repeat_count, metatile_count)
        if not grid then
            return failure(string.format("map $00 room %d,%d: %s", room_index % 16,
                math.floor(room_index / 16), grid_error))
        end
        rooms[#rooms + 1] = grid.tiles
    end
    return { ok = true, metatile_attributes = attributes, rooms = rooms,
        metatile_source = { bank = Collision.MAP_HEADER_BANK, cpu_address = metatile_address,
            rom_offset = metatile_offset },
        room_source = { bank = room_bank, cpu_address = room_address, rom_offset = room_offset } }
end

return Collision
