local Pointers = {}

Pointers.BANK = 0x08
Pointers.CPU_ADDRESS = 0x4F05
Pointers.FILE_OFFSET = Pointers.BANK * 0x4000 + (Pointers.CPU_ADDRESS - 0x4000)
Pointers.COUNT = 1354
Pointers.FIRST_SCRIPT_BANK = 0x0D

local function failure(message)
    return { ok = false, error = message }
end

local function u16(rom, offset)
    local low, high = rom:byte(offset + 1, offset + 2)
    if not high then return nil end
    return low + high * 0x100
end

function Pointers.source_for_packed(packed, rom_size)
    if type(packed) ~= "number" or packed ~= math.floor(packed) or packed < 0 or packed > 0xFFFF then
        return failure("packed script pointer must be an unsigned word")
    end
    local bank = Pointers.FIRST_SCRIPT_BANK + math.floor(packed / 0x4000)
    local cpu_address = 0x4000 + packed % 0x4000
    local file_offset = bank * 0x4000 + cpu_address - 0x4000
    if file_offset < 0 or file_offset >= rom_size then
        return failure(string.format("packed script pointer $%04x is outside the ROM", packed))
    end
    return { ok = true, bank = bank, cpu_address = cpu_address, rom_offset = file_offset,
        packed_pointer = packed }
end

function Pointers.source_for_index(rom, script_index)
    if type(rom) ~= "string" or type(script_index) ~= "number"
        or script_index ~= math.floor(script_index) or script_index < 0 or script_index >= Pointers.COUNT then
        return failure("script index is outside the evidenced table")
    end
    local packed = u16(rom, Pointers.FILE_OFFSET + script_index * 2)
    if not packed then return failure("script-pointer table entry is incomplete") end
    local source, source_error = Pointers.source_for_packed(packed, #rom)
    if not source then return nil, source_error end
    source.script_index = script_index
    source.pointer_source = { bank = Pointers.BANK,
        cpu_address = Pointers.CPU_ADDRESS + script_index * 2,
        rom_offset = Pointers.FILE_OFFSET + script_index * 2 }
    return source
end

function Pointers.source_for_call_operands(high_byte, low_byte, rom_size)
    if type(high_byte) ~= "number" or type(low_byte) ~= "number"
        or high_byte ~= math.floor(high_byte) or low_byte ~= math.floor(low_byte)
        or high_byte < 0 or high_byte > 0xFF or low_byte < 0 or low_byte > 0xFF then
        return failure("sCALL operands must be unsigned bytes")
    end
    return Pointers.source_for_packed((high_byte * 0x100) + low_byte, rom_size)
end

function Pointers.source_for_file_offset(file_offset)
    local bank = math.floor(file_offset / 0x4000)
    return { bank = bank, cpu_address = 0x4000 + file_offset % 0x4000,
        rom_offset = file_offset }
end

return Pointers
