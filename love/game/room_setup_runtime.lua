local FlagConditions = require("love.game.script_flag_conditions")

local Runtime = {}

local function failure(message)
    return { ok = false, error = message }
end

local function indexed_instructions(program)
    if type(program) ~= "table" or type(program.start) ~= "number"
        or type(program.instructions) ~= "table" then
        return nil, "room setup program is malformed"
    end
    local indexed = {}
    for _, instruction in ipairs(program.instructions) do
        if type(instruction) ~= "table" or type(instruction.at) ~= "number"
            or type(instruction.next) ~= "number" or type(instruction.op) ~= "string"
            or indexed[instruction.at] then
            return nil, "room setup instruction is malformed or duplicated"
        end
        indexed[instruction.at] = instruction
    end
    return indexed
end

function Runtime.evaluate(program, progression)
    if not progression or type(progression.get_script_flag) ~= "function" then
        return failure("room setup requires the progression flag owner")
    end
    local instructions, error_message = indexed_instructions(program)
    if not instructions then return failure(error_message) end
    local staged, writes = {}, {}
    local flag_view = { get_script_flag = function(_, index)
        if staged[index] ~= nil then return { ok = true, set = staged[index] } end
        return progression:get_script_flag(index)
    end }
    local pc, table_index, spawn_columns = program.start, nil, {}
    for _ = 1, #program.instructions + 1 do
        local instruction = instructions[pc]
        if not instruction then
            -- The story resumes exactly where the prefix's control flow left the decoded bytes.
            if program.unsupported and pc >= program.unsupported.at then
                return { ok = true, active = table_index ~= nil, table_index = table_index,
                    spawn_columns = spawn_columns, flag_writes = writes, unsupported = program.unsupported,
                    story_entry = pc }
            end
            return failure("room setup jumped outside decoded instructions")
        end
        local op = instruction.op
        if op == "end" then
            return { ok = true, active = table_index ~= nil, table_index = table_index,
                spawn_columns = spawn_columns, flag_writes = writes }
        elseif op == "if_flags" then
            local matched = FlagConditions.matches(flag_view, instruction.conditions, true)
            if not matched.ok then return matched end
            pc = matched.matched and instruction.next or instruction.jump
        elseif op == "else" then
            pc = instruction.jump
        elseif op == "set_flag" or op == "clear_flag" then
            local index = instruction.index
            if type(index) ~= "number" or index ~= math.floor(index) or index < 0 or index > 0x7F then
                return failure("room setup flag index is outside the persistent flag range")
            end
            local value = op == "set_flag"
            staged[index] = value
            writes[#writes + 1] = { index = index, value = value }
            pc = instruction.next
        elseif op == "set_npc_types" then
            table_index, spawn_columns = instruction.table_index, {}
            pc = instruction.next
        elseif op == "spawn_npc" then
            if table_index == nil or type(instruction.column) ~= "number"
                or instruction.column ~= math.floor(instruction.column)
                or instruction.column < 0 or instruction.column >= 3 then
                return failure("room setup spawn requires a selected three-column NPC table")
            end
            spawn_columns[#spawn_columns + 1] = instruction.column
            pc = instruction.next
        else
            return failure("room setup instruction '" .. tostring(op) .. "' is not ported")
        end
    end
    return failure("room setup exceeded its bounded instruction count without sEND")
end

function Runtime.commit(flag_writes, progression)
    if type(flag_writes) ~= "table" or not progression
        or type(progression.get_script_flag) ~= "function"
        or type(progression.set_script_flag) ~= "function" then
        return failure("room setup flag transaction requires the progression owner")
    end
    local previous, applied = {}, {}
    for _, write in ipairs(flag_writes) do
        if type(write) ~= "table" or type(write.index) ~= "number"
            or write.index ~= math.floor(write.index) or write.index < 0 or write.index > 0x7F
            or type(write.value) ~= "boolean" then
            return failure("room setup flag write is malformed")
        end
        if previous[write.index] == nil then
            local current = progression:get_script_flag(write.index)
            if not current.ok then return current end
            previous[write.index] = current.set
        end
    end
    for _, write in ipairs(flag_writes) do
        local result = progression:set_script_flag(write.index, write.value)
        if not result.ok then
            for index, value in pairs(applied) do
                local restored = progression:set_script_flag(index, value)
                if not restored.ok then
                    error("room setup could not restore a failed flag transaction: " .. tostring(restored.error))
                end
            end
            return result
        end
        applied[write.index] = previous[write.index]
    end
    return { ok = true, count = #flag_writes }
end

return Runtime
