local Opcodes = require("love.assets.room_story_opcodes")
local Pointers = require("love.assets.script_pointers")

local OP = Opcodes.table
local Program = {}
-- The operations one host table performs (love/app/story_operations.lua).
Program.HOST_OPERATIONS = Opcodes.host_names
-- Safety bounds on a decoder running away; the longest script in the ROM is well inside both.
Program.MAX_BYTES = 4096
Program.MAX_INSTRUCTIONS = 1024

-- The guest's whole opcode universe. scriptOpcodeTable lives at bank $02 $4576 and
-- getScriptOpcodeFunction (bank02 $4567) indexes it with the opcode byte doubled, so there are
-- exactly 256 dispatch entries and no opcode outside them means anything. This is the denominator
-- tools/check_room_script_opcodes.py measures the port against, read out of those ROM bytes.
Program.DISPATCH_BANK = 0x02
Program.DISPATCH_ADDRESS = 0x4576
Program.DISPATCH_ENTRIES = 256

-- The runner executes exactly these shapes and no others; a decoded operation missing from this set
-- is a decoder that grew a name the runner cannot perform, and validate() refuses it rather than
-- letting a script reach an operation with no transition.
Program.SHAPES = {}
for opcode, entry in pairs(OP) do
    Program.SHAPES[entry.name] = entry.shape
end

function Program.opcode_table()
    local rows = {}
    for opcode, entry in pairs(OP) do
        rows[#rows + 1] = { opcode = opcode, name = entry.name, shape = entry.shape,
            handler = entry.handler }
    end
    table.sort(rows, function(left, right) return left.opcode < right.opcode end)
    return rows
end

function Program.handler_for(opcode)
    local entry = OP[opcode]
    return entry and entry.handler or nil
end

function Program.opcode_count()
    local total = 0
    for _ in pairs(OP) do total = total + 1 end
    return total
end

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

-- The guest's dispatch table, read out of the ROM: a sixteen-bit bank $00 CPU address at
-- DISPATCH_ADDRESS + opcode * 2. getScriptOpcodeFunction ($4567) indexes that table with the opcode byte
-- doubled, so entry n is the handler for opcode n, and there is no opcode outside the 256 entries.
function Program.dispatch_handler(rom, opcode)
    if type(rom) ~= "string" or type(opcode) ~= "number" or opcode ~= math.floor(opcode)
        or opcode < 0 or opcode >= Program.DISPATCH_ENTRIES then
        return nil
    end
    local offset = Program.DISPATCH_BANK * 0x4000 + (Program.DISPATCH_ADDRESS - 0x4000) + opcode * 2
    local low = rom:byte(offset + 1)
    local high = rom:byte(offset + 2)
    if low == nil or high == nil then return nil end
    return low + high * 0x100
end

-- An unported opcode's boundary carries the guest's own handler for it, read from that table. The
-- interpreter's table only holds the operations this port executes, so without the ROM the refusal at
-- an unported opcode could name the opcode byte and its address but not the routine -- and the routine
-- is the fact a reader needs to work from.
local function unsupported_at(rom, at, opcode)
    return { opcode = opcode, at = at, source = Pointers.source_for_file_offset(at),
        handler = Program.dispatch_handler(rom, opcode) }
end

local function decode_one(rom, source)
    local start, limit = source.rom_offset, math.min(#rom, source.rom_offset + Program.MAX_BYTES)
    -- An sEND inside a loop closes the loop and the script reads on after it ($32E3/$32EF); the one outside
    -- any loop ends the program.
    local cursor, instructions, offsets, open_loops = start, {}, {}, 0
    while cursor < limit do
        if #instructions >= Program.MAX_INSTRUCTIONS then
            return failure(string.format("room story exceeds the %d-instruction bound", Program.MAX_INSTRUCTIONS))
        end
        local at = cursor
        if offsets[at] then return failure(string.format("room story loops while decoding at $%x", at)) end
        offsets[at] = #instructions + 1
        local opcode = rom:byte(cursor + 1)
        cursor = cursor + 1
        local entry = OP[opcode]
        if not entry then
            -- The one thing this decoder must never do is treat an operation it cannot perform as
            -- a terminator: a script that stops reading here still has a room to load and rewards
            -- to hand out, and calling that an `end` would silently truncate the game.
            local unsupported = unsupported_at(rom, at, opcode)
            local program = { start = start, source = source, instructions = instructions,
                unsupported = unsupported }
            if #instructions == 0 then return { ok = true, unsupported = unsupported } end
            return { ok = true, program = program, unsupported = unsupported }
        end
        local name, shape = entry.name, entry.shape
        local instruction = { at = at, opcode = opcode, source = Pointers.source_for_file_offset(at),
            op = name, handler = entry.handler }
        if shape == "else" then
            local distance, err = read_byte(rom, cursor, limit, "else branch")
            if not distance then return failure(err) end
            cursor = cursor + 1
            instruction.jump = cursor + distance
        elseif shape == "call" then
            local high, err = read_byte(rom, cursor, limit, "sCALL high byte")
            if not high then return failure(err) end
            local low
            low, err = read_byte(rom, cursor + 1, limit, "sCALL low byte")
            if not low then return failure(err) end
            cursor = cursor + 2
            local target, target_error = Pointers.source_for_call_operands(high, low, #rom)
            if not target or not target.ok then return failure(target_error or target.error) end
            instruction.target_source = target
        elseif shape == "message" then
            local terminator = message_end(rom, cursor, limit)
            if not terminator then return failure("room story message exceeds its source bound") end
            instruction.bytes = rom:sub(cursor + 1, terminator)
            instruction.text_source = Pointers.source_for_file_offset(cursor)
            cursor = terminator + 1
        elseif shape == "conditions" then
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
        elseif shape == "loop" then
            -- scriptOpCodeLoop (bank00 $332F) reads the repeat count through
            -- getNextScriptInstruction, then `inc HL` ($3335) advances past one further byte before
            -- it pushes the loop pointer, so the body starts two bytes after the count. Both bytes
            -- are consumed here; `skipped` records the one the source steps over.
            local count, err = read_byte(rom, cursor, limit, "sLOOP count")
            if not count then return failure(err) end
            local skipped
            skipped, err = read_byte(rom, cursor + 1, limit, "sLOOP padding")
            if not skipped then return failure(err) end
            cursor = cursor + 2
            instruction.operand, instruction.skipped = count, skipped
        elseif shape == "room_tile" then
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
        elseif shape == "room_load" then
            -- B = map and C = room at 00:11B7/00:11CE; drawRoomFromMap 01:4387 splits the room byte into
            -- x (high nibble) and y (low nibble); the final setup reads tile x then tile y.
            local operands = {}
            for index, label in ipairs({ "map", "room", "tile x", "tile y" }) do
                local value, err = read_byte(rom, cursor + index - 1, limit, "sLOAD_ROOM " .. label)
                if not value then return failure(err) end
                operands[index] = value
            end
            cursor = cursor + 4
            instruction.map, instruction.room = operands[1], operands[2]
            instruction.room_x, instruction.room_y = math.floor(operands[2] / 0x10), operands[2] % 0x10
            instruction.tile_x, instruction.tile_y = operands[3], operands[4]
        elseif shape == "special_effect" then
            -- specialEffectInit (bank00 $0ece) reads A = effect frame, then E = column, then D = row.
            local effect, err = read_byte(rom, cursor, limit, "sCREATE_EFFECT frame")
            if not effect then return failure(err) end
            local x
            x, err = read_byte(rom, cursor + 1, limit, "sCREATE_EFFECT column")
            if not x then return failure(err) end
            local y
            y, err = read_byte(rom, cursor + 2, limit, "sCREATE_EFFECT row")
            if not y then return failure(err) end
            cursor = cursor + 3
            instruction.effect, instruction.x, instruction.y = effect, x, y
        elseif shape == "npc_movement" then
            -- No operand bytes: every handler in this family is six instructions that read nothing
            -- from the script pointer. The row number, the follower's branch and the action byte are
            -- the handler's own constants, carried here because the runner hands them to the movement
            -- owner.
            instruction.npc = entry.npc_row
            instruction.follower = entry.follower == true
            instruction.behavior = entry.behavior
        elseif shape == "pair" or shape == "npc_position" or shape == "script_index" then
            local first, err = read_byte(rom, cursor, limit, name .. " first operand")
            if not first then return failure(err) end
            local second
            second, err = read_byte(rom, cursor + 1, limit, name .. " second operand")
            if not second then return failure(err) end
            cursor = cursor + 2
            instruction.x, instruction.y = first, second
            instruction.npc, instruction.follower = entry.npc_row, entry.follower
            -- writeCallScriptHLAtBC 00:392F: D then E, a script index high byte first.
            if shape == "script_index" then instruction.script_index = first * 0x100 + second end
        elseif shape == "u16le" then
            -- Every 16-bit script operand is read low byte first: sGIVE_MONEY and sTAKE_MONEY both
            -- load `E, [HL]` then `D, [HL]` (bank00 $3A47, $3A6A), as does sGIVE_XP ($3A05).
            local low, err = read_byte(rom, cursor, limit, name .. " low byte")
            if not low then return failure(err) end
            local high
            high, err = read_byte(rom, cursor + 1, limit, name .. " high byte")
            if not high then return failure(err) end
            cursor = cursor + 2
            instruction.operand = low + high * 0x100
        elseif shape == "u8" then
            local operand, err = read_byte(rom, cursor, limit, name .. " operand")
            if not operand then return failure(err) end
            cursor = cursor + 1
            instruction.operand = operand
        end
        instruction.next = cursor
        instructions[#instructions + 1] = instruction
        if name == "loop" then
            open_loops = open_loops + 1
        elseif name == "end" and open_loops > 0 then
            open_loops = open_loops - 1
        elseif name == "end" then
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
    local offsets, expected, open_loops = {}, program.start, 0
    for index, instruction in ipairs(program.instructions) do
        if type(instruction) ~= "table" or instruction.at ~= expected
            or type(instruction.next) ~= "number" or instruction.next <= instruction.at
            or instruction.next - program.start > Program.MAX_BYTES then
            return failure(string.format("room story instruction %d has invalid source offsets", index))
        end
        if type(instruction.source) ~= "table" or instruction.source.rom_offset ~= instruction.at then
            return failure("room story instruction source metadata disagrees with its offset")
        end
        if not valid_byte(instruction.opcode) or OP[instruction.opcode] == nil
            or OP[instruction.opcode].name ~= instruction.op
            or OP[instruction.opcode].handler ~= instruction.handler then
            return failure(string.format("room story instruction %d does not name the guest handler"
                .. " its dispatch-table entry points at", index))
        end
        local shape = Program.SHAPES[instruction.op]
        if shape == nil then
            return failure("room story contains an unknown decoded operation '" .. tostring(instruction.op) .. "'")
        end
        local size = instruction.next - instruction.at
        if instruction.op == "end" then
            if size ~= 1 or (open_loops == 0) ~= (index == #program.instructions) and not program.unsupported
                or open_loops == 0 and program.unsupported then
                return failure("room story end must close a loop or be the final one-byte instruction")
            end
            open_loops = math.max(0, open_loops - 1)
        elseif instruction.op == "call" then
            if size ~= 3 or type(instruction.target_source) ~= "table"
                or type(instruction.target_source.rom_offset) ~= "number" then
                return failure("room story call has no source target")
            end
        elseif instruction.op == "message" then
            -- The opcode byte, the zero-terminated text, and the terminator itself.
            if type(instruction.bytes) ~= "string" or size ~= #instruction.bytes + 2 then
                return failure("room story message has no byte payload")
            end
        elseif shape == "conditions" then
            if type(instruction.conditions) ~= "table" or #instruction.conditions == 0
                or size ~= #instruction.conditions + 3 then
                return failure("room story condition has invalid conditions or size")
            end
            for _, condition in ipairs(instruction.conditions) do
                if not valid_byte(condition) or condition == 0 then
                    return failure("room story condition contains an invalid byte")
                end
            end
        elseif instruction.op == "else" then
            if size ~= 2 then
                return failure("room story else has invalid size")
            end
        elseif instruction.op == "loop" then
            if size ~= 3 or not valid_byte(instruction.operand)
                or not valid_byte(instruction.skipped) then
                return failure("room story loop has invalid count, padding or size")
            end
            open_loops = open_loops + 1
        elseif instruction.op == "set_room_tile" then
            if size ~= 4 or not valid_byte(instruction.tile)
                or not valid_byte(instruction.x) or not valid_byte(instruction.y) then
                return failure("room story room-tile instruction has invalid size or bytes")
            end
        elseif shape == "room_load" then
            if size ~= 5 or not valid_byte(instruction.map) or not valid_byte(instruction.room)
                or not valid_byte(instruction.tile_x) or not valid_byte(instruction.tile_y)
                or instruction.room_x ~= math.floor(instruction.room / 0x10)
                or instruction.room_y ~= instruction.room % 0x10 then
                return failure("room story room-load instruction has invalid size or bytes")
            end
        elseif shape == "special_effect" then
            if size ~= 4 or not valid_byte(instruction.effect)
                or not valid_byte(instruction.x) or not valid_byte(instruction.y) then
                return failure("room story special-effect instruction has invalid size or bytes")
            end
        elseif shape == "npc_movement" then
            if size ~= 1 or not valid_byte(instruction.npc) or instruction.npc > 7 then
                return failure("room story NPC movement instruction has no valid runtime row")
            end
            if type(instruction.follower) ~= "boolean" then
                return failure("room story NPC movement instruction does not say whether it came " ..
                    "from the follower's row")
            end
            if OP[instruction.opcode].behavior ~= nil
                and (not valid_byte(instruction.behavior)
                    or OP[instruction.opcode].behavior ~= instruction.behavior) then
                return failure("room story NPC movement instruction disagrees with its handler's "
                    .. "action byte")
            end
        elseif shape == "pair" or shape == "npc_position" or shape == "script_index" then
            if size ~= 3 or not valid_byte(instruction.x) or not valid_byte(instruction.y) then
                return failure("room story two-operand instruction has invalid size or bytes")
            end
        elseif shape == "u8" then
            if size ~= 2 or not valid_byte(instruction.operand) then
                return failure("room story operand instruction has invalid size or byte")
            end
        elseif shape == "u16le" then
            if size ~= 3 or type(instruction.operand) ~= "number" or instruction.operand ~= math.floor(instruction.operand)
                or instruction.operand < 0 or instruction.operand > 0xFFFF then
                return failure("room story 16-bit operand instruction has invalid size or value")
            end
        elseif shape ~= "none" then
            return failure("room story instruction " .. instruction.op .. " has an unsupported shape")
        elseif size ~= 1 then
            return failure("room story " .. instruction.op .. " must be a one-byte instruction")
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
    -- A branch target must land on an instruction boundary this program decoded. A target at or after
    -- the first byte the program did NOT decode is a different case: the guest's script bytes are one
    -- shared stream, so a condition may jump into a tail this program leaves to the unported opcodes or
    -- past its own `end` into the next script. Those bytes belong to whichever program decodes them,
    -- and refusing a program for naming one would lose a script the guest runs.
    local first_undecoded = program.unsupported and program.unsupported.at
        or program.instructions[#program.instructions].next
    for _, instruction in ipairs(program.instructions) do
        if instruction.op == "else" or instruction.op == "if_flags" or instruction.op == "if_equipped"
            or instruction.op == "if_inventory"
            or instruction.op == "if_triggered_on" or instruction.op == "if_triggered_off" then
            local target = instruction.jump
            local opaque_target = type(target) == "number" and target >= first_undecoded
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