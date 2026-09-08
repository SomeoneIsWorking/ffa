local ItemTables = require("love.assets.item_tables")

local Equipment = {}
Equipment.TABLE_FILE_OFFSET = ItemTables.EQUIPMENT_TABLE_FILE_OFFSET
Equipment.TABLE_CPU_ADDRESS = ItemTables.EQUIPMENT_TABLE_CPU_ADDRESS
Equipment.RECORD_BYTES = ItemTables.RECORD_BYTES
Equipment.RECORD_COUNT = ItemTables.EQUIPMENT_RECORD_COUNT

function Equipment.decode_tables(rom)
    local tables, error_message = ItemTables.decode_tables(rom)
    if not tables then
        return nil, error_message
    end
    return { equipment = tables.equipment }
end

return Equipment
