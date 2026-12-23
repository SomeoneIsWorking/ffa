local Pointers = require("love.assets.script_pointers")

local Program = {}
Program.MAX_BYTES = 512
Program.MAX_INSTRUCTIONS = 128

-- The guest's whole opcode universe. scriptOpcodeTable lives at bank $02 $4576 and
-- getScriptOpcodeFunction (bank02 $4567) indexes it with the opcode byte doubled, so there are
-- exactly 256 dispatch entries and no opcode outside them means anything. This is the denominator
-- tools/check_room_script_opcodes.py measures the port against, read out of those ROM bytes.
Program.DISPATCH_BANK = 0x02
Program.DISPATCH_ADDRESS = 0x4576
Program.DISPATCH_ENTRIES = 256

-- One row per opcode this interpreter decodes AND executes. `handler` is the bank $00 CPU address
-- the guest's own dispatch table points that opcode at, and the comment names the disassembly
-- routine. Anything absent from this table is not a guess: the decoder stops there and the runner
-- refuses by name and address, because the alternative -- accepting the byte and skipping its
-- effect -- is a room script that looks like it ran.
--
-- `shape` is the instruction's operand form, taken from the handler's own reads of the script
-- pointer: `getNextScriptInstruction` (bank00 $3727) leaves HL past the opcode byte, so a handler
-- that never reads [HL] consumes nothing and one that reads twice consumes two operand bytes.
local OP = {
    [0x00] = { name = "end", shape = "none", handler = 0x3297 },  -- scriptOpCodeEND, bank00 $3297
    [0x01] = { name = "else", shape = "else", handler = 0x32F3 },  -- scriptOpCodeJR, bank00 $32F3
    [0x02] = { name = "call", shape = "call", handler = 0x32FE },  -- scriptOpCodeCall, bank00 $32FE
    [0x03] = { name = "loop", shape = "loop", handler = 0x332F },  -- scriptOpCodeLoop, bank00 $332F
    [0x04] = { name = "message", shape = "message", handler = 0x333D },  -- scriptOpCodeMsg, bank00 $333D
    [0x08] = { name = "if_flags", shape = "conditions", handler = 0x3370 },  -- scriptOpCodeIfFlags, bank00 $3370
    [0x09] = { name = "if_equipped", shape = "conditions", handler = 0x3390 },  -- scriptOpCodeIfEquiped, bank00 $3390
    [0x0A] = { name = "if_inventory", shape = "conditions", handler = 0x33B0 },  -- scriptOpCodeIfInventory, bank00 $33B0
    [0x0B] = { name = "if_triggered_on", shape = "conditions", handler = 0x344E },  -- scriptOpCodeIfTriggeredOnBy, bank00 $344E
    [0x0C] = { name = "if_triggered_off", shape = "conditions", handler = 0x345B },  -- scriptOpCodeIfTriggeredOffBy, bank00 $345B
    -- scriptOpCodeFullHealDummyFA, bank00 $3947. The dispatch table points 27 opcodes at this one
    -- routine: $12/$13, $22/$23 ... $72/$73 (the two slots each NPC row leaves where a walk-speed
    -- pair used to be), $82/$83, $8c/$8d/$8e, $92/$93, $c0, $f1/$f2, $f5, $f7 and $fa.
    [0x12] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x13] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x22] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x23] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x32] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x33] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x42] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x43] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x52] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x53] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x62] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x63] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x72] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x73] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x80] = { name = "player_step", shape = "none", handler = 0x15A4 },  -- scriptOpCodePlayerStepForward, bank00 $15A4
    [0x82] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x83] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x8C] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x8D] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x8E] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x92] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x93] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xA0] = { name = "player_on_chocobo", shape = "none", handler = 0x0194 },  -- scriptOpCodePlayerOnChocobo, bank00 $0194
    [0xA1] = { name = "player_on_chocobot", shape = "none", handler = 0x01A3 },  -- scriptOpCodePlayerOnChocobot, bank00 $01A3
    [0xAB] = { name = "clear_room_history", shape = "none", handler = 0x0D83 },  -- scriptOpCodeClearRoomHistory, bank00 $0D83
    [0xB0] = { name = "set_room_tile", shape = "room_tile", handler = 0x0F1E },  -- scriptOpCodeSetRoomTile, bank00 $0F1E
    [0xBA] = { name = "special_effect", shape = "special_effect", handler = 0x0EB2 },  -- scriptOpCodeCreateEffect, bank00 $0EB2
    [0xBC] = { name = "fade_to_normal", shape = "none", handler = 0x10DC },  -- scriptOpCodeFadeToNormal, bank00 $10DC
    [0xBD] = { name = "fade_to_black", shape = "none", handler = 0x1046 },  -- scriptOpCodeFadeToBlack, bank00 $1046
    [0xBF] = { name = "flash_screen", shape = "none", handler = 0x0FE0 },  -- scriptOpCodeFlashScreen, bank00 $0FE0
    [0xC0] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xC1] = { name = "full_mana", shape = "none", handler = 0x3960 },  -- scriptOpCodeFullMana, bank00 $3960
    [0xC2] = { name = "clear_status", shape = "u8", handler = 0x3979 },  -- scriptOpCodeClearStatus, bank00 $3979
    [0xC3] = { name = "alt_nop", shape = "none", handler = 0x3A01 },  -- scriptOpCodeAltNOP, bank00 $3A01
    [0xC4] = { name = "give_status", shape = "u8", handler = 0x399B },  -- scriptOpCodeGiveStatus, bank00 $399B
    [0xC5] = { name = "set_location_flags", shape = "u8", handler = 0x3B66 },  -- scriptOpCodeSetLocationFlags, bank00 $3B66
    [0xC7] = { name = "rng", shape = "none", handler = 0x39B2 },  -- scriptOpCodeRNG, bank00 $39B2
    [0xCC] = { name = "halt", shape = "none", handler = 0x3A9B },  -- scriptOpCodeHalt, bank00 $3A9B
    [0xD0] = { name = "give_money", shape = "u16le", handler = 0x3A47 },  -- scriptOpCodeGiveMoney, bank00 $3A47
    [0xD1] = { name = "take_money", shape = "u16le", handler = 0x3A6A },  -- scriptOpCodeTakeMoney, bank00 $3A6A
    [0xD2] = { name = "give_xp", shape = "u16le", handler = 0x3A05 },  -- scriptOpCodeGiveXP, bank00 $3A05
    [0xD4] = { name = "give_item", shape = "u8", handler = 0x3AA0 },  -- scriptOpCodeGiveItem, bank00 $3AA0
    [0xD5] = { name = "remove_item", shape = "u8", handler = 0x3B2F },  -- scriptOpCodeRemoveItemFromInventory, bank00 $3B2F
    [0xD6] = { name = "give_magic", shape = "u8", handler = 0x3AB2 },  -- scriptOpCodeGiveMagic, bank00 $3AB2
    [0xD7] = { name = "remove_magic", shape = "u8", handler = 0x3B3A },  -- scriptOpCodeRemoveMagicFromInventory, bank00 $3B3A
    [0xD8] = { name = "give_equipment", shape = "u8", handler = 0x3AC4 },  -- scriptOpCodeGiveEquipment, bank00 $3AC4
    [0xD9] = { name = "remove_equipment", shape = "u8", handler = 0x3B45 },  -- scriptOpCodeRemoveEquipmentFromInventory, bank00 $3B45
    [0xDA] = { name = "set_flag", shape = "u8", handler = 0x3BD0 },  -- scriptOpCodeSetFlag, bank00 $3BD0
    [0xDB] = { name = "clear_flag", shape = "u8", handler = 0x3BDA },  -- scriptOpCodeClearFlag, bank00 $3BDA
    [0xE0] = { name = "open_north_door", shape = "none", handler = 0x0FB4 },  -- scriptOpCodeOpenNorthDoor, bank00 $0FB4
    [0xE1] = { name = "close_north_door", shape = "none", handler = 0x0FBF },  -- scriptOpCodeCloseNorthDoor, bank00 $0FBF
    [0xE2] = { name = "open_south_door", shape = "none", handler = 0x0FCA },  -- scriptOpCodeOpenSouthDoor, bank00 $0FCA
    [0xE3] = { name = "close_south_door", shape = "none", handler = 0x0FD5 },  -- scriptOpCodeCloseSouthDoor, bank00 $0FD5
    [0xE4] = { name = "open_east_door", shape = "none", handler = 0x0F88 },  -- scriptOpCodeOpenEastDoor, bank00 $0F88
    [0xE5] = { name = "close_east_door", shape = "none", handler = 0x0F93 },  -- scriptOpCodeCloseEastDoor, bank00 $0F93
    [0xE6] = { name = "open_west_door", shape = "none", handler = 0x0F9E },  -- scriptOpCodeOpenWestDoor, bank00 $0F9E
    [0xE7] = { name = "close_west_door", shape = "none", handler = 0x0FA9 },  -- scriptOpCodeCloseWestDoor, bank00 $0FA9
    [0xEC] = { name = "run_room_script", shape = "none", handler = 0x0E73 },  -- scriptOpCodeRunRoomScript, bank00 $0E73
    [0xF0] = { name = "delay", shape = "u8", handler = 0x3BF9 },  -- scriptOpCodeDelay, bank00 $3BF9
    [0xF3] = { name = "load_room_instant", shape = "room_load", handler = 0x11CE },  -- scriptOpCodeLoadRoomInstant, bank00 $11CE
    [0xF4] = { name = "load_room", shape = "room_load", handler = 0x11B7 },  -- scriptOpCodeLoadRoom, bank00 $11B7
    [0xF1] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xF2] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xF5] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xF6] = { name = "open_shop", shape = "u8", handler = 0x3C97 },  -- scriptOpCodeOpenShop, bank00 $3C97
    [0xF7] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xF8] = { name = "set_music", shape = "u8", handler = 0x119B },  -- scriptOpCodeSetMusic, bank00 $119B
    [0xF9] = { name = "sound_effect", shape = "u8", handler = 0x1194 },  -- scriptOpCodeSFX, bank00 $1194
    [0xFA] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xFB] = { name = "shake_screen", shape = "none", handler = 0x0E8C },  -- scriptOpCodeShakeScreen, bank00 $0E8C
    [0xFC] = { name = "set_npc_types", shape = "u8", handler = 0x27F9 },  -- scriptOpCodeSetNPCTypes, bank00 $27F9
    [0xFD] = { name = "spawn_npc", shape = "u8", handler = 0x2820 },  -- scriptOpCodeSpawnNPC, bank00 $2820
}

-- The NPC script-movement families. The guest spells one block out eight times over -- once per NPC
-- row for objects 7..13 (scriptOpCodeNpc1..7) and once for the follower -- and every handler is the
-- same six instructions: `call checkForFollower / add A, row / ld C, A / ld A, behavior / call
-- scriptObjectBehaviorMove / ret`. So the row base and the operation offset are all that differ, and
-- both are stated here once instead of eighty times.
--
-- `handler` is the guest's own handler, checked against bank02 $4576 by
-- tools/check_room_script_opcodes.py; `behavior` is the byte the handler loads into A and
-- scriptObjectBehaviorMove ($2879) hands to bank03 objectBehaviorMove ($4B70), which stores it in the
-- NPC's runtime record. `npc` is the row number the handler adds to checkForFollower's answer, so a
-- mounted follower shifts it up one record exactly as bank00 $125F does.
--
-- `slot` is the offset within the row's opcode block: the guest leaves $x2/$x3 for
-- scriptOpCodeFullHealDummyFA and $xC-$xF for scriptOpCodeNOP, which is why a row's movement opcodes
-- are $10, $11, $16, $17, $18, $1A and $1B rather than nine consecutive bytes. The handler offsets are
-- the guest's own: NPC row N's block starts at $125C + (N - 1) * $74, so
-- scriptOpCodeNpc1StepForward is $125C and scriptOpCodeNpc7WalkSpeedDefault is $157C.
--
-- The tenth operation, set-position, is NOT in this table. scriptNpcSetPosition ($123E) decodes
-- exactly -- two one-based tile operands -- but the placement it performs lives in updateNpcPosition
-- (03:4AF9), which no LÖVE owner reproduces, so those eight opcodes stay unported and refuse by name
-- rather than appearing here as a movement this interpreter cannot make.
local MOVEMENT_ROW_STRIDE = 0x74
local MOVEMENT_OPERATIONS = {
    { slot = 0x00, offset = 0x00, follower_offset = 0x00, name = "npc_step_forward", behavior = 0x04 },
    { slot = 0x01, offset = 0x0C, follower_offset = 0x0D, name = "npc_step_backward", behavior = 0x05 },
    { slot = 0x06, offset = 0x18, follower_offset = 0x1A, name = "npc_face_right", behavior = 0x1C },
    { slot = 0x07, offset = 0x24, follower_offset = 0x27, name = "npc_face_left", behavior = 0x1D },
    { slot = 0x04, offset = 0x30, follower_offset = 0x34, name = "npc_face_up", behavior = 0x1E },
    { slot = 0x05, offset = 0x3C, follower_offset = 0x41, name = "npc_face_down", behavior = 0x1F },
    { slot = 0x08, offset = 0x48, follower_offset = 0x4E, name = "npc_delete" },
    { slot = 0x0A, offset = 0x5C, follower_offset = 0x6E, name = "npc_walk_speed_4", behavior = 0x0E },
    { slot = 0x0B, offset = 0x68, follower_offset = 0x7B, name = "npc_walk_speed_default",
        behavior = 0x0F },
}

-- No handler in this family reads a byte from the script pointer, so a decoded movement instruction is
-- exactly its opcode byte and `shape` is one shape for all of them.
--
-- `npc_row` is the row number the handler adds to checkForFollower's answer, so 0 is NPC 1 and 6 is
-- NPC 7. The follower's row loads C with $00 in place of an `add A, row`, so its row number is also 0
-- -- the guest really does send both it and NPC 1 to the same record -- and `follower` is what tells
-- the two apart, because the follower's handlers branch to noFollower while the NPC rows do not.
for _, operation in ipairs(MOVEMENT_OPERATIONS) do
    for row = 0, 6 do
        OP[0x10 + row * 0x10 + operation.slot] = {
            name = operation.name,
            shape = "npc_movement",
            handler = 0x125C + row * MOVEMENT_ROW_STRIDE + operation.offset,
            npc_row = row,
            follower = false,
            behavior = operation.behavior,
        }
    end
    -- The follower row is $90-$9B with its handlers at $1606-$168D: the same six instructions, with
    -- `ld C, $00` where the NPC rows add their row number and a `jr NZ, noFollower` in front of every
    -- operation but set-position, which steps over its two operands when there is no follower.
    OP[0x90 + operation.slot] = {
        name = operation.name,
        shape = "npc_movement",
        handler = 0x1606 + operation.follower_offset,
        npc_row = 0,
        follower = true,
        behavior = operation.behavior,
    }
end

-- scriptOpCodeNOP, bank00 $3f01: `call getNextScriptInstruction` and nothing else. The dispatch
-- table points 48 opcodes at it -- the gaps each NPC row leaves where a second walk-speed pair used
-- to be, plus a handful of spare slots -- so a script that reaches one of those slots runs on in
-- the guest. Refusing here would stop a script the game itself walks straight through, which is the
-- opposite of failing loudly: it would fail on an operation the guest defines as doing nothing.
for _, opcode in ipairs({
    0x05, 0x06, 0x07, 0x0D, 0x0E, 0x0F, 0x1C, 0x1D, 0x1E, 0x1F,
    0x2C, 0x2D, 0x2E, 0x2F, 0x3C, 0x3D, 0x3E, 0x3F, 0x4C, 0x4D,
    0x4E, 0x4F, 0x5C, 0x5D, 0x5E, 0x5F, 0x6C, 0x6D, 0x6E, 0x6F,
    0x7C, 0x7D, 0x7E, 0x7F, 0x9E, 0x9F, 0xA7, 0xA8, 0xB1, 0xB2,
    0xB3, 0xB4, 0xB5, 0xBB, 0xCD, 0xCE, 0xCF, 0xDF,
}) do
    OP[opcode] = { name = "nop", shape = "none", handler = 0x3F01 }
end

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
            return failure("room story exceeds the 128-instruction bound")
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