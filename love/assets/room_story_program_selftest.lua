local Program = require("love.assets.room_story_program")
local Selftest = {}

function Selftest.run(rom)
    local bytes = string.char(0x0B, 0xC9, 0x00, 0x00, 0xF8, 0x07, 0xF0, 0x04,
        0xF9, 0x02, 0x04, 0x10, 0x00, 0x00)
    local decoded = Program.decode_set(string.rep("\0", 32) .. bytes, {
        { bank = 13, cpu_address = 0x4020, rom_offset = 32 },
    })
    local program = assert(decoded.programs[32])
    assert(Program.validate(program).ok and #program.instructions == 6)
    assert(program.instructions[1].op == "if_triggered_on"
        and program.instructions[1].conditions[1] == 0xC9 and program.instructions[1].jump == 36)
    assert(program.instructions[2].op == "set_music" and program.instructions[2].operand == 7)
    assert(program.instructions[3].op == "delay" and program.instructions[3].operand == 4)
    assert(program.instructions[4].op == "sound_effect" and program.instructions[4].operand == 2)
    assert(program.instructions[5].op == "message" and program.instructions[5].bytes == string.char(0x10))
    assert(program.instructions[6].op == "end")
    local status = Program.decode_set(string.char(0xC2, 0x1F, 0x00), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(status.ok and status.programs[0].instructions[1].op == "clear_status"
        and status.programs[0].instructions[1].operand == 0x1F)
    local spawn = Program.decode_set(string.char(0xFC, 0x07, 0xFD, 0x02, 0x00), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(spawn.ok and spawn.programs[0].instructions[1].op == "set_npc_types"
        and spawn.programs[0].instructions[1].operand == 7
        and spawn.programs[0].instructions[2].op == "spawn_npc"
        and spawn.programs[0].instructions[2].operand == 2)
    local chocobo = Program.decode_set(string.char(0xA0, 0x00), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(chocobo.ok and chocobo.programs[0].instructions[1].op == "player_on_chocobo")
    local tile = Program.decode_set(string.char(0xB0, 0x2A, 0x04, 0x05, 0x00), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(tile.ok and tile.programs[0].instructions[1].op == "set_room_tile"
        and tile.programs[0].instructions[1].tile == 0x2A
        and tile.programs[0].instructions[1].x == 4 and tile.programs[0].instructions[1].y == 5)
    local unsupported = Program.decode_set(string.char(0xF8, 1, 0x82), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(unsupported.ok and unsupported.programs[0]
        and unsupported.programs[0].unsupported.opcode == 0x82)
    assert(not Program.decode_set(string.char(0x0B, 0, 0, 0), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    }).ok, "empty trigger conditions must fail")
    if rom then
        local scripts = assert(require("love.assets.map00_room_scripts").decode(rom))
        local story = scripts.rooms[3 * 16 + 7 + 1]
        assert(story.story_source and story.story_programs and story.story_programs[story.story_source.rom_offset])
        assert(story.story_programs[story.story_source.rom_offset].instructions[1].op == "set_music")
        local has_player_step = false
        local has_chocobo_form = false
        for _, program in pairs(story.story_programs) do
            for _, instruction in ipairs(program.instructions) do
                has_player_step = has_player_step or instruction.op == "player_step"
                has_chocobo_form = has_chocobo_form or instruction.op == "player_on_chocobo"
            end
        end
        assert(has_player_step, "real room story corpus no longer exercises player-step decoding")
        assert(has_chocobo_form, "real room story corpus no longer exercises Chocobo-form decoding")
    end
    return true
end

return Selftest
