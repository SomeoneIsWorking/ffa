-- What a locked door says (plan 0195). FFA opens one only for a key held in hand. Here an ordinary door asks before it spends a
-- key of the pack, and a door with a key of its own opens for whoever carries that key, or says that it needs one.
local Codes = require("love.assets.ffa_text_codes")
local Opcodes = require("love.assets.room_story_opcodes")

local LockedDoor = {}

LockedDoor.KEY, LockedDoor.BONE_KEY, LockedDoor.BRONZE_KEY = 0x1F, 0x20, 0x21
-- FFA's script of every door that a Key opens.
LockedDoor.KEY_SCRIPT = 0x05
-- textCtrlCodes: open the window, wait for a press, ask Yes / No, close the window; a line break.
local OPEN, WAIT, ASK, CLOSE, BREAK = "\x10", "\x12", "\x13", "\x11", "\x1A"
-- The condition that $0F.7, No's flag, is clear.
local ANSWERED_YES = 0xFF

-- The trigger these doors' scripts ask for: the player's own collision flags, not blinking from a hit.
local WALKED_INTO = 0xC9

local function text(words)
    return (words:gsub(".", function(character)
        if character == "\n" then return BREAK end
        local code = assert(Codes.encode_direct(character), "no letter for " .. character)
        return string.char(code)
    end))
end

LockedDoor.QUESTION = OPEN .. text("Locked.\nUse a Key?") .. ASK .. CLOSE
LockedDoor.REFUSAL = OPEN .. text("Locked. Needs a\nspecial key.") .. WAIT .. CLOSE

-- The port's own programs stand below address 0, where no ROM program can.
local OWN_START = -0x100
local OPCODES = {}
for opcode, entry in pairs(Opcodes.table) do OPCODES[entry.name] = { byte = opcode, handler = entry.handler } end

local function copied(value)
    local copy = {}
    for key, field in pairs(value) do copy[key] = field end
    return copy
end

-- `story` started by a program of these rows instead: each { op, size, fields }.
local function told_by(story, rows)
    local at, instructions, told = OWN_START, {}, copied(story)
    local function source(offset)
        return { rom_offset = offset, bank = story.source.bank, cpu_address = story.source.cpu_address }
    end
    for index, row in ipairs(rows) do
        local instruction = row.fields or {}
        instruction.op, instruction.opcode, instruction.handler = row.op, OPCODES[row.op].byte, OPCODES[row.op].handler
        instruction.at, instruction.next, instruction.source = at, at + row.size, source(at)
        if row.op == "message" then instruction.text_source = source(at + 1) end
        instructions[index], at = instruction, at + row.size
    end
    -- A condition that does not hold goes to the program's last row.
    for _, instruction in ipairs(instructions) do
        if instruction.conditions then instruction.jump = instructions[#instructions].at end
    end
    told.source, told.programs = source(OWN_START), copied(story.programs)
    told.programs[OWN_START] = { source = told.source, start = OWN_START, instructions = instructions }
    return told
end

-- The text's end byte is not part of `bytes`.
local function message(bytes) return { op = "message", size = #bytes + 2, fields = { bytes = bytes } } end

-- An ordinary door's story behind the question; with no key it is FFA's own "Locked."
function LockedDoor.ask(story, inventory)
    if not inventory:contains_item(LockedDoor.KEY) then return story end
    return told_by(story, { message(LockedDoor.QUESTION),
        { op = "if_flags", size = 4, fields = { conditions = { ANSWERED_YES } } },
        { op = "call", size = 3, fields = { target_source = story.source } },
        { op = "end", size = 1 } })
end

-- The key of its own a door's script asks for, if any.
local function own_key(program)
    for _, instruction in ipairs(program.instructions) do
        for _, id in ipairs(instruction.op == "if_equipped" and instruction.conditions or {}) do
            if id == LockedDoor.BONE_KEY or id == LockedDoor.BRONZE_KEY then return id end
        end
    end
    return nil
end

-- A cave's door with a key of its own: without the key it says what is wanted, with it FFA's story opens it.
function LockedDoor.special(story, inventory)
    local program = story.programs[story.source.rom_offset]
    local key = program and own_key(program)
    if not key or inventory:contains_item(key) then return story end
    return told_by(story, {
        { op = "if_triggered_on", size = 4, fields = { conditions = { WALKED_INTO } } },
        message(LockedDoor.REFUSAL), { op = "end", size = 1 } })
end

return LockedDoor
