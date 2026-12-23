local Metasprite = require("love.assets.metasprite")
local Tile2bpp = require("love.assets.tile_2bpp")

local Projectile = {}

Projectile.TABLE_FILE_OFFSET = 0x24479
Projectile.TABLE_CPU_ADDRESS = 0x4479
Projectile.RECORD_BYTES = 0x10
Projectile.RECORD_COUNT = 40
Projectile.GRAPHICS_POINTER_BASE_BANK = 8
Projectile.GRAPHICS_TILE_BYTES = Tile2bpp.TILE_BYTES
Projectile.GRAPHICS_TILE_WIDTH = 2
Projectile.TILE_ORDER_BANK = 9
Projectile.PATTERN_RECORD_BYTES = 4
Projectile.PATTERN_MAX_RECORDS = 16

local function failure(message)
    return nil, message
end

local function read_u16(data, offset)
    local low, high = data:byte(offset + 1, offset + 2)
    if not high then
        return nil
    end
    return low + high * 0x100
end

local function banked_location(bank, cpu_address, rom_size, byte_count, label)
    if cpu_address < 0x4000 or cpu_address >= 0x8000 then
        return failure(string.format("%s pointer $%04x is outside the bank window", label, cpu_address))
    end
    local offset = bank * 0x4000 + cpu_address - 0x4000
    if offset < 0 or offset + byte_count > rom_size then
        return failure(string.format("ROM has %d bytes; %s is out of bounds", rom_size, label))
    end
    return { bank = bank, cpu_address = cpu_address, rom_offset = offset }
end

local function graphics_location(packed_pointer)
    local bank = Projectile.GRAPHICS_POINTER_BASE_BANK + math.floor(packed_pointer / 0x4000)
    local cpu_address = 0x4000 + packed_pointer % 0x4000
    if bank < Projectile.GRAPHICS_POINTER_BASE_BANK or bank > 0x0F then
        return failure(string.format("packed projectile graphics pointer $%04x selects bank $%02x",
            packed_pointer, bank))
    end
    return { bank = bank, cpu_address = cpu_address,
        rom_offset = bank * 0x4000 + cpu_address - 0x4000 }
end

local function signed_byte(value)
    return value >= 0x80 and value - 0x100 or value
end

local function decode_pattern(rom, cpu_address)
    local location, location_error = banked_location(Projectile.TILE_ORDER_BANK, cpu_address, #rom,
        Projectile.PATTERN_RECORD_BYTES, "projectile pattern")
    if not location then
        return failure(location_error)
    end
    local records = {}
    local bytes = {}
    for record_index = 0, Projectile.PATTERN_MAX_RECORDS - 1 do
        local offset = location.rom_offset + record_index * Projectile.PATTERN_RECORD_BYTES
        local first = rom:byte(offset + 1)
        if not first then
            return failure(string.format("projectile pattern at $%04x is truncated before its terminator",
                cpu_address))
        end
        if first == 0 then
            bytes[#bytes + 1] = string.char(0)
            return { bank = Projectile.TILE_ORDER_BANK, cpu_address = cpu_address,
                rom_offset = location.rom_offset, bytes = table.concat(bytes), records = records }
        end
        local direction, x, y, unknown = rom:byte(offset + 1, offset + 4)
        if not unknown then
            return failure(string.format("projectile pattern at $%04x has a truncated record",
                cpu_address))
        end
        bytes[#bytes + 1] = string.char(direction, x, y)
        records[#records + 1] = {
            direction = direction,
            vector = { x = signed_byte(x), y = signed_byte(y) },
            unknown = unknown,
        }
        if unknown == 0 then
            bytes[#bytes + 1] = string.char(0)
            return { bank = Projectile.TILE_ORDER_BANK, cpu_address = cpu_address,
                rom_offset = location.rom_offset, bytes = table.concat(bytes), records = records }
        end
        bytes[#bytes + 1] = string.char(unknown)
    end
    return failure(string.format("projectile pattern at $%04x exceeds %d records without a terminator",
        cpu_address, Projectile.PATTERN_MAX_RECORDS))
end

function Projectile.decode_definition(rom, projectile_type)
    if type(rom) ~= "string" or type(projectile_type) ~= "number"
        or projectile_type ~= math.floor(projectile_type) or projectile_type < 0
        or projectile_type >= Projectile.RECORD_COUNT then
        return failure(string.format("projectile type $%02x is outside the 40-entry FFA table",
            projectile_type or -1))
    end
    local record_offset = Projectile.TABLE_FILE_OFFSET + projectile_type * Projectile.RECORD_BYTES
    local record = rom:sub(record_offset + 1, record_offset + Projectile.RECORD_BYTES)
    if #record ~= Projectile.RECORD_BYTES then
        return failure(string.format("ROM has %d bytes; projectile row needs bytes $%x..$%x",
            #rom, record_offset, record_offset + Projectile.RECORD_BYTES - 1))
    end
    local graphics_pointer = read_u16(record, 8)
    local tile_order_pointer = read_u16(record, 10)
    local pattern_pointer = read_u16(record, 14)
    local graphics, graphics_error = graphics_location(graphics_pointer)
    if not graphics then
        return failure(graphics_error)
    end
    local tile_count = record:byte(8) * Projectile.GRAPHICS_TILE_WIDTH
    local graphics_byte_count = tile_count * Projectile.GRAPHICS_TILE_BYTES
    if graphics.rom_offset + graphics_byte_count > #rom then
        return failure(string.format("ROM has %d bytes; projectile graphics need bytes $%x..$%x",
            #rom, graphics.rom_offset, graphics.rom_offset + graphics_byte_count - 1))
    end
    local tile_order, tile_order_error = banked_location(Projectile.TILE_ORDER_BANK,
        tile_order_pointer, #rom, tile_count, "projectile tile order")
    if not tile_order then
        return failure(tile_order_error)
    end
    local pattern, pattern_error = decode_pattern(rom, pattern_pointer)
    if not pattern then
        return failure(pattern_error)
    end
    return {
        ok = true,
        projectile_type = projectile_type,
        source = { bank = 9, cpu_address = Projectile.TABLE_CPU_ADDRESS
            + projectile_type * Projectile.RECORD_BYTES, rom_offset = record_offset },
        record_bytes = record,
        collision_flags = record:byte(1),
        speed = record:byte(2),
        size_pixels = record:byte(3),
        element = record:byte(4),
        power = record:byte(5),
        status_effect = record:byte(6),
        graphics_tile_index = record:byte(7),
        graphics = {
            bank = graphics.bank,
            cpu_address = graphics.cpu_address,
            rom_offset = graphics.rom_offset,
            tile_count = tile_count,
            bytes = rom:sub(graphics.rom_offset + 1, graphics.rom_offset + graphics_byte_count),
        },
        tile_order = {
            bank = tile_order.bank,
            cpu_address = tile_order.cpu_address,
            rom_offset = tile_order.rom_offset,
            entries = rom:sub(tile_order.rom_offset + 1, tile_order.rom_offset + tile_count),
        },
        metatile_pointer = { bank = 9, cpu_address = read_u16(record, 12) },
        pattern = pattern,
    }
end

local function tile_order_byte(rom)
    local base = Projectile.TILE_ORDER_BANK * 0x4000 - 0x4000
    return function(address) return rom:byte(base + address + 1) end
end

-- projectileLoadTiles 09:41E9: the row's tiles, added to `tiles` under their VRAM numbers.
function Projectile.load_tiles(rom, tiles, projectile_type)
    local definition, definition_error = Projectile.decode_definition(rom, projectile_type)
    if not definition then return failure(definition_error) end
    local graphics = (definition.graphics.bank - Projectile.GRAPHICS_POINTER_BASE_BANK) * 0x4000
        + definition.graphics.cpu_address - 0x4000
    return Metasprite.load_tiles(rom, tiles, definition.graphics_tile_index, definition.graphics.tile_count,
        graphics, definition.tile_order.cpu_address, tile_order_byte(rom))
end

-- The two frames of four directions a projectile shows. One in a set direction keeps frame 0 of its
-- facing; a free one turns through all eight, one a step (09:4168).
local function decode_poses(rom, definition)
    local tiles, tile_error = Projectile.load_tiles(rom, {}, definition.projectile_type)
    if not tiles then return failure(tile_error) end
    local poses = {}
    for frame = 0, 1 do
        poses[frame] = {}
        for direction_index = 0, 3 do
            poses[frame][direction_index] = Metasprite.pose(tiles, definition.metatile_pointer.cpu_address,
                frame, direction_index, tile_order_byte(rom)) or false
        end
    end
    return poses
end

function Projectile.decode_definitions(rom)
    local definitions = {}
    for projectile_type = 0, Projectile.RECORD_COUNT - 1 do
        local definition, error_message = Projectile.decode_definition(rom, projectile_type)
        if not definition then
            return failure(string.format("projectile type $%02x: %s", projectile_type, error_message))
        end
        local poses, pose_error = decode_poses(rom, definition)
        if not poses then return failure(pose_error) end
        definition.poses = poses
        definitions[projectile_type] = definition
    end
    return { definitions = definitions }
end

function Projectile.decode_tile(definition, source_tile)
    if type(definition) ~= "table" or not definition.graphics or type(source_tile) ~= "number"
        or source_tile ~= math.floor(source_tile) or source_tile < 0
        or source_tile >= definition.graphics.tile_count then
        return failure("projectile source tile is outside its bounded graphics block")
    end
    local offset = source_tile * Projectile.GRAPHICS_TILE_BYTES
    local bytes = definition.graphics.bytes
    if offset + Projectile.GRAPHICS_TILE_BYTES > #bytes then
        return failure("projectile source tile extends past its bounded graphics block")
    end
    local pixels = assert(Tile2bpp.decode(bytes, offset))
    return { pixels = pixels, source_tile = source_tile }
end

return Projectile
