local Pointers = require("love.assets.script_pointers")

local Decoder = {}
Decoder.OPCODE_END, Decoder.OPCODE_ELSE, Decoder.OPCODE_CALL, Decoder.OPCODE_MESSAGE = 0x00, 0x01, 0x02, 0x04
Decoder.OPCODE_IF_FLAG, Decoder.OPCODE_EMPTY_CHEST = 0x08, 0xAF
Decoder.OPCODE_RANDOM, Decoder.OPCODE_GIVE_ITEM, Decoder.OPCODE_GIVE_EQUIPMENT = 0xC7, 0xD4, 0xD8
Decoder.OPCODE_SET_FLAG, Decoder.OPCODE_SOUND_EFFECT = 0xDA, 0xF9

local function failure(message)
    return { ok = false, error = message }
end

local function byte_at(rom, offset, script_index, label)
    local value = rom:byte(offset + 1)
    if not value then return failure(string.format("death-chest script %04x %s exceeds the ROM", script_index, label)) end
    return { ok = true, value = value }
end

local function normalize_indices(raw_indices)
    if type(raw_indices) ~= "table" then return failure("death-chest script indices must be an array") end
    local seen, indices = {}, {}
    for _, value in ipairs(raw_indices) do
        if type(value) ~= "number" or value ~= math.floor(value) or value < 1 or value >= Pointers.COUNT then
            return failure(string.format("death-chest script indexes must be in 1..%d", Pointers.COUNT - 1))
        end
        if not seen[value] then seen[value], indices[#indices + 1] = true, value end
    end
    table.sort(indices)
    return { ok = true, script_indices = indices }
end

local function find_message_end(rom, start)
    for offset = start, #rom - 1 do
        if rom:byte(offset + 1) == Decoder.OPCODE_END then return offset end
    end
    return -1
end

local function decode_program(rom, script_index, source, root_sources)
    local cursor, instructions, instruction_at_offset = source.rom_offset, {}, {}
    local end_offset = -1
    while true do
        if cursor < 0 or cursor >= #rom then
            return failure(string.format("death-chest script %04x reaches outside the ROM", script_index))
        end
        if instruction_at_offset[cursor] then
            return failure(string.format("death-chest script %04x loops while decoding at $%x", script_index, cursor))
        end
        local source_offset = cursor
        instruction_at_offset[source_offset] = #instructions + 1
        local opcode = rom:byte(cursor + 1)
        cursor = cursor + 1
        local instruction = { source = Pointers.source_for_file_offset(source_offset) }
        if opcode == Decoder.OPCODE_END then
            instruction.op, end_offset = "end", cursor
            instructions[#instructions + 1] = instruction
            break
        elseif opcode == Decoder.OPCODE_ELSE then
            local operand = byte_at(rom, cursor, script_index, "sELSE branch")
            if not operand.ok then return operand end
            cursor = cursor + 1
            instruction.op, instruction.target_offset = "else", cursor + operand.value
        elseif opcode == Decoder.OPCODE_CALL then
            local high = byte_at(rom, cursor, script_index, "sCALL high byte")
            local low = byte_at(rom, cursor + 1, script_index, "sCALL low byte")
            if not high.ok then return high end
            if not low.ok then return low end
            cursor = cursor + 2
            local call_source = Pointers.source_for_call_operands(high.value, low.value, #rom)
            if not call_source.ok then return failure(string.format("death-chest script %04x: %s", script_index, call_source.error)) end
            local target = root_sources[call_source.rom_offset]
            if not target then
                return failure(string.format("death-chest script %04x calls byte $%x outside the decoded chest family",
                    script_index, call_source.rom_offset))
            end
            instruction.op, instruction.target_script_index, instruction.target_source = "call", target.script_index, call_source
        elseif opcode == Decoder.OPCODE_MESSAGE then
            local terminator = find_message_end(rom, cursor)
            if terminator < 0 then return failure(string.format("death-chest script %04x message exceeds the ROM", script_index)) end
            instruction.op, instruction.bytes = "message", rom:sub(cursor + 1, terminator)
            instruction.text_source = Pointers.source_for_file_offset(cursor)
            cursor = terminator + 1
        elseif opcode == Decoder.OPCODE_IF_FLAG then
            local conditions = {}
            while true do
                local condition = byte_at(rom, cursor, script_index, "sIF_FLAG conditions")
                if not condition.ok then return condition end
                cursor = cursor + 1
                if condition.value == Decoder.OPCODE_END then break end
                conditions[#conditions + 1] = condition.value
            end
            local branch = byte_at(rom, cursor, script_index, "sIF_FLAG branch")
            if not branch.ok then return branch end
            cursor = cursor + 1
            instruction.op, instruction.conditions, instruction.target_offset = "if_flags", conditions, cursor + branch.value
        elseif opcode == Decoder.OPCODE_EMPTY_CHEST then
            instruction.op = "change_into_empty_chest"
        elseif opcode == Decoder.OPCODE_RANDOM then
            instruction.op = "random"
        elseif opcode == Decoder.OPCODE_GIVE_ITEM or opcode == Decoder.OPCODE_GIVE_EQUIPMENT
            or opcode == Decoder.OPCODE_SET_FLAG or opcode == Decoder.OPCODE_SOUND_EFFECT then
            local operand = byte_at(rom, cursor, script_index, "script operand")
            if not operand.ok then return operand end
            cursor = cursor + 1
            instruction.operand = operand.value
            instruction.op = opcode == Decoder.OPCODE_GIVE_ITEM and "give_item"
                or opcode == Decoder.OPCODE_GIVE_EQUIPMENT and "give_equipment"
                or opcode == Decoder.OPCODE_SET_FLAG and "set_flag" or "sound_effect"
        else
            return failure(string.format("death-chest script %04x uses unported opcode $%02x at $%x",
                script_index, opcode, source_offset))
        end
        instructions[#instructions + 1] = instruction
    end
    for _, instruction in ipairs(instructions) do
        if instruction.op == "if_flags" or instruction.op == "else" then
            local target = instruction.target_offset
            if target == end_offset then instruction.target = #instructions
            elseif instruction_at_offset[target] then instruction.target = instruction_at_offset[target]
            else return failure(string.format("death-chest script %04x branch reaches non-instruction byte $%x", script_index, target)) end
            instruction.target_offset = nil
        end
    end
    return { ok = true, program = { script_index = script_index, source = source, instructions = instructions } }
end

function Decoder.decode(rom, raw_indices)
    if type(rom) ~= "string" then return failure("death-chest scripts require the validated FFA ROM") end
    local indices = normalize_indices(raw_indices)
    if not indices.ok then return indices end
    local root_sources, programs = {}, {}
    for _, script_index in ipairs(indices.script_indices) do
        local source = Pointers.source_for_index(rom, script_index)
        if not source.ok then return failure(string.format("death-chest script %04x: %s", script_index, source.error)) end
        if root_sources[source.rom_offset] then return failure("death-chest scripts share source bytes") end
        root_sources[source.rom_offset] = source
    end
    for _, script_index in ipairs(indices.script_indices) do
        local source = root_sources[Pointers.source_for_index(rom, script_index).rom_offset]
        local decoded = decode_program(rom, script_index, source, root_sources)
        if not decoded.ok then return decoded end
        programs[script_index] = decoded.program
    end
    local result = { ok = true, script_indices = indices.script_indices, programs = programs,
        script_pointer_source = { bank = Pointers.BANK, cpu_address = Pointers.CPU_ADDRESS,
            rom_offset = Pointers.FILE_OFFSET } }
    local valid = Decoder.validate(result)
    if not valid.ok then return failure("decoded death-chest programs are invalid: " .. valid.error) end
    return result
end

function Decoder.validate(decoded)
    if type(decoded) ~= "table" then return failure("death-chest program data is missing") end
    local indices = normalize_indices(decoded.script_indices)
    if not indices.ok then return indices end
    if type(decoded.programs) ~= "table" then return failure("death-chest program set is missing") end
    local program_count = 0
    for _ in pairs(decoded.programs) do program_count = program_count + 1 end
    if program_count ~= #indices.script_indices then
        return failure("death-chest program set does not match its source index set")
    end
    for _, script_index in ipairs(indices.script_indices) do
        local program = decoded.programs[script_index]
        if type(program) ~= "table" or type(program.source) ~= "table"
            or type(program.instructions) ~= "table" or #program.instructions == 0 then
            return failure(string.format("death-chest program %04x is malformed", script_index))
        end
        if type(program.source.bank) ~= "number" or type(program.source.cpu_address) ~= "number"
            or type(program.source.rom_offset) ~= "number" then
            return failure(string.format("death-chest program %04x has incomplete source metadata", script_index))
        end
        if program.instructions[#program.instructions].op ~= "end" then
            return failure(string.format("death-chest program %04x does not terminate", script_index))
        end
        for index, instruction in ipairs(program.instructions) do
            if type(instruction) ~= "table" or type(instruction.op) ~= "string" then
                return failure(string.format("death-chest program %04x instruction %d is malformed", script_index, index - 1))
            end
            if (instruction.op == "if_flags" or instruction.op == "else")
                and (type(instruction.target) ~= "number" or instruction.target < 1 or instruction.target > #program.instructions) then
                return failure(string.format("death-chest program %04x instruction %d has an invalid branch", script_index, index - 1))
            end
            if instruction.op == "call" and not decoded.programs[instruction.target_script_index] then
                return failure(string.format("death-chest program %04x instruction %d calls outside the family", script_index, index - 1))
            end
        end
    end
    return { ok = true }
end

return Decoder
