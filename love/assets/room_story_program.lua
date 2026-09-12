local Pointers = require("love.assets.script_pointers")

local Program = {}
Program.MAX_BYTES = 512
Program.MAX_INSTRUCTIONS = 128

local OP = {
    [0x00] = "end", [0x01] = "else", [0x02] = "call", [0x04] = "message",
    [0x08] = "if_flags", [0x0B] = "if_triggered_on", [0x0C] = "if_triggered_off",
    [0x80] = "player_step", [0xA0] = "player_on_chocobo", [0xA1] = "player_on_chocobot",
    [0xBD] = "fade_to_black", [0xBF] = "flash_screen", [0xFB] = "shake_screen",
    [0xC2] = "clear_status", [0xDA] = "set_flag", [0xDB] = "clear_flag", [0xF0] = "delay",
    [0xB0] = "set_room_tile", [0xF8] = "set_music", [0xF9] = "sound_effect", [0xFC] = "set_npc_types",
    [0xFD] = "spawn_npc",
}

local function failure(message)
    return { ok = false, error = message }
end

local function valid_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function read_byte(rom, cursor, limit, label)
    if cursor >= limit then
        return nil, string.format("room story %s exceeds the %d-byte source bound", label, Program.MAX_BYTES)
    end
    local value = rom:byte(cursor + 1)
    if not value then return nil, "room story reaches outside the ROM" end
    return value
end

local function message_end(rom, cursor, limit)
    for offset = cursor, limit - 1 do
        if rom:byte(offset + 1) == 0 then return offset end
    end
    return nil
end

local function decode_one(rom, source)
    local start, limit = source.rom_offset, math.min(#rom, source.rom_offset + Program.MAX_BYTES)
    local cursor, instructions, offsets = start, {}, {}
    while cursor < limit do
        if #instructions >= Program.MAX_INSTRUCTIONS then
            return failure("room story exceeds the 128-instruction bound")
        end
        local at = cursor
        if offsets[at] then return failure(string.format("room story loops while decoding at $%x", at)) end
        offsets[at] = #instructions + 1
        local opcode = rom:byte(cursor + 1)
        cursor = cursor + 1
        local name = OP[opcode]
        if not name then
            local unsupported = { opcode = opcode, at = at, source = Pointers.source_for_file_offset(at) }
            local program = { start = start, source = source, instructions = instructions, unsupported = unsupported }
            if #instructions == 0 then return { ok = true, unsupported = unsupported } end
            return { ok = true, program = program, unsupported = unsupported }
        end
        local instruction = { at = at, source = Pointers.source_for_file_offset(at), op = name }
        if name == "else" then
            local distance, err = read_byte(rom, cursor, limit, "else branch")
            if not distance then return failure(err) end
            cursor = cursor + 1
            instruction.jump = cursor + distance
        elseif name == "call" then
            local high, err = read_byte(rom, cursor, limit, "sCALL high byte")
            if not high then return failure(err) end
            local low
            low, err = read_byte(rom, cursor + 1, limit, "sCALL low byte")
            if not low then return failure(err) end
            cursor = cursor + 2
            local target, target_error = Pointers.source_for_call_operands(high, low, #rom)
            if not target or not target.ok then return failure(target_error or target.error) end
            instruction.target_source = target
        elseif name == "message" then
            local terminator = message_end(rom, cursor, limit)
            if not terminator then return failure("room story message exceeds its source bound") end
            instruction.bytes = rom:sub(cursor + 1, terminator)
            instruction.text_source = Pointers.source_for_file_offset(cursor)
            cursor = terminator + 1
        elseif name == "if_flags" or name == "if_triggered_on" or name == "if_triggered_off" then
            local conditions = {}
            while true do
                local condition, err = read_byte(rom, cursor, limit, name .. " condition")
                if not condition then return failure(err) end
                cursor = cursor + 1
                if condition == 0 then break end
                conditions[#conditions + 1] = condition
            end
            if #conditions == 0 then return failure(name .. " requires at least one condition") end
            local distance, err = read_byte(rom, cursor, limit, name .. " branch")
            if not distance then return failure(err) end
            cursor = cursor + 1
            instruction.conditions, instruction.jump = conditions, cursor + distance
        elseif name == "set_room_tile" then
            local tile, err = read_byte(rom, cursor, limit, "sSET_ROOM_TILE metatile")
            if not tile then return failure(err) end
            local x
            x, err = read_byte(rom, cursor + 1, limit, "sSET_ROOM_TILE x")
            if not x then return failure(err) end
            local y
            y, err = read_byte(rom, cursor + 2, limit, "sSET_ROOM_TILE y")
            if not y then return failure(err) end
            cursor = cursor + 3
            instruction.tile, instruction.x, instruction.y = tile, x, y
        elseif name ~= "end" and name ~= "player_step" and name ~= "player_on_chocobo"
            and name ~= "player_on_chocobot" and name ~= "fade_to_black"
            and name ~= "flash_screen" and name ~= "shake_screen" then
            local operand, err = read_byte(rom, cursor, limit, name .. " operand")
            if not operand then return failure(err) end
            cursor = cursor + 1
            instruction.operand = operand
        end
        instruction.next = cursor
        instructions[#instructions + 1] = instruction
        if name == "end" then
            local program = { start = start, source = source, instructions = instructions }
            local valid = Program.validate(program)
            if not valid.ok then return valid end
            return { ok = true, program = program }
        end
    end
    return failure(string.format("room story reaches the %d-byte source bound without an end", Program.MAX_BYTES))
end

function Program.validate(program)
    if type(program) ~= "table" or type(program.start) ~= "number"
        or type(program.source) ~= "table" or type(program.instructions) ~= "table"
        or #program.instructions == 0 or #program.instructions > Program.MAX_INSTRUCTIONS then
        return failure("room story program is malformed or exceeds its instruction bound")
    end
    local offsets, expected = {}, program.start
    for index, instruction in ipairs(program.instructions) do
        if type(instruction) ~= "table" or instruction.at ~= expected
            or type(instruction.next) ~= "number" or instruction.next <= instruction.at
            or instruction.next - program.start > Program.MAX_BYTES then
            return failure(string.format("room story instruction %d has invalid source offsets", index))
        end
        if type(instruction.source) ~= "table" or instruction.source.rom_offset ~= instruction.at then
            return failure("room story instruction source metadata disagrees with its offset")
        end
        if instruction.op == "end" and (instruction.next ~= instruction.at + 1 or index ~= #program.instructions) then
            return failure("room story end must be the final one-byte instruction")
        elseif instruction.op == "call" and (type(instruction.target_source) ~= "table"
            or type(instruction.target_source.rom_offset) ~= "number") then
            return failure("room story call has no source target")
        elseif instruction.op == "message" and type(instruction.bytes) ~= "string" then
            return failure("room story message has no byte payload")
        elseif instruction.op == "if_flags" or instruction.op == "if_triggered_on"
            or instruction.op == "if_triggered_off" then
            if type(instruction.conditions) ~= "table" or #instruction.conditions == 0
                or instruction.next ~= instruction.at + #instruction.conditions + 3 then
                return failure("room story condition has invalid conditions or size")
            end
            for _, condition in ipairs(instruction.conditions) do
                if not valid_byte(condition) or condition == 0 then
                    return failure("room story condition contains an invalid byte")
                end
            end
        elseif instruction.op == "else" then
            if instruction.next ~= instruction.at + 2 then
                return failure("room story else has invalid size")
            end
        elseif instruction.op == "set_room_tile" then
            if instruction.next ~= instruction.at + 4 or not valid_byte(instruction.tile)
                or not valid_byte(instruction.x) or not valid_byte(instruction.y) then
                return failure("room story room-tile instruction has invalid size or bytes")
            end
        elseif instruction.op == "player_step" then
            if instruction.next ~= instruction.at + 1 then
                return failure("room story player-step instruction has invalid size")
            end
        elseif instruction.op == "player_on_chocobo" then
            if instruction.next ~= instruction.at + 1 then
                return failure("room story chocobo-form instruction has invalid size")
            end
        elseif instruction.op == "fade_to_black" or instruction.op == "flash_screen"
            or instruction.op == "shake_screen" then
            if instruction.next ~= instruction.at + 1 then
                return failure("room story visual-effect instruction has invalid size")
            end
        elseif instruction.op == "set_flag" or instruction.op == "clear_flag"
            or instruction.op == "clear_status"
            or instruction.op == "delay" or instruction.op == "set_music"
            or instruction.op == "sound_effect" or instruction.op == "set_npc_types"
            or instruction.op == "spawn_npc" then
            if instruction.next ~= instruction.at + 2 or not valid_byte(instruction.operand) then
                return failure("room story operand instruction has invalid size or byte")
            end
        elseif instruction.op ~= "end" and instruction.op ~= "call" and instruction.op ~= "message"
            and instruction.op ~= "player_step" and instruction.op ~= "player_on_chocobo"
            and instruction.op ~= "player_on_chocobot" and instruction.op ~= "fade_to_black"
            and instruction.op ~= "flash_screen" and instruction.op ~= "shake_screen" then
            return failure("room story contains an unknown decoded operation '" .. tostring(instruction.op) .. "'")
        end
        offsets[instruction.at] = true
        expected = instruction.next
    end
    if program.unsupported then
        if type(program.unsupported.at) ~= "number" or program.unsupported.at ~= expected
            or not valid_byte(program.unsupported.opcode)
            or program.unsupported.at - program.start >= Program.MAX_BYTES then
            return failure("room story partial program has an invalid unsupported boundary")
        end
    elseif program.instructions[#program.instructions].op ~= "end" then
        return failure("room story program has no end instruction")
    end
    for _, instruction in ipairs(program.instructions) do
        if instruction.op == "else" or instruction.op == "if_flags"
            or instruction.op == "if_triggered_on" or instruction.op == "if_triggered_off" then
            local target = instruction.jump
            local opaque_target = program.unsupported and target >= program.unsupported.at
                and target < program.start + Program.MAX_BYTES
            if type(target) ~= "number" or target < instruction.next
                or not (offsets[target] or opaque_target) then
                return failure(string.format("room story branch at $%x misses an instruction boundary", instruction.at))
            end
        end
    end
    return { ok = true }
end

function Program.decode_set(rom, root_sources)
    if type(rom) ~= "string" or type(root_sources) ~= "table" then
        return failure("room story programs require a validated ROM and source roots")
    end
    local queue, queued, programs = {}, {}, {}
    for _, source in ipairs(root_sources) do
        if type(source) ~= "table" or type(source.rom_offset) ~= "number" then
            return failure("room story source root is malformed")
        end
        if not queued[source.rom_offset] then
            queued[source.rom_offset], queue[#queue + 1] = true, source
        end
    end
    local cursor = 1
    while cursor <= #queue do
        local source = queue[cursor]
        cursor = cursor + 1
        local decoded = decode_one(rom, source)
        if not decoded.ok then return decoded end
        if decoded.program then
            local valid = Program.validate(decoded.program)
            if not valid.ok then return valid end
            programs[source.rom_offset] = decoded.program
            for _, instruction in ipairs(decoded.program.instructions) do
                if instruction.op == "call" and not queued[instruction.target_source.rom_offset] then
                    queued[instruction.target_source.rom_offset], queue[#queue + 1] = true, instruction.target_source
                end
            end
        end
    end
    return { ok = true, programs = programs, roots = root_sources }
end

return Program
