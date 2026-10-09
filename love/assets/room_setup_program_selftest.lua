local Program = require("love.assets.room_setup_program")
local Scripts = require("love.assets.room_scripts")

local Selftest = {}

local function instruction_at(program, relative)
    for _, instruction in ipairs(program.instructions) do
        if instruction.at == program.start + relative then return instruction end
    end
    error(string.format("fixture instruction at +$%x was not decoded", relative))
end

function Selftest.run(rom)
    local bytes = string.char(0xDB, 0x78, 0x08, 0x87, 0x00, 0x10, 0xFC, 0x03,
        0x08, 0x8D, 0x00, 0x06, 0xFD, 0x00, 0xFD, 0x01, 0x01, 0x04,
        0xFD, 0x02, 0xFD, 0x02, 0x00)
    local start = 19
    local decoded = Program.decode(string.rep("\0", start) .. bytes, start)
    assert(decoded.ok and decoded.program and #decoded.program.instructions == 10)
    local program = decoded.program
    assert(Program.validate(program).ok and program.start == start)
    assert(instruction_at(program, 0).op == "clear_flag"
        and instruction_at(program, 0).index == 0x78
        and instruction_at(program, 0).next == start + 2)
    assert(instruction_at(program, 2).op == "if_flags"
        and instruction_at(program, 2).conditions[1] == 0x87
        and instruction_at(program, 2).jump == start + 22)
    assert(instruction_at(program, 8).conditions[1] == 0x8D
        and instruction_at(program, 8).jump == start + 18)
    assert(instruction_at(program, 16).op == "else"
        and instruction_at(program, 16).jump == start + 22)
    assert(instruction_at(program, 6).table_index == 3
        and instruction_at(program, 20).column == 2
        and instruction_at(program, 22).op == "end")

    local mutation = assert(Program.decode(string.char(0xDA, 0x7F, 0xDB, 0x00, 0x00), 0).program)
    assert(mutation.instructions[1].op == "set_flag" and mutation.instructions[1].index == 0x7F
        and mutation.instructions[2].op == "clear_flag" and mutation.instructions[2].index == 0)
    local unsupported = Program.decode(string.char(0xFC, 1, 0xF8, 0), 0)
    assert(unsupported.ok and unsupported.program and Program.validate(unsupported.program).ok
        and unsupported.program.instructions[1].table_index == 1
        and unsupported.unsupported.opcode == 0xF8 and unsupported.unsupported.at == 2)
    assert(not Program.decode(string.char(0x08, 0x87, 0, 1, 0xFC, 0, 0), 0).ok,
        "branch into an operand must fail")
    assert(not Program.decode(string.char(0x08, 0x87, 0, 8, 0xFC, 0, 0), 0).ok,
        "branch beyond the terminating end must fail")
    assert(not Program.decode(string.char(0x08, 0x87), 0).ok,
        "truncated condition lists must fail")
    assert(not Program.decode(string.char(0x08, 0, 0, 0), 0).ok,
        "empty condition lists must fail")
    assert(not Program.decode(string.char(0xDA, 0x80, 0), 0).ok,
        "flag index above 127 must fail")
    assert(not Program.decode(string.char(0xFC, 109, 0), 0).ok,
        "NPC table index outside the source table must fail")
    assert(not Program.decode(string.char(0xFD, 3, 0), 0).ok,
        "NPC column outside 0..2 must fail")
    assert(not Program.decode(string.rep(string.char(0xDA, 1), Program.MAX_INSTRUCTIONS) .. "\0", 0).ok,
        "instruction count must be bounded")
    assert(not Program.decode(string.char(0x08) .. string.rep(string.char(0x87), Program.MAX_BYTES), 0).ok,
        "condition-list bytes must be bounded")
    local malformed = { start = start, instructions = {
        { at = start, next = start + 2, op = "else", jump = start + 1 },
        { at = start + 2, next = start + 3, op = "end" },
    } }
    assert(not Program.validate(malformed).ok)

    if rom then
        local rooms, err = Scripts.decode(rom, 0x00)
        assert(rooms, err)
        assert(Scripts.validate(rooms).ok and #rooms.rooms == 256)
        local nested = require("love.assets.room_scripts").record(rooms, { x = 13, z = 10 })
        assert(nested.script_index == 214 and nested.setup_program
            and not nested.unsupported and nested.setup_program.start == nested.script_source.rom_offset)
        assert(instruction_at(nested.setup_program, 0).op == "clear_flag"
            and instruction_at(nested.setup_program, 2).jump == nested.setup_program.start + 22
            and instruction_at(nested.setup_program, 8).jump == nested.setup_program.start + 18
            and instruction_at(nested.setup_program, 16).jump == nested.setup_program.start + 22)
        local story = require("love.assets.room_scripts").record(rooms, { x = 7, z = 3 })
        assert(story.script_index == 1000 and story.setup_program
            and story.unsupported and story.unsupported.opcode == 0xF8
            and story.unsupported.at == story.script_source.rom_offset + 8)
        local mixed = require("love.assets.room_scripts").record(rooms, { x = 9, z = 8 })
        assert(mixed.script_index == 245 and mixed.setup_program and mixed.unsupported
            and mixed.setup_program.instructions[2].table_index == 42,
            "the pre-story NPC setup prefix must not be discarded with its unported suffix")
        local ordinary = require("love.assets.room_scripts").record(rooms, { x = 7, z = 5 })
        assert(ordinary.script_index == 64 and ordinary.setup_program
            and instruction_at(ordinary.setup_program, 4).op == "set_npc_types"
            and instruction_at(ordinary.setup_program, 6).op == "spawn_npc")
        assert(ordinary.exit_script_index == 65 and ordinary.all_enemies_defeated_script_index == 66
            and ordinary.exit_script_source.script_index == 65
            and ordinary.all_enemies_defeated_script_source.script_index == 66,
            "room scripts are contiguous entry, exit, and all-enemies-defeated source families")
    end
    return true
end

return Selftest
