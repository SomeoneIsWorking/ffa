local ScriptPointers = require("love.assets.script_pointers")

local Scripts = {}
Scripts.MAP_BANK = 0x05
Scripts.MAP_CPU_ADDRESS = 0x4000
Scripts.MAP_FILE_OFFSET = Scripts.MAP_BANK * 0x4000
Scripts.ROOM_WIDTH, Scripts.ROOM_HEIGHT = 16, 16
Scripts.ROOM_COUNT = Scripts.ROOM_WIDTH * Scripts.ROOM_HEIGHT
Scripts.OPCODE_END = 0x00
Scripts.OPCODE_IF_FLAG = 0x08
Scripts.OPCODE_SET_NPC_TYPES = 0xFC
Scripts.OPCODE_SPAWN_NPC = 0xFD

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

local function source(bank, cpu_address, rom_offset)
    return { bank = bank, cpu_address = cpu_address, rom_offset = rom_offset }
end

local function decode_setup(rom, script_offset)
    local cursor, conditions = script_offset, {}
    if rom:byte(cursor + 1) == Scripts.OPCODE_IF_FLAG then
        cursor = cursor + 1
        while true do
            local condition = rom:byte(cursor + 1)
            if not condition then return failure("sIF_FLAG conditions exceed the ROM") end
            cursor = cursor + 1
            if condition == Scripts.OPCODE_END then break end
            conditions[#conditions + 1] = condition
        end
        local branch_bytes = rom:byte(cursor + 1)
        if not branch_bytes then return failure("sIF_FLAG jump byte exceeds the ROM") end
        -- The branch count is the false-path span.  The setup we retain is the true-path
        -- fall-through immediately after the count, so do not skip it while decoding candidates.
        cursor = cursor + 1
        if cursor > #rom - 1 or branch_bytes > #rom - cursor then
            return failure("sIF_FLAG branch exceeds the ROM")
        end
    end
    if not rom:byte(cursor + 1) then return failure("room script has no setup instruction") end
    if rom:byte(cursor + 1) ~= Scripts.OPCODE_SET_NPC_TYPES then return { ok = true, candidates = {} } end
    local table_index = rom:byte(cursor + 2)
    if not table_index then return failure("sSET_NPC_TYPES operand exceeds the ROM") end
    local setup_source = ScriptPointers.source_for_file_offset(cursor)
    cursor = cursor + 2
    local spawn_columns = {}
    while rom:byte(cursor + 1) == Scripts.OPCODE_SPAWN_NPC do
        local column = rom:byte(cursor + 2)
        if not column then return failure("sSPAWN_NPC operand exceeds the ROM") end
        if column >= 3 then return failure("sSPAWN_NPC column is outside the three source columns") end
        spawn_columns[#spawn_columns + 1] = column
        cursor = cursor + 2
    end
    return { ok = true, candidates = {{ conditions = conditions, table_index = table_index,
        spawn_columns = spawn_columns, source = setup_source }} }
end

function Scripts.decode(rom)
    if type(rom) ~= "string" then return failure("map $00 room scripts require the validated FFA ROM") end
    local room_table_offset = Scripts.MAP_FILE_OFFSET + 4
    local room_table_end = room_table_offset + Scripts.ROOM_COUNT * 4
    local script_table_end = ScriptPointers.FILE_OFFSET + ScriptPointers.COUNT * 2
    if room_table_end > #rom or script_table_end > #rom then
        return failure(string.format("ROM has %d bytes; room or script-pointer tables are incomplete", #rom))
    end
    local rooms = {}
    for room_z = 0, Scripts.ROOM_HEIGHT - 1 do
        for room_x = 0, Scripts.ROOM_WIDTH - 1 do
            local index = room_z * Scripts.ROOM_WIDTH + room_x
            local record_offset = room_table_offset + index * 4
            local record_cpu = u16(rom, record_offset)
            if not record_cpu or record_cpu < 0x4000 or record_cpu >= 0x8000 then
                return failure(string.format("room %d,%d script-record pointer is outside bank $05", room_x, room_z))
            end
            local record_offset_in_rom = Scripts.MAP_BANK * 0x4000 + record_cpu - 0x4000
            local script_index = u16(rom, record_offset_in_rom)
            if not script_index or script_index >= ScriptPointers.COUNT then
                return failure(string.format("room %d,%d script index is outside the table", room_x, room_z))
            end
            local script_source, script_error = ScriptPointers.source_for_index(rom, script_index)
            if not script_source then return failure(string.format("room %d,%d: %s", room_x, room_z, script_error)) end
            local setup, setup_error = decode_setup(rom, script_source.rom_offset)
            if not setup then return failure(string.format("room %d,%d script %d: %s",
                room_x, room_z, script_index, setup_error)) end
            rooms[#rooms + 1] = { room = { x = room_x, z = room_z }, script_index = script_index,
                record_source = source(Scripts.MAP_BANK, Scripts.MAP_CPU_ADDRESS + 4 + index * 4, record_offset),
                script_index_source = source(Scripts.MAP_BANK, record_cpu, record_offset_in_rom),
                script_source = script_source, npc_type_candidates = setup.candidates }
        end
    end
    return { ok = true, source = source(Scripts.MAP_BANK, Scripts.MAP_CPU_ADDRESS, Scripts.MAP_FILE_OFFSET),
        script_pointer_source = source(ScriptPointers.BANK, ScriptPointers.CPU_ADDRESS,
            ScriptPointers.FILE_OFFSET), rooms = rooms }
end

function Scripts.validate(decoded)
    if type(decoded) ~= "table" or type(decoded.rooms) ~= "table" or #decoded.rooms ~= Scripts.ROOM_COUNT then
        return invalid("map $00 room-script count is not 256")
    end
    for index, room in ipairs(decoded.rooms) do
        if type(room) ~= "table" or type(room.room) ~= "table" or type(room.npc_type_candidates) ~= "table" then
            return invalid(string.format("map $00 room-script entry %d is malformed", index - 1))
        end
        for candidate_index, candidate in ipairs(room.npc_type_candidates) do
            if type(candidate) ~= "table" or type(candidate.conditions) ~= "table"
                or type(candidate.spawn_columns) ~= "table" or type(candidate.table_index) ~= "number" then
                return invalid(string.format("room-script entry %d candidate %d is malformed", index - 1, candidate_index - 1))
            end
            for _, column in ipairs(candidate.spawn_columns) do
                if type(column) ~= "number" or column ~= math.floor(column) or column < 0 or column >= 3 then
                    return invalid("room-script candidate has an invalid spawn column")
                end
            end
        end
    end
    return { ok = true }
end

return Scripts
