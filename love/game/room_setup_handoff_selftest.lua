-- The setup prefix hands the entry story the pc the guest's script pointer reaches (issue 0167).
-- Every map-$00 room script is run twice under every assignment of the flags its prefix tests: once
-- through the shipping setup runtime, and once from its first byte through the story runner, which
-- interprets the same bytes as one program. The first pc the runner reaches past the prefix is the
-- guest's; the setup runtime must hand over exactly that pc.
local FlagConditions = require("love.game.script_flag_conditions")
local Program = require("love.assets.room_story_program")
local Runner = require("love.game.room_story_runner")
local Scripts = require("love.assets.room_scripts")
local SetupRuntime = require("love.game.room_setup_runtime")

local Selftest = {}

local function flag_store(assignment)
    local flags = {}
    for index, value in pairs(assignment) do flags[index] = value end
    return {
        get_script_flag = function(_, index) return { ok = true, set = flags[index] == true } end,
        set_script_flag = function(_, index, value)
            flags[index] = value
            return { ok = true }
        end,
    }
end

local function tested_flags(program)
    local seen, flags = {}, {}
    for _, instruction in ipairs(program and program.instructions or {}) do
        for _, condition in ipairs(instruction.conditions or {}) do
            local flag = condition % 0x80
            if not seen[flag] then seen[flag], flags[#flags + 1] = true, flag end
        end
    end
    table.sort(flags)
    return flags
end

-- Every assignment of the flags the room's prefix tests, with the pc the setup runtime hands over.
function Selftest.handoffs(record)
    if not record.setup_program then return { { flags = {}, entry = record.unsupported.at } } end
    local flags, result = tested_flags(record.setup_program), {}
    for mask = 0, 2 ^ #flags - 1 do
        local assignment = {}
        for bit, flag in ipairs(flags) do assignment[flag] = math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 end
        local setup = SetupRuntime.evaluate(record.setup_program, flag_store(assignment))
        assert(setup.ok, setup.error)
        result[#result + 1] = { flags = assignment, entry = setup.story_entry }
    end
    return result
end

-- The guest's pc: the whole script from its first byte, stopped at the first instruction past the
-- prefix. A branch the runner cannot follow is one into bytes the first-byte program left undecoded.
local function guest_entry(rom, record, assignment)
    if not record.setup_program then return record.unsupported.at end
    local decoded = Program.decode_set(rom, { record.script_source })
    assert(decoded.ok, decoded.error)
    local store = flag_store(assignment)
    local effects = { execute = function(_, command)
        if command.op == "if_flags" then return FlagConditions.matches(store, command.conditions, true) end
        -- No setup prefix tests the direction flags 1-4 runScriptByIndex sets.
        if command.op == "set_direction_flags" then return { ok = true } end
        if command.op == "set_flag" or command.op == "clear_flag" then
            return store:set_script_flag(command.index, command.op == "set_flag")
        end
        assert(command.op == "set_npc_types" or command.op == "spawn_npc", "prefix ran " .. command.op)
        return { ok = true }
    end }
    local runner = Runner.new(decoded.programs, effects)
    assert(runner.error == "", runner.error)
    local snapshot = runner:start(record.script_source, { collision_flags = 0xC9, player_facing = 0 })
    for _ = 1, Program.MAX_INSTRUCTIONS do
        assert(snapshot.call_depth == 1, "a setup prefix makes no calls")
        local program = decoded.programs[snapshot.source_key]
        local instruction = program.instructions[snapshot.instruction]
        if not instruction then return program.unsupported.at end
        if instruction.at >= record.unsupported.at then return instruction.at end
        snapshot = runner:tick()
        if not snapshot.ok then
            assert(instruction.jump and snapshot.error:find("target is unavailable", 1, true), snapshot.error)
            return instruction.jump
        end
    end
    error("the room script did not leave its setup prefix")
end

function Selftest.run(rom)
    local scripts = assert(Scripts.decode(rom, 0x00))
    local rooms, assignments, entries = 0, 0, 0
    for index, record in ipairs(scripts.rooms) do
        if record.unsupported then
            rooms = rooms + 1
            local reached = {}
            for _, handoff in ipairs(Selftest.handoffs(record)) do
                local guest = guest_entry(rom, record, handoff.flags)
                assert(handoff.entry == guest, string.format(
                    "room (%d,%d): the setup hands the story $%x, the script reaches $%x",
                    (index - 1) % 16, math.floor((index - 1) / 16), handoff.entry or -1, guest))
                assert(Scripts.entry_story(record, guest).ok)
                reached[guest] = true
                assignments = assignments + 1
            end
            for _, entry in ipairs(record.story_entries) do
                assert(reached[entry.rom_offset], string.format("story entry $%x is never handed over",
                    entry.rom_offset))
                entries = entries + 1
            end
        elseif record.setup_program then
            for _, handoff in ipairs(Selftest.handoffs(record)) do
                assert(handoff.entry == nil, "a complete setup program handed a story over")
            end
        end
    end
    -- room (7,3), script_03e8: wScriptFlags04.2 (34) clear jumps to 0e:50ad past the tower sinking.
    local tower = Scripts.record(scripts, { x = 7, z = 3 })
    local new_game = SetupRuntime.evaluate(tower.setup_program, flag_store({}))
    local sinking = SetupRuntime.evaluate(tower.setup_program, flag_store({ [34] = true }))
    assert(new_game.story_entry == 0x390AD and sinking.story_entry == 0x38FB6,
        "room (7,3) hands over 0e:50ad with flag 04.2 clear and 0e:4fb6 with it set")
    print(string.format("room setup hand-off: %d story rooms x %d flag assignments reach the guest's pc; "
        .. "all %d entries are reachable", rooms, assignments, entries))
    return true
end

return Selftest
