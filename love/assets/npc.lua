local Npc = {}

Npc.NPC_TABLE_FILE_OFFSET = 0xDF5A
Npc.NPC_DATA_RECORD_BYTES = 0x18
Npc.NPC_DATA_RECORD_COUNT = 191
Npc.CHEST_SCRIPT_INDEX_OFFSET = 0x16
Npc.NPC_STATS_TABLE_FILE_OFFSET = 0xD9FE
Npc.NPC_STATS_RECORD_BYTES = 0x0E
Npc.NPC_STATS_RECORD_COUNT = 98
Npc.BEHAVIOR_TABLE_FILE_OFFSET = 0xD63E
Npc.BEHAVIOR_TABLE_ROW_COUNT = 30
Npc.BEHAVIOR_TABLE_ROW_SIZE = 0x20
Npc.GRAPHICS_TILE_BYTES = 16
Npc.GRAPHICS_POINTER_BASE_BANK = 8
Npc.TILE_ORDER_BANK = 3
Npc.TILE_ORDER_CPU_ADDRESS = 0x7B5A
Npc.METASPRITE_BANK = 3
Npc.METASPRITE_CPU_ADDRESS = 0x7B96
Npc.METASPRITE_ENTRY_BYTES = 3
Npc.METASPRITE_ENTRY_COUNT = 12
Npc.TARGET_ACTOR_ID = 0x11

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

local function metasprite_location(cpu_address, rom_size, byte_count)
    if cpu_address < 0x4000 then
        if cpu_address + byte_count > rom_size then
            return failure("fixed-ROM NPC metasprite block is out of bounds")
        end
        return { bank = 0, cpu_address = cpu_address, rom_offset = cpu_address }
    end
    return banked_location(Npc.METASPRITE_BANK, cpu_address, rom_size, byte_count,
        "NPC metasprite")
end

local function actor_name(actor_id)
    local names = {
        [0x10] = "NPC_CHIBIDEVIL", [0x11] = "NPC_RABBITE", [0x12] = "NPC_GOBLIN",
        [0x13] = "NPC_MUSHROOM", [0x14] = "NPC_JELLYFISH", [0x15] = "NPC_SWAMPMAN",
        [0x39] = "NPC_GARGOYLE",
    }
    return names[actor_id] or string.format("NPC_%02X", actor_id)
end

local function swap_nibbles(value)
    return (value % 16) * 16 + math.floor(value / 16)
end

function Npc.decode_actor_definition(rom, actor_id)
    if type(rom) ~= "string" or type(actor_id) ~= "number"
        or actor_id ~= math.floor(actor_id) or actor_id < 0 or actor_id >= Npc.NPC_DATA_RECORD_COUNT then
        return failure(string.format("NPC actor ID $%02x is outside the evidenced table", actor_id or -1))
    end
    local table_end = Npc.NPC_TABLE_FILE_OFFSET
        + Npc.NPC_DATA_RECORD_COUNT * Npc.NPC_DATA_RECORD_BYTES
    if table_end > #rom then
        return failure(string.format("ROM has %d bytes; NPC table is out of bounds", #rom))
    end
    local record_offset = Npc.NPC_TABLE_FILE_OFFSET + actor_id * Npc.NPC_DATA_RECORD_BYTES
    local record = rom:sub(record_offset + 1, record_offset + Npc.NPC_DATA_RECORD_BYTES)
    local graphics_pointer = read_u16(record, 4)
    local tile_order_pointer = read_u16(record, 6)
    local metasprite_pointer = read_u16(record, 8)
    if not graphics_pointer or not tile_order_pointer or not metasprite_pointer then
        return failure("NPC_DATA record is truncated")
    end
    local graphics_bank = Npc.GRAPHICS_POINTER_BASE_BANK + math.floor(graphics_pointer / 0x4000)
    local graphics_cpu = 0x4000 + graphics_pointer % 0x4000
    if graphics_bank < Npc.GRAPHICS_POINTER_BASE_BANK or graphics_bank > 0x0F then
        return failure(string.format("packed NPC graphics pointer selects bank $%02x", graphics_bank))
    end
    local graphics_location = {
        bank = graphics_bank,
        cpu_address = graphics_cpu,
        rom_offset = graphics_bank * 0x4000 + graphics_cpu - 0x4000,
    }
    local tile_units = record:byte(4)
    local tile_load_count = tile_units * 2
    local tile_order_location, tile_order_error = banked_location(Npc.TILE_ORDER_BANK,
        tile_order_pointer, #rom, tile_load_count, "NPC tile order")
    if not tile_order_location then
        return nil, tile_order_error
    end
    local tile_order_entries = rom:sub(tile_order_location.rom_offset + 1,
        tile_order_location.rom_offset + tile_load_count)
    local source_tile_count = 0
    for index = 1, #tile_order_entries do
        source_tile_count = math.max(source_tile_count, tile_order_entries:byte(index) + 1)
    end
    local graphics_byte_count = source_tile_count * Npc.GRAPHICS_TILE_BYTES
    if graphics_location.rom_offset + graphics_byte_count > #rom then
        return failure(string.format("NPC $%02x graphics block is out of bounds", actor_id))
    end
    local metasprite_location_value, metasprite_error = metasprite_location(metasprite_pointer, #rom,
        Npc.METASPRITE_ENTRY_BYTES * Npc.METASPRITE_ENTRY_COUNT)
    if not metasprite_location_value then
        return nil, metasprite_error
    end
    local destination_nibble = swap_nibbles(record:byte(3))
    local vram_address = ((destination_nibble % 0x10 + 0x80) * 0x100)
        + destination_nibble - destination_nibble % 0x10
    local vram_tile_base = (vram_address - 0x8000) / Npc.GRAPHICS_TILE_BYTES
    return {
        actor_id = actor_id,
        actor_name = actor_name(actor_id),
        record_bytes = record,
        collision_byte = record:byte(1),
        stat_table_index = record:byte(2),
        tile_load_units = tile_units,
        tile_load_count = tile_load_count,
        vram_tile_base = vram_tile_base,
        graphics_pointer_packed = graphics_pointer,
        tile_order_pointer = tile_order_pointer,
        metasprite_pointer = metasprite_pointer,
        unknown_bytes = record:sub(11, 16),
        behavior_bytes = record:sub(17, 20),
        script_index = read_u16(record, 20),
        chest_script_index = read_u16(record, 22),
        graphics = {
            bank = graphics_location.bank,
            cpu_address = graphics_location.cpu_address,
            rom_offset = graphics_location.rom_offset,
            tile_count = source_tile_count,
            bytes = rom:sub(graphics_location.rom_offset + 1,
                graphics_location.rom_offset + graphics_byte_count),
        },
        tile_order = {
            bank = tile_order_location.bank,
            cpu_address = tile_order_location.cpu_address,
            rom_offset = tile_order_location.rom_offset,
            entries = tile_order_entries,
        },
        metasprites = {
            bank = metasprite_location_value.bank,
            cpu_address = metasprite_location_value.cpu_address,
            rom_offset = metasprite_location_value.rom_offset,
            bytes = rom:sub(metasprite_location_value.rom_offset + 1,
                metasprite_location_value.rom_offset + Npc.METASPRITE_ENTRY_BYTES
                    * Npc.METASPRITE_ENTRY_COUNT),
        },
    }
end

function Npc.decode_stats(rom, stat_index)
    if type(rom) ~= "string" or type(stat_index) ~= "number"
        or stat_index ~= math.floor(stat_index) or stat_index < 0
        or stat_index >= Npc.NPC_STATS_RECORD_COUNT then
        return failure("NPC stat index is outside the evidenced table")
    end
    local offset = Npc.NPC_STATS_TABLE_FILE_OFFSET + stat_index * Npc.NPC_STATS_RECORD_BYTES
    local record = rom:sub(offset + 1, offset + Npc.NPC_STATS_RECORD_BYTES)
    if #record ~= Npc.NPC_STATS_RECORD_BYTES then
        return failure("NPC stat record is out of bounds")
    end
    return {
        stat_index = stat_index,
        record_bytes = record,
        speed = record:byte(1),
        base_hp = record:byte(2),
        weakness_mask = record:byte(4),
        immunity_mask = record:byte(5),
        touch_damage_elements = record:byte(6),
        touch_damage = record:byte(7),
        physical_defense = record:byte(8),
        magical_defense = record:byte(9),
        projectile_type = record:byte(10),
        touch_status_effect = record:byte(12),
        experience = record:byte(13),
        gold = record:byte(14),
    }
end

function Npc.decode_chest_script_indices(rom)
    local table_end = Npc.NPC_TABLE_FILE_OFFSET
        + Npc.NPC_DATA_RECORD_COUNT * Npc.NPC_DATA_RECORD_BYTES
    if type(rom) ~= "string" or table_end > #rom then
        return failure("NPC table is out of bounds while collecting death-chest scripts")
    end
    local by_script, indices = {}, {}
    for actor_id = 0, Npc.NPC_DATA_RECORD_COUNT - 1 do
        local offset = Npc.NPC_TABLE_FILE_OFFSET + actor_id * Npc.NPC_DATA_RECORD_BYTES
        local script_index = read_u16(rom, offset + Npc.CHEST_SCRIPT_INDEX_OFFSET)
        if not script_index then return failure("NPC death-chest script field is truncated") end
        if script_index ~= 0 then
            if not by_script[script_index] then
                by_script[script_index] = {}
                indices[#indices + 1] = script_index
            end
            by_script[script_index][#by_script[script_index] + 1] = actor_id
        end
    end
    table.sort(indices)
    return { ok = true, script_indices = indices, actor_ids_by_script = by_script,
        source = { bank = 3, cpu_address = 0x5F5A, rom_offset = Npc.NPC_TABLE_FILE_OFFSET } }
end

function Npc.decode_behavior_table(rom)
    local rows = {}
    local byte_count = Npc.BEHAVIOR_TABLE_ROW_COUNT * Npc.BEHAVIOR_TABLE_ROW_SIZE
    if type(rom) ~= "string" or Npc.BEHAVIOR_TABLE_FILE_OFFSET + byte_count > #rom then
        return failure("NPC behavior table is out of bounds")
    end
    for index = 0, Npc.BEHAVIOR_TABLE_ROW_COUNT - 1 do
        local offset = Npc.BEHAVIOR_TABLE_FILE_OFFSET + index * Npc.BEHAVIOR_TABLE_ROW_SIZE
        rows[index] = rom:sub(offset + 1, offset + Npc.BEHAVIOR_TABLE_ROW_SIZE)
    end
    return { rows = rows }
end

function Npc.decode_tile(definition, source_tile)
    if type(definition) ~= "table" or not definition.graphics or type(source_tile) ~= "number"
        or source_tile ~= math.floor(source_tile) or source_tile < 0
        or source_tile >= definition.graphics.tile_count then
        return failure("NPC source tile is outside its bounded graphics block")
    end
    local bytes = definition.graphics.bytes
    local offset = source_tile * Npc.GRAPHICS_TILE_BYTES
    if offset + Npc.GRAPHICS_TILE_BYTES > #bytes then
        return failure("NPC source tile extends past its bounded graphics block")
    end
    local pixels = {}
    for row = 0, 7 do
        local low = bytes:byte(offset + row * 2 + 1)
        local high = bytes:byte(offset + row * 2 + 2)
        for column = 0, 7 do
            local bit = 7 - column
            local high_bit = math.floor(high / (2 ^ bit)) % 2
            local low_bit = math.floor(low / (2 ^ bit)) % 2
            pixels[row * 8 + column + 1] = high_bit * 2 + low_bit
        end
    end
    return { pixels = pixels, source_tile = source_tile }
end

function Npc.decode_pose(definition, direction, animation)
    animation = animation or 0
    if type(definition) ~= "table" or not definition.metasprites or type(direction) ~= "number"
        or direction ~= math.floor(direction) or direction < 0 or direction >= 4
        or type(animation) ~= "number" or animation ~= math.floor(animation)
        or animation < 0 or animation >= 3 then
        return failure("NPC pose direction/animation is outside its bounded table")
    end
    local entry = animation * 4 + direction
    local offset = entry * Npc.METASPRITE_ENTRY_BYTES
    local bytes = definition.metasprites.bytes
    local attr = bytes:byte(offset + 1)
    local left_destination = bytes:byte(offset + 2)
    local right_destination = bytes:byte(offset + 3)
    local destinations = { left_destination, right_destination }
    local tiles = {}
    local source_tiles = {}
    for _, destination in ipairs(destinations) do
        local source_index = destination - definition.vram_tile_base
        if source_index < 0 or source_index >= #definition.tile_order.entries then
            return failure(string.format("NPC pose entry %d addresses an unloaded tile", entry))
        end
        source_index = math.floor(source_index)
        local source_tile = definition.tile_order.entries:byte(source_index + 1)
        local tile, tile_error = Npc.decode_tile(definition, source_tile)
        if not tile then
            return nil, tile_error
        end
        source_tiles[#source_tiles + 1] = source_tile
        tiles[#tiles + 1] = tile.pixels
    end
    return {
        entry = entry,
        direction = direction,
        animation = animation,
        attr = attr,
        destination_tiles = destinations,
        source_tiles = source_tiles,
        tiles = tiles,
    }
end

return Npc
