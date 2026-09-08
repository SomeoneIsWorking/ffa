local Equipment = {}

Equipment.TABLE_FILE_OFFSET = 0xA1EA
Equipment.TABLE_CPU_ADDRESS = 0x61EA
Equipment.RECORD_BYTES = 0x10
Equipment.RECORD_COUNT = 46

local function failure(message)
    return nil, message
end

local function decode_table(rom)
    local table_end = Equipment.TABLE_FILE_OFFSET + Equipment.RECORD_BYTES * Equipment.RECORD_COUNT
    if type(rom) ~= "string" or table_end > #rom then
        return failure(string.format("ROM has %d bytes; equipment table needs bytes $%x..$%x",
            type(rom) == "string" and #rom or 0, Equipment.TABLE_FILE_OFFSET, table_end - 1))
    end
    local records = {}
    for table_index = 0, Equipment.RECORD_COUNT - 1 do
        local offset = Equipment.TABLE_FILE_OFFSET + table_index * Equipment.RECORD_BYTES
        local record = rom:sub(offset + 1, offset + Equipment.RECORD_BYTES)
        if record:byte(1) ~= table_index then
            return failure(string.format("equipment table record %d has source ID $%02x",
                table_index, record:byte(1)))
        end
        local inventory_id = table_index + 1
        records[inventory_id] = {
            inventory_id = inventory_id,
            table_index = table_index,
            source = {
                bank = 2,
                cpu_address = Equipment.TABLE_CPU_ADDRESS + table_index * Equipment.RECORD_BYTES,
                rom_offset = offset,
            },
            record_bytes = record,
            category_flags = record:byte(11) % 16,
            element_mask = record:byte(12),
            bonus_mask = record:byte(13),
            power = record:byte(14),
        }
    end
    return records
end

function Equipment.decode_tables(rom)
    local records, error_message = decode_table(rom)
    if not records then
        return failure(error_message)
    end
    return { equipment = records }
end

return Equipment
