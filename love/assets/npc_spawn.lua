local Spawn = {}
Spawn.BANK = 0x03
Spawn.CPU_ADDRESS = 0x7142
Spawn.FILE_OFFSET = Spawn.BANK * 0x4000 + (Spawn.CPU_ADDRESS - 0x4000)
Spawn.ROW_COUNT, Spawn.COLUMNS = 109, 3
Spawn.RANDOM_LOCATION = 0x80

local function failure(message)
    return nil, message
end

local function invalid(message)
    return { ok = false, error = message }
end

local function u16(rom, offset)
    local low, high = rom:byte(offset + 1, offset + 2)
    if not high then return nil end
    return low + high * 0x100
end

function Spawn.decode(rom)
    if type(rom) ~= "string" or Spawn.FILE_OFFSET + Spawn.ROW_COUNT * Spawn.COLUMNS * 2 > (type(rom) == "string" and #rom or 0) then
        return failure(string.format("ROM has %d bytes; NPC spawn pointers are incomplete", type(rom) == "string" and #rom or 0))
    end
    local rows = {}
    for row_index = 0, Spawn.ROW_COUNT - 1 do
        local columns = {}
        for column_index = 0, Spawn.COLUMNS - 1 do
            local pointer_offset = Spawn.FILE_OFFSET + (row_index * Spawn.COLUMNS + column_index) * 2
            local cpu_address = u16(rom, pointer_offset)
            if not cpu_address or cpu_address < 0x4000 or cpu_address >= 0x8000 then
                return failure(string.format("NPC spawn row %d column %d pointer is outside bank $03", row_index, column_index))
            end
            local header = Spawn.BANK * 0x4000 + cpu_address - 0x4000
            local min_count, max_count = rom:byte(header + 1), rom:byte(header + 2)
            if not max_count or min_count > max_count then
                return failure(string.format("NPC spawn row %d column %d count range is invalid", row_index, column_index))
            end
            local choices, locations, random_location = {}, {}, false
            for choice = 0, 3 do choices[#choices + 1] = rom:byte(header + 3 + choice) end
            for spawn_index = 0, max_count - 1 do
                -- 03:4533 reads E then D; createObject 00:0AAE makes E the X tile and D the Y tile.
                local x, y = rom:byte(header + 7 + spawn_index * 2), rom:byte(header + 8 + spawn_index * 2)
                if not x then return failure(string.format("NPC spawn row %d column %d location exceeds the ROM", row_index, column_index)) end
                if y == Spawn.RANDOM_LOCATION or x == Spawn.RANDOM_LOCATION then
                    if y ~= Spawn.RANDOM_LOCATION or x ~= Spawn.RANDOM_LOCATION then
                        return failure("NPC spawn random-location sentinel is malformed")
                    end
                    random_location = true
                    break
                end
                locations[#locations + 1] = { x = x, y = y }
            end
            columns[#columns + 1] = { source = { bank = Spawn.BANK, cpu_address = cpu_address, rom_offset = header },
                min_count = min_count, max_count = max_count, choices = choices,
                random_location = random_location, locations = locations }
        end
        rows[#rows + 1] = columns
    end
    return { ok = true, source = { bank = Spawn.BANK, cpu_address = Spawn.CPU_ADDRESS,
        rom_offset = Spawn.FILE_OFFSET }, rows = rows }
end

function Spawn.validate(decoded)
    if type(decoded) ~= "table" or type(decoded.rows) ~= "table" or #decoded.rows ~= Spawn.ROW_COUNT then
        return invalid("NPC spawn row count is not 109")
    end
    for row_index, columns in ipairs(decoded.rows) do
        if type(columns) ~= "table" or #columns ~= Spawn.COLUMNS then
            return invalid(string.format("NPC spawn row %d column count is not 3", row_index - 1))
        end
        for column_index, column in ipairs(columns) do
            if type(column) ~= "table" or type(column.choices) ~= "table" or #column.choices ~= 4
                or type(column.locations) ~= "table" or type(column.random_location) ~= "boolean"
                or column.min_count < 0 or column.max_count < column.min_count then
                return invalid(string.format("NPC spawn row %d column %d is malformed", row_index - 1, column_index - 1))
            end
            if not column.random_location and #column.locations ~= column.max_count then
                return invalid("fixed NPC spawn locations do not match their count")
            end
        end
    end
    return { ok = true }
end

return Spawn
