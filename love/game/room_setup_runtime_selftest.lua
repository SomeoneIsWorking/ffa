local Runtime = require("love.game.room_setup_runtime")
local Program = require("love.assets.room_setup_program")

local Selftest = {}

local function flags(values)
    return {
        values = values,
        get_script_flag = function(self, index)
            return { ok = true, set = self.values[index] == true }
        end,
        set_script_flag = function(self, index, value)
            self.values[index] = value
            return { ok = true }
        end,
    }
end

local function nested_setup()
    return { start = 0, instructions = {
        { at = 0, next = 2, op = "clear_flag", index = 120 },
        { at = 2, next = 6, op = "if_flags", conditions = { 0x87 }, jump = 22 },
        { at = 6, next = 8, op = "set_npc_types", table_index = 3 },
        { at = 8, next = 12, op = "if_flags", conditions = { 0x8D }, jump = 18 },
        { at = 12, next = 14, op = "spawn_npc", column = 0 },
        { at = 14, next = 16, op = "spawn_npc", column = 1 },
        { at = 16, next = 18, op = "else", jump = 22 },
        { at = 18, next = 20, op = "spawn_npc", column = 2 },
        { at = 20, next = 22, op = "spawn_npc", column = 2 },
        { at = 22, next = 23, op = "end" },
    } }
end

function Selftest.run()
    local program = nested_setup()
    local fresh = flags({ [120] = true })
    local front = Runtime.evaluate(program, fresh)
    assert(front.ok and front.active and front.table_index == 3
        and #front.spawn_columns == 2 and front.spawn_columns[1] == 0
        and front.spawn_columns[2] == 1 and fresh.values[120] == true,
        "the true path must stage flag effects without committing before room construction")
    assert(Runtime.commit(front.flag_writes, fresh).ok and fresh.values[120] == false)

    local other = flags({ [13] = true, [120] = true })
    local rear = Runtime.evaluate(program, other)
    assert(rear.ok and rear.active and rear.spawn_columns[1] == 2 and rear.spawn_columns[2] == 2,
        "the nested false path must jump past the source sELSE to its two alternate spawns")

    local gone = Runtime.evaluate(program, flags({ [7] = true, [120] = true }))
    assert(gone.ok and not gone.active and #gone.spawn_columns == 0 and #gone.flag_writes == 1,
        "the outer false path must still retain the unconditional flag clear")

    local prefix = Program.decode(string.char(0x08, 0x87, 0, 6, 0xFC, 42,
        0xFD, 0, 0xF8, 0, 0), 0)
    assert(prefix.ok and prefix.program and prefix.unsupported)
    local retained = Runtime.evaluate(prefix.program, flags({}))
    assert(retained.ok and retained.active and retained.table_index == 42
        and retained.spawn_columns[1] == 0 and retained.unsupported.opcode == 0xF8
        and retained.story_entry == 8,
        "a source NPC setup preceding an unported story opcode must still execute")
    local bypassed = Runtime.evaluate(prefix.program, flags({ [7] = true }))
    assert(bypassed.ok and not bypassed.active and bypassed.unsupported,
        "a source branch around the unported suffix must not manufacture NPCs")
    assert(bypassed.story_entry == 10, "the story starts where the branch lands, not at the prefix boundary")
    local entries = Program.story_entries(prefix.program, prefix.unsupported)
    assert(#entries == 2 and entries[1] == 8 and entries[2] == 10,
        "the hand-off pcs are the fall-through boundary and the branch target past it")

    local broken = Runtime.evaluate({ start = 0, instructions = {
        { at = 0, next = 2, op = "else", jump = 19 },
        { at = 2, next = 3, op = "end" },
    } }, fresh)
    assert(not broken.ok and broken.error:find("outside decoded instructions", 1, true))
    assert(not Runtime.evaluate({ start = 0, instructions = {
        { at = 0, next = 1, op = "spawn_npc", column = 0 },
        { at = 1, next = 2, op = "end" },
    } }, fresh).ok)

    local commit_flags = flags({ [1] = false, [2] = true })
    local setter = commit_flags.set_script_flag
    commit_flags.set_script_flag = function(self, index, value)
        if index == 2 then return { ok = false, error = "injected failure" } end
        return setter(self, index, value)
    end
    local refused = Runtime.commit({ { index = 1, value = true }, { index = 2, value = false } }, commit_flags)
    assert(not refused.ok and commit_flags.values[1] == false and commit_flags.values[2] == true,
        "a failed room flag transaction must restore the earlier write")
    return true
end

return Selftest
