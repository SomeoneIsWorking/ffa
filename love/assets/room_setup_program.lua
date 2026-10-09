local Spawn = require("love.assets.npc_spawn")

local Program = {}
Program.MAX_BYTES = 512
Program.MAX_INSTRUCTIONS = 128

local OP = {
    [0x00] = "end", [0x01] = "else", [0x08] = "if_flags",
    [0xDA] = "set_flag", [0xDB] = "clear_flag",
    [0xFC] = "set_npc_types", [0xFD] = "spawn_npc",
}

local function failure(message)
    return { ok = false, error = message }
end

local function uint(value, maximum)
    return type(value) == "number" and value == math.floor(value)
        and value >= 0 and value <= maximum
end

local function operand(rom, offset, limit, name)
    if offset >= limit then
        return nil, string.format("room setup %s at $%x exceeds the 512-byte/ROM bound", name, offset)
    end
    return rom:byte(offset + 1)
end

function Program.validate(program)
    if type(program) ~= "table" or not uint(program.start, math.huge)
        or type(program.instructions) ~= "table" or #program.instructions == 0
        or #program.instructions > Program.MAX_INSTRUCTIONS then
        return failure("room setup program is malformed or exceeds the instruction bound")
    end
    local partial = program.unsupported ~= nil
    if partial and (type(program.unsupported) ~= "table"
        or not uint(program.unsupported.opcode, 0xFF)
        or not uint(program.unsupported.at, math.huge)
        or program.unsupported.at - program.start >= Program.MAX_BYTES) then
        return failure("partial room setup has an invalid unsupported opcode boundary")
    end
    local offsets = {}
    local expected = program.start
    for index, instruction in ipairs(program.instructions) do
        if type(instruction) ~= "table" or instruction.at ~= expected
            or not uint(instruction.next, math.huge) or instruction.next <= instruction.at
            or instruction.next - program.start > Program.MAX_BYTES then
            return failure(string.format("room setup instruction %d has invalid source offsets", index))
        end
        if instruction.op == "end" then
            if instruction.next ~= instruction.at + 1 or index ~= #program.instructions then
                return failure("room setup end must be the final one-byte instruction")
            end
        elseif instruction.op == "else" then
            if instruction.next ~= instruction.at + 2 then return failure("room setup else has invalid size") end
        elseif instruction.op == "if_flags" then
            if type(instruction.conditions) ~= "table" or #instruction.conditions == 0
                or instruction.next ~= instruction.at + #instruction.conditions + 3 then
                return failure("room setup if_flags has invalid conditions or size")
            end
            for _, condition in ipairs(instruction.conditions) do
                if not uint(condition, 0xFF) or condition == 0 then
                    return failure("room setup if_flags has an invalid condition")
                end
            end
        elseif instruction.op == "set_flag" or instruction.op == "clear_flag" then
            if instruction.next ~= instruction.at + 2 or not uint(instruction.index, 0x7F) then
                return failure("room setup flag operation has an invalid index or size")
            end
        elseif instruction.op == "set_npc_types" then
            if instruction.next ~= instruction.at + 2 or not uint(instruction.table_index, Spawn.ROW_COUNT - 1) then
                return failure("room setup NPC table index is outside the source table")
            end
        elseif instruction.op == "spawn_npc" then
            if instruction.next ~= instruction.at + 2 or not uint(instruction.column, 2) then
                return failure("room setup NPC column is outside the three source columns")
            end
        else
            return failure(string.format("room setup instruction %d has an unsupported operation", index))
        end
        offsets[instruction.at] = true
        expected = instruction.next
    end
    if partial then
        if expected ~= program.unsupported.at or program.instructions[#program.instructions].op == "end" then
            return failure("partial room setup does not end at its unsupported opcode")
        end
    elseif program.instructions[#program.instructions].op ~= "end" then
        return failure("room setup program has no end instruction")
    end
    for _, instruction in ipairs(program.instructions) do
        if instruction.op == "else" or instruction.op == "if_flags" then
            local opaque_target = partial and type(instruction.jump) == "number"
                and instruction.jump >= program.unsupported.at
                and instruction.jump < program.start + Program.MAX_BYTES
            if not uint(instruction.jump, math.huge)
                or not (offsets[instruction.jump] or opaque_target)
                or instruction.jump < instruction.next then
                return failure(string.format("room setup branch at $%x misses an instruction boundary", instruction.at))
            end
        end
    end
    return { ok = true }
end

-- Every pc at or past the prefix boundary that the prefix's control flow can hand to the story:
-- the boundary itself when the last instruction falls through, and each branch target beyond it.
function Program.story_entries(program, unsupported)
    if program == nil then return { unsupported.at } end
    local entries, seen = {}, {}
    local function add(pc)
        if not seen[pc] then seen[pc], entries[#entries + 1] = true, pc end
    end
    if program.instructions[#program.instructions].op ~= "else" then add(program.unsupported.at) end
    for _, instruction in ipairs(program.instructions) do
        if instruction.jump and instruction.jump >= program.unsupported.at then add(instruction.jump) end
    end
    table.sort(entries)
    return entries
end

function Program.decode(rom, start)
    if type(rom) ~= "string" or not uint(start, #rom - 1) then
        return failure("room setup requires a ROM and an in-range absolute start offset")
    end
    local limit = math.min(#rom, start + Program.MAX_BYTES)
    local cursor, instructions = start, {}
    while cursor < limit do
        if #instructions >= Program.MAX_INSTRUCTIONS then
            return failure("room setup exceeds the 128-instruction bound")
        end
        local at = cursor
        local opcode = rom:byte(at + 1)
        local name = OP[opcode]
        if not name then
            local unsupported = { opcode = opcode, at = at }
            if #instructions == 0 then return { ok = true, unsupported = unsupported } end
            local program = { start = start, instructions = instructions, unsupported = unsupported }
            local valid = Program.validate(program)
            if not valid.ok then return valid end
            return { ok = true, program = program, unsupported = unsupported }
        end
        cursor = cursor + 1
        local instruction = { at = at, op = name }
        if name == "if_flags" then
            local conditions = {}
            while true do
                local value, err = operand(rom, cursor, limit, "if_flags condition")
                if not value then return failure(err) end
                cursor = cursor + 1
                if value == 0 then break end
                conditions[#conditions + 1] = value
            end
            local distance, err = operand(rom, cursor, limit, "if_flags jump")
            if not distance then return failure(err) end
            cursor = cursor + 1
            instruction.conditions, instruction.jump = conditions, cursor + distance
        elseif name == "else" then
            local distance, err = operand(rom, cursor, limit, "else jump")
            if not distance then return failure(err) end
            cursor = cursor + 1
            instruction.jump = cursor + distance
        elseif name ~= "end" then
            local value, err = operand(rom, cursor, limit, name .. " operand")
            if not value then return failure(err) end
            cursor = cursor + 1
            if name == "set_npc_types" then instruction.table_index = value
            elseif name == "spawn_npc" then instruction.column = value
            else instruction.index = value end
        end
        instruction.next = cursor
        instructions[#instructions + 1] = instruction
        if name == "end" then
            local program = { start = start, instructions = instructions }
            local valid = Program.validate(program)
            if not valid.ok then return valid end
            return { ok = true, program = program }
        end
    end
    return failure("room setup reaches the 512-byte/ROM bound without end")
end

return Program
