local ScriptPointers = require("love.assets.script_pointers")
local RoomSetupProgram = require("love.assets.room_setup_program")

local Scripts = {}
Scripts.MAP_BANK = 0x05
Scripts.MAP_CPU_ADDRESS = 0x4000
Scripts.MAP_FILE_OFFSET = Scripts.MAP_BANK * 0x4000
Scripts.ROOM_WIDTH, Scripts.ROOM_HEIGHT = 16, 16
Scripts.ROOM_COUNT = Scripts.ROOM_WIDTH * Scripts.ROOM_HEIGHT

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
            if not script_source or not script_source.ok then
                return failure(string.format("room %d,%d: %s", room_x, room_z,
                    script_error or script_source.error))
            end
            local decoded_program = RoomSetupProgram.decode(rom, script_source.rom_offset)
            if not decoded_program.ok then return failure(string.format("room %d,%d script %d: %s",
                room_x, room_z, script_index, decoded_program.error)) end
            rooms[#rooms + 1] = { room = { x = room_x, z = room_z }, script_index = script_index,
                record_source = source(Scripts.MAP_BANK, Scripts.MAP_CPU_ADDRESS + 4 + index * 4, record_offset),
                script_index_source = source(Scripts.MAP_BANK, record_cpu, record_offset_in_rom),
                script_source = script_source,
                setup_program = decoded_program.program, unsupported = decoded_program.unsupported }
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
        if type(room) ~= "table" or type(room.room) ~= "table"
            or type(room.script_source) ~= "table" or type(room.script_source.rom_offset) ~= "number" then
            return invalid(string.format("map $00 room-script entry %d is malformed", index - 1))
        end
        if room.setup_program then
            local valid_program = RoomSetupProgram.validate(room.setup_program)
            if not valid_program.ok then return invalid(valid_program.error) end
            if room.setup_program.start ~= room.script_source.rom_offset then
                return invalid("room setup program start disagrees with its script source")
            end
            local partial = room.setup_program.unsupported
            if (partial == nil) ~= (room.unsupported == nil)
                or partial and (partial.opcode ~= room.unsupported.opcode or partial.at ~= room.unsupported.at) then
                return invalid("room setup program and unsupported opcode disagree")
            end
        elseif room.unsupported == nil then
            return invalid("room script has neither a decoded setup program nor an unsupported opcode")
        end
        if room.unsupported and (type(room.unsupported) ~= "table" or type(room.unsupported.opcode) ~= "number"
            or room.unsupported.opcode ~= math.floor(room.unsupported.opcode)
            or room.unsupported.opcode < 0 or room.unsupported.opcode > 0xFF
            or type(room.unsupported.at) ~= "number"
            or room.unsupported.at ~= math.floor(room.unsupported.at)
            or room.unsupported.at < room.script_source.rom_offset
            or room.unsupported.at - room.script_source.rom_offset >= RoomSetupProgram.MAX_BYTES) then
            return invalid("room script unsupported opcode is malformed")
        end
    end
    return { ok = true }
end

return Scripts
