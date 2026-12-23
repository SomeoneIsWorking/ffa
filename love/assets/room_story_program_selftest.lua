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
    local chocobo = Program.decode_set(string.char(0xA0, 0xA1, 0x00), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(chocobo.ok and chocobo.programs[0].instructions[1].op == "player_on_chocobo"
        and chocobo.programs[0].instructions[2].op == "player_on_chocobot")
    local visual = Program.decode_set(string.char(0xBD, 0xBF, 0xFB, 0x00), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(visual.ok and visual.programs[0].instructions[1].op == "fade_to_black"
        and visual.programs[0].instructions[2].op == "flash_screen"
        and visual.programs[0].instructions[3].op == "shake_screen")
    local tile = Program.decode_set(string.char(0xB0, 0x2A, 0x04, 0x05, 0x00), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(tile.ok and tile.programs[0].instructions[1].op == "set_room_tile"
        and tile.programs[0].instructions[1].tile == 0x2A
        and tile.programs[0].instructions[1].x == 4 and tile.programs[0].instructions[1].y == 5)
    -- $82 is scriptOpCodeFullHealDummyFA's second entry and is ported; $ff is the one byte no script
    -- uses as an opcode, so it is what a partial decode has to report.
    local unsupported = Program.decode_set(string.char(0xF8, 1, 0xFF, 0x00), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    })
    assert(unsupported.ok and unsupported.programs[0]
        and unsupported.programs[0].unsupported.opcode == 0xFF
        and unsupported.programs[0].unsupported.at == 2)
    assert(Program.handler_for(0x82) == 0x3947 and Program.handler_for(0xEC) == 0x0E73
        and Program.handler_for(0xED) == 0x0E77 and Program.handler_for(0xFF) == nil,
        "the ported and unported opcode tables have swapped an entry")
    assert(not Program.decode_set(string.char(0x0B, 0, 0, 0), {
        { bank = 13, cpu_address = 0x4000, rom_offset = 0 },
    }).ok, "empty trigger conditions must fail")
    if rom then
        local RoomScripts = require("love.assets.room_scripts")
        local scripts = assert(RoomScripts.decode(rom, 0x00))
        local story = RoomScripts.record(scripts, { x = 7, z = 3 })
        -- script_03e8's prefix hands over at the fall-through 0e:4fb6 and its two branch targets.
        assert(#story.story_entries == 3 and story.story_entries[1].rom_offset == 0x38FB6
            and story.story_entries[2].rom_offset == 0x390AA and story.story_entries[3].rom_offset == 0x390AD)
        assert(story.story_programs[0x38FB6].instructions[1].op == "set_music")
        local has_player_step = false
        local has_chocobo_form = false
        local has_chocobot_form = false
        local has_fade = false
        local has_flash = false
        local has_shake = false
        for _, room_entry in ipairs(scripts.rooms) do
            for _, program in pairs(room_entry.story_programs or {}) do
                for _, instruction in ipairs(program.instructions) do
                    has_player_step = has_player_step or instruction.op == "player_step"
                    has_chocobo_form = has_chocobo_form or instruction.op == "player_on_chocobo"
                    has_chocobot_form = has_chocobot_form or instruction.op == "player_on_chocobot"
                    has_fade = has_fade or instruction.op == "fade_to_black"
                    has_flash = has_flash or instruction.op == "flash_screen"
                    has_shake = has_shake or instruction.op == "shake_screen"
                end
            end
        end
        assert(has_player_step, "real room story corpus no longer exercises player-step decoding")
        assert(has_chocobo_form, "real room story corpus no longer exercises Chocobo-form decoding")
        assert(has_chocobot_form, "real room story corpus no longer exercises Chocobot-form decoding")
        assert(has_fade, "real room story corpus no longer exercises fade decoding")
        assert(has_flash, "real room story corpus no longer exercises flash decoding")
        assert(has_shake, "real room story corpus no longer exercises screen-shake decoding")
    end
    return true
end

return Selftest
