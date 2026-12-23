local Codes = require("love.assets.ffa_text_codes")

local ItemTables = {}

ItemTables.TABLE_BANK = 0x02
ItemTables.ITEM_TABLE_CPU_ADDRESS = 0x5E5A
ItemTables.ITEM_TABLE_FILE_OFFSET = 0x9E5A
ItemTables.ITEM_RECORD_COUNT = 57
ItemTables.ITEM_FIRST_ID = 9
ItemTables.SPELL_TABLE_CPU_ADDRESS = 0x5DDA
ItemTables.SPELL_TABLE_FILE_OFFSET = 0x9DDA
ItemTables.SPELL_RECORD_COUNT = 8
ItemTables.EQUIPMENT_TABLE_CPU_ADDRESS = 0x61EA
ItemTables.EQUIPMENT_TABLE_FILE_OFFSET = 0xA1EA
ItemTables.EQUIPMENT_RECORD_COUNT = 46
ItemTables.RECORD_BYTES = 0x10
ItemTables.MULTI_USE_FLAG = 0x80
-- Offset 9 bit 6: the item cannot be sold or trashed (sell list 02:54D6, vendorFindAndRemoveSoldItem 02:5268).
ItemTables.UNSELLABLE_FLAG = 0x40
ItemTables.USABLE_FLAG = 0x80
ItemTables.EQUIPMENT_CATEGORY_MASK = 0x0F
ItemTables.DEFAULT_AMOUNT_MASK = 0x70

local function failure(message)
    return nil, message
end

-- Text bytes $A0-$AF are the item icons, in Codes.ICON_NAMES order.
local ICON_TEXT_BASE = 0xA0

-- Offsets 1-8: the name in FFA text; $00 ends it. An icon is dropped, an undecodable byte kept as <xx>.
local function decode_name(record)
    local characters = {}
    for offset = 2, 9 do
        local value = record:byte(offset)
        if value == 0 then break end
        local is_icon = value >= ICON_TEXT_BASE and value < ICON_TEXT_BASE + #Codes.ICON_NAMES
        characters[#characters + 1] = is_icon and "" or Codes.decode_direct(value) or string.format("<%02x>", value)
    end
    return table.concat(characters)
end

-- The icon a name begins with, by its name in Codes.ICON_NAMES.
local function decode_icon(record)
    local value = record:byte(2)
    return Codes.ICON_NAMES[value - ICON_TEXT_BASE + 1]
end

local function decode_table(rom, file_offset, cpu_address, count, label, first_id)
    local table_end = file_offset + ItemTables.RECORD_BYTES * count
    if type(rom) ~= "string" or table_end > #rom then
        return failure(string.format("ROM has %d bytes; %s table needs bytes $%x..$%x",
            type(rom) == "string" and #rom or 0, label, file_offset, table_end - 1))
    end
    local records = {}
    for table_index = 0, count - 1 do
        local offset = file_offset + table_index * ItemTables.RECORD_BYTES
        local record = rom:sub(offset + 1, offset + ItemTables.RECORD_BYTES)
        if record:byte(1) ~= table_index then
            return failure(string.format("%s table record %d has source ID $%02x", label, table_index,
                record:byte(1)))
        end
        local inventory_id = first_id + table_index
        records[inventory_id] = {
            inventory_id = inventory_id,
            table_index = table_index,
            source = { bank = ItemTables.TABLE_BANK, cpu_address = cpu_address
                + table_index * ItemTables.RECORD_BYTES, rom_offset = offset },
            record_bytes = record,
            name = decode_name(record), icon = decode_icon(record),
            unsellable = math.floor(record:byte(10) / ItemTables.UNSELLABLE_FLAG) % 2 == 1,
            mana_cost = record:byte(10) % 32,
            multi_use = math.floor(record:byte(10) / ItemTables.MULTI_USE_FLAG) == 1,
            usable = math.floor(record:byte(11) / ItemTables.USABLE_FLAG) == 1,
            category_flags = record:byte(11) % 16,
            element_mask = record:byte(12),
            bonus_mask = record:byte(13),
            power = record:byte(14),
            price = record:byte(15) + record:byte(16) * 256,
            default_amount = math.floor(record:byte(11) / 16) % 8,
        }
    end
    return records
end

function ItemTables.decode_tables(rom)
    local items, item_error = decode_table(rom, ItemTables.ITEM_TABLE_FILE_OFFSET,
        ItemTables.ITEM_TABLE_CPU_ADDRESS, ItemTables.ITEM_RECORD_COUNT, "item", ItemTables.ITEM_FIRST_ID)
    if not items then
        return failure(item_error)
    end
    local spells, spell_error = decode_table(rom, ItemTables.SPELL_TABLE_FILE_OFFSET,
        ItemTables.SPELL_TABLE_CPU_ADDRESS, ItemTables.SPELL_RECORD_COUNT, "spell", 1)
    if not spells then
        return failure(spell_error)
    end
    local equipment, equipment_error = decode_table(rom, ItemTables.EQUIPMENT_TABLE_FILE_OFFSET,
        ItemTables.EQUIPMENT_TABLE_CPU_ADDRESS, ItemTables.EQUIPMENT_RECORD_COUNT, "equipment", 1)
    if not equipment then
        return failure(equipment_error)
    end
    return { items = items, spells = spells, equipment = equipment }
end

return ItemTables
