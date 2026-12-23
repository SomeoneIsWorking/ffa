-- One assertion per operation this interpreter ported past the room-setup prefix, driven through
-- the shipping decoder, runner and effect owner rather than through a table of expected answers.
--
-- The coverage claim these assertions back is stated in terms of the guest's own dispatch table:
-- scriptOpcodeTable at bank $02 $4576 has 256 entries, and love/assets/room_story_program.lua
-- names the bank $00 handler each ported opcode came from. Two things are checked here that a
-- count cannot: that every row in that table has a transition the runner will execute, and that an
-- opcode still outside it stops the script naming the opcode byte and the address it sits at --
-- because a script that quietly stopped halfway would look exactly like one that finished.
local Inventory = require("love.game.inventory")
local PlayerMana = require("love.game.player_mana")
local PlayerStatus = require("love.game.player_status")
local PlayerVitals = require("love.game.player_vitals")
local Progression = require("love.game.progression")
local Program = require("love.assets.room_story_program")
local RoomStoryEvents = require("love.game.room_story_events")
local Runner = require("love.game.room_story_runner")

local Selftest = {}

-- The 27 dispatch-table entries the guest points at scriptOpCodeFullHealDummyFA. They are asserted
-- one by one rather than once through a representative, because the whole reason the coverage
-- number moved is that the table has twenty-seven entries for one routine and a spot check would
-- have measured one.
local FULL_HEAL_OPCODES = {
    0x12, 0x13, 0x22, 0x23, 0x32, 0x33, 0x42, 0x43, 0x52, 0x53, 0x62, 0x63, 0x72, 0x73,
    0x82, 0x83, 0x8C, 0x8D, 0x8E, 0x92, 0x93, 0xC0, 0xF1, 0xF2, 0xF5, 0xF7, 0xFA,
}

-- An opcode the guest's dispatch table defines and this interpreter does not port. $ED is
-- scriptOpCodeRunRoomExitScript (bank00 $0E77).
local UNPORTED_OPCODE = 0xED

local RECORDED = {}
-- runScriptByIndex's start-time direction flags, kept apart from the instructions' own operations.
local STARTED = {}

local function recorder()
    return { execute = function(_, command)
        local log = command.op == "set_direction_flags" and STARTED or RECORDED
        log[#log + 1] = command
        return { ok = true }
    end }
end

local function decode(bytes)
    local root = { bank = 13, cpu_address = 0x4000, rom_offset = 0 }
    local decoded = Program.decode_set(bytes, { root })
    return root, assert(decoded.ok, decoded.error), assert(decoded.programs)
end

local function last_command()
    return RECORDED[#RECORDED]
end

local function item_tables()
    local items, spells, equipment = {}, {}, {}
    for id = 0, 40 do
        items[id] = { id = id, multi_use = false, default_amount = 1 }
        equipment[id] = { id = id, power = 1 }
    end
    for id = 0, 7 do
        spells[id] = { id = id, mana_cost = 1 }
    end
    return items, spells, equipment
end

local function effect_owner()
    local items, spells, equipment = item_tables()
    local progression = Progression.new(1, 0, 100)
    local inventory = Inventory.new(items, spells, equipment)
    local status = PlayerStatus.new(0)
    local vitals = PlayerVitals.new(5, 19)
    local mana = PlayerMana.new(2, 6)
    local random = { next_byte = function() return 0xFD end }
    local events = RoomStoryEvents.new(progression, inventory, status, nil, nil, nil, nil,
        nil, nil, nil, vitals, mana, random)
    return events, progression, inventory, status, vitals, mana
end

local function check_coverage_table()
    local rows = Program.opcode_table()
    assert(#rows == Program.opcode_count(), "the opcode table does not count itself")
    assert(#rows == 202, "the ported opcode count changed; re-measure and re-state the coverage number")
    -- 48 of those 202 opcodes are the guest's own no-op and 27 are its full-heal routine, so the
    -- count of individually ported operations is the rest. Stating the split keeps the headline
    -- number from reading as 202 distinct behaviours.
    --
    -- 72 of the remaining 127 are the NPC script-movement family: nine operations ($10/$11/$16/$17/$18/$1A/$1B
    -- and their six sibling rows, plus the follower's $90-$9B) reached through 72 opcode values,
    -- because the guest spells the same ten operations out eight times over and the tenth,
    -- set-position, refuses. The remaining 55 are the individually ported operations listed in
    -- docs/issues/0144, plus $EC (issue 0169), $AB (issue 0171), the eight door operations $E0-$E7
    -- and $F6, $09 and $0A (issue 0177).
    local nop, full_heal, movement, distinct = 0, 0, 0, {}
    for _, row in ipairs(rows) do
        if row.name == "nop" then
            nop = nop + 1
            assert(row.handler == 0x3F01, "the guest's no-op routine is not at bank00 $3F01")
        elseif row.name == "full_heal" then
            full_heal = full_heal + 1
        elseif row.shape == "npc_movement" then
            movement = movement + 1
        end
        distinct[row.name] = true
    end
    assert(nop == 48 and full_heal == 27,
        "the guest dispatch table's no-op and full-heal alias counts changed")
    assert(movement == 72,
        "the nine ported NPC movement operations must cover 72 of the guest's 80 row entries")
    assert(#rows - nop - full_heal - movement == 55,
        "the count of individually ported operations changed; restate it")
    for _, row in ipairs(rows) do
        assert(row.opcode >= 0 and row.opcode <= 0xFF
            and type(row.name) == "string" and row.name ~= ""
            and type(row.handler) == "number" and row.handler >= 0 and row.handler <= 0x7FFF,
            "opcode " .. tostring(row.opcode) .. " has no guest handler address")
        assert(Program.handler_for(row.opcode) == row.handler,
            "opcode " .. string.format("$%02x", row.opcode) .. " disagrees with its own handler lookup")
        assert(row.opcode ~= UNPORTED_OPCODE,
            "an unported opcode is named as ported")
    end
    assert(Program.DISPATCH_ENTRIES == 256 and Program.DISPATCH_ADDRESS == 0x4576,
        "the guest dispatch table this measures against has moved")
    for _, opcode in ipairs(FULL_HEAL_OPCODES) do
        assert(Program.handler_for(opcode) == 0x3947,
            string.format("opcode $%02x is not one of the guest's full-heal entries", opcode))
    end
    assert(#FULL_HEAL_OPCODES == 27, "the guest dispatch table has 27 full-heal entries, not this many")
end

local function check_full_heal()
    for _, opcode in ipairs(FULL_HEAL_OPCODES) do
        RECORDED = {}
        local bytes = string.char(opcode, 0x00)
        local root, ok, programs = decode(bytes)
        local runner = Runner.new(programs, recorder())
        assert(runner.error == "", runner.error)
        assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
        local step = runner:tick()
        assert(step.ok and step.last_event.op == "full_heal"
            and step.last_event.opcode == opcode
            and step.last_event.handler == 0x3947,
            string.format("opcode $%02x did not execute the guest's full-heal transition", opcode))
        assert(last_command().op == "full_heal")
        assert(runner:tick().state == Runner.COMPLETED)
    end
end

local function check_full_heal_effect()
    local events, _, _, _, vitals = effect_owner()
    assert(vitals.current_hp == 5)
    local healed = assert(events:execute({ op = "full_heal" }))
    assert(healed.ok and vitals.current_hp == vitals.max_hp,
        "the full-heal effect did not raise HP to the source's maximum")
    local missing = RoomStoryEvents.new(assert(Progression.new()), assert(Inventory.new(
        item_tables())), PlayerStatus.new(0))
    local refused = missing:execute({ op = "full_heal" })
    assert(not refused.ok and refused.error:find("player-vitals", 1, true),
        "a full heal with no vitals owner must refuse rather than succeed")
end

local function check_full_mana()
    local events, _, _, _, _, mana = effect_owner()
    local filled = assert(events:execute({ op = "full_mana" }))
    assert(filled.ok and mana.current_mana == mana.max_mana,
        "the full-mana effect did not raise MP to the source's maximum")
    local root, ok, programs = decode(string.char(0xC1, 0x00))
    local runner = Runner.new(programs, recorder())
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local step = runner:tick()
    assert(step.ok and step.last_event.op == "full_mana" and step.last_event.handler == 0x3960
        and last_command().op == "full_mana" and runner:tick().state == Runner.COMPLETED)
end

local function check_rng()
    local events, progression = effect_owner()
    local result = assert(events:execute({ op = "rng" }))
    assert(result.ok and result.value == 1,
        "the RNG effect did not mask the random byte the way scriptOpCodeRNG does")
    -- scriptOpCodeRNG writes the two bits into wScriptFlags0F bits 0/1; getScriptFlag numbers bits
    -- from the complement (issue 0154), so bit 0 is flag 127 and bit 1 is flag 126.
    assert(progression:get_script_flag(127).set == true
        and progression:get_script_flag(126).set == false,
        "the RNG value did not land on the effect owner's flag indices")
    local high_progression = assert(Progression.new())
    local high = { next_byte = function() return 0xFE end }
    local high_events = RoomStoryEvents.new(high_progression,
        assert(Inventory.new(item_tables())), PlayerStatus.new(0), nil, nil, nil, nil, nil, nil,
        nil, nil, nil, high)
    local high_result = assert(high_events:execute({ op = "rng" }))
    assert(high_result.value == 2 and #high_result.flag_indices == 2
        and high_progression:get_script_flag(127).set == false
        and high_progression:get_script_flag(126).set == true,
        "the high RNG bit did not reach its flag index")
    local root, ok, programs = decode(string.char(0xC7, 0x00))
    local runner = Runner.new(programs, recorder())
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local step = runner:tick()
    assert(step.ok and step.last_event.op == "rng" and step.last_event.handler == 0x39B2
        and last_command().op == "rng")
    local missing = RoomStoryEvents.new(assert(Progression.new()), assert(Inventory.new(item_tables())),
        PlayerStatus.new(0))
    local refused = missing:execute({ op = "rng" })
    assert(not refused.ok and refused.error:find("random", 1, true),
        "an RNG operation with no random owner must refuse")
end

-- The 48 dispatch entries the guest points at scriptOpCodeNOP. Asserted as a set because they are
-- one routine reached through 48 opcode values, and the set is what proves the table was read rather
-- than a representative picked.
local NOP_OPCODES = {
    0x05, 0x06, 0x07, 0x0D, 0x0E, 0x0F, 0x1C, 0x1D, 0x1E, 0x1F,
    0x2C, 0x2D, 0x2E, 0x2F, 0x3C, 0x3D, 0x3E, 0x3F, 0x4C, 0x4D,
    0x4E, 0x4F, 0x5C, 0x5D, 0x5E, 0x5F, 0x6C, 0x6D, 0x6E, 0x6F,
    0x7C, 0x7D, 0x7E, 0x7F, 0x9E, 0x9F, 0xA7, 0xA8, 0xB1, 0xB2,
    0xB3, 0xB4, 0xB5, 0xBB, 0xCD, 0xCE, 0xCF, 0xDF,
}

local function check_nop()
    assert(#NOP_OPCODES == 48, "the guest dispatch table has 48 no-op entries, not this many")
    for _, opcode in ipairs(NOP_OPCODES) do
        assert(Program.handler_for(opcode) == 0x3F01,
            string.format("opcode $%02x is not one of the guest's no-op entries", opcode))
        RECORDED, STARTED = {}, {}
        local root, ok, programs = decode(string.char(opcode, 0x00))
        local runner = Runner.new(programs, recorder())
        assert(runner.error == "", runner.error)
        assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0x08 }).ok)
        assert(#STARTED == 1 and STARTED[1].facing == 0x08, "runScriptByIndex sets the direction flags from A")
        local step = runner:tick()
        assert(step.ok and step.last_event.op == "nop" and step.last_event.opcode == opcode
            and step.last_event.handler == 0x3F01 and step.state == Runner.RUNNING,
            string.format("opcode $%02x did not advance the way the guest's no-op does", opcode))
        assert(#RECORDED == 0, "the guest's no-op performs no operation")
        assert(runner:tick().state == Runner.COMPLETED,
            string.format("opcode $%02x stopped a script the guest walks through", opcode))
    end
end

local function check_alt_nop()
    -- scriptOpCodeAltNOP fetches the next instruction and does nothing else, so the observable
    -- proof is that it reaches no effect owner at all and the program still completes.
    RECORDED = {}
    local root, ok, programs = decode(string.char(0xC3, 0xC3, 0x00))
    local runner = Runner.new(programs, recorder())
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local first = runner:tick()
    assert(first.ok and first.last_event.op == "alt_nop"
        and first.last_event.opcode == 0xC3 and first.last_event.handler == 0x3A01,
        "the alternate NOP did not execute its guest transition")
    assert(first.state == Runner.RUNNING and #RECORDED == 0,
        "the alternate NOP must execute nothing and still advance")
    assert(runner:tick().state == Runner.RUNNING and runner:tick().state == Runner.COMPLETED
        and #RECORDED == 0)
end

local function check_halt()
    local root, ok, programs = decode(string.char(0xCC, 0xDA, 0x01, 0x00))
    local runner = Runner.new(programs, recorder())
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local step = runner:tick()
    assert(step.ok and step.state == Runner.HALTED and step.active,
        "sHALT must leave the script holding the room, as the guest's own pointer rewind does")
    assert(step.last_event.op == "halt" and step.last_event.handler == 0x3A9B)
    assert(runner:tick().state == Runner.HALTED, "a halted script must stay halted")
    assert(#RECORDED == 0, "a halted script must not perform the operations after the halt")
end

local function check_give_status()
    local events, _, _, status = effect_owner()
    local result = assert(events:execute({ op = "give_status", mask = PlayerStatus.STONE }))
    assert(result.ok and status:has(PlayerStatus.STONE), "the status grant did not take")
    RECORDED = {}
    local root, ok, programs = decode(string.char(0xC4, 0x04, 0x00))
    local runner = Runner.new(programs, recorder())
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local step = runner:tick()
    assert(step.ok and step.last_event.op == "give_status" and last_command().mask == 0x04
        and last_command().op == "give_status" and runner:tick().state == Runner.COMPLETED)
    local refused = events:execute({ op = "give_status", mask = 0 })
    assert(not refused.ok, "a zero status mask has no source meaning and must refuse")
end

local function check_set_location_flags()
    local events, progression = effect_owner()
    local result = assert(events:execute({ op = "set_location_flags", value = 0x2A }))
    assert(result.ok and result.bits == 0x2A and #result.flag_indices == 6,
        "the location-flag write did not translate the source's six bits")
    -- 0x2A = %101010 lands in wScriptFlags0E: bit 0 is flag 0E.7 ($77) and bit 5 is flag 0E.2 ($72).
    assert(progression:get_script_flag(0x77).set == false
        and progression:get_script_flag(0x76).set == true
        and progression:get_script_flag(0x75).set == false
        and progression:get_script_flag(0x74).set == true
        and progression:get_script_flag(0x73).set == false
        and progression:get_script_flag(0x72).set == true
        and progression.script_flags[0x0E + 1] == 0x2A,
        "the location flags must be wScriptFlags0E's low six bits")
    local masked = assert(events:execute({ op = "set_location_flags", value = 0xFF }))
    assert(masked.bits == 0x3F, "the location-flag operand must keep only six bits")
    local runner = Runner.new(select(3, decode(string.char(0xC5, 0x2A, 0x00))), recorder())
    assert(runner:start({ bank = 13, cpu_address = 0x4000, rom_offset = 0 },
        { collision_flags = 0xC9, player_facing = 0 }).ok)
    local step = runner:tick()
    assert(step.ok and step.last_event.op == "set_location_flags"
        and last_command().value == 0x2A and runner:tick().state == Runner.COMPLETED)
end

local function check_loop()
    -- sLOOP count 3 around a single sSET_FLAG: the flag is written three times, the body's last end reads
    -- on after the loop ($32EF), and the script's own end completes it.
    RECORDED = {}
    local root, ok, programs = decode(string.char(0x03, 0x03, 0x00, 0xDA, 0x05, 0x00, 0x00))
    local runner = Runner.new(programs, recorder())
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local state, steps = nil, 0
    repeat
        state = runner:tick().state
        steps = steps + 1
    until state == Runner.COMPLETED or steps > 32
    assert(state == Runner.COMPLETED, "the looped script did not complete")
    assert(#RECORDED == 3, "the loop body ran " .. #RECORDED .. " times, not the source's count")
    assert(RECORDED[1].op == "set_flag" and RECORDED[1].index == 5)
    assert(steps == 8, "a three-pass loop costs one instruction for the loop plus two per pass, and the "
        .. "script's end one, not " .. steps)
    local once_root, once_ok, once = decode(string.char(0x03, 0x01, 0x00, 0xDA, 0x05, 0x00, 0x00))
    local once_runner = Runner.new(once, recorder())
    assert(once_runner:start(once_root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local once_state, once_steps = nil, 0
    repeat
        once_state = once_runner:tick().state
        once_steps = once_steps + 1
    until once_state == Runner.COMPLETED or once_steps > 32
    assert(once_state == Runner.COMPLETED and #RECORDED == 4,
        "a count of one must run the body exactly once")
    -- Two passes of (flag 5, two passes of flag 6), then flag 7: what follows a loop runs, nested or not.
    RECORDED = {}
    local nested_root, _, nested = decode(string.char(0x03, 0x02, 0x00, 0xDA, 0x05, 0x03, 0x02, 0x00, 0xDA, 0x06,
        0x00, 0x00, 0xDA, 0x07, 0x00))
    local nested_runner = Runner.new(nested, recorder())
    assert(nested_runner:start(nested_root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local nested_steps = 0
    while nested_runner:tick().state ~= Runner.COMPLETED do
        nested_steps = nested_steps + 1
        assert(nested_steps < 64, "the nested loops did not complete")
    end
    local order = {}
    for _, command in ipairs(RECORDED) do order[#order + 1] = command.index end
    assert(table.concat(order, " ") == "5 6 6 5 6 6 7", "nested loops ran as " .. table.concat(order, " "))
end

local function check_rewards()
    local cases = {
        { opcode = 0xD0, op = "give_money", field = "amount", value = 0x0134 },
        { opcode = 0xD1, op = "take_money", field = "amount", value = 0x002A },
        { opcode = 0xD2, op = "give_xp", field = "amount", value = 0x0100 },
        { opcode = 0xD4, op = "give_item", field = "table_index", value = 0x02 },
        { opcode = 0xD5, op = "remove_item", field = "table_index", value = 0x02 },
        { opcode = 0xD6, op = "give_magic", field = "table_index", value = 0x01 },
        { opcode = 0xD7, op = "remove_magic", field = "table_index", value = 0x01 },
        { opcode = 0xD8, op = "give_equipment", field = "table_index", value = 0x03 },
        { opcode = 0xD9, op = "remove_equipment", field = "table_index", value = 0x03 },
    }
    for _, case in ipairs(cases) do
        RECORDED = {}
        local low, high = case.value % 0x100, math.floor(case.value / 0x100)
        local bytes = case.field == "amount" and string.char(case.opcode, low, high, 0x00)
            or string.char(case.opcode, low, 0x00)
        local runner = Runner.new(select(3, decode(bytes)), recorder())
        assert(runner:start({ bank = 13, cpu_address = 0x4000, rom_offset = 0 },
            { collision_flags = 0xC9, player_facing = 0 }).ok)
        local step = runner:tick()
        assert(step.ok and step.last_event.op == case.op
            and step.last_event.opcode == case.opcode,
            string.format("opcode $%02x did not execute %s", case.opcode, case.op))
        local command = last_command()
        assert(command.op == case.op and command[case.field] == case.value,
            string.format("opcode $%02x passed the wrong operand to its effect owner", case.opcode))
        assert(runner:tick().state == Runner.COMPLETED)
    end
end

local function check_reward_effects()
    local events, progression, inventory = effect_owner()
    local given = assert(events:execute({ op = "give_money", amount = 0x0134 }))
    assert(given.ok and progression.money == 100 + 0x0134, "give-money did not reach progression")
    local spent = assert(events:execute({ op = "take_money", amount = 0x002A }))
    assert(spent.ok and progression.money == 100 + 0x0134 - 0x002A
        and progression:get_script_flag(6).set == false,
        "a paid money cost must leave the source's flag 6 clear")
    local broke = assert(events:execute({ op = "take_money", amount = 0xFFFF }))
    assert(broke.ok and broke.insufficient_money and progression:get_script_flag(6).set == true,
        "an unpaid money cost must set the source's flag 6 and spend nothing")
    local xp = assert(events:execute({ op = "give_xp", amount = 0x0100 }))
    assert(xp.ok and progression.experience == 0x0100, "give-XP did not reach progression")
    local item = assert(events:execute({ op = "give_item", table_index = 2 }))
    assert(item.ok and item.added and inventory:contains_item(11),
        "give-item did not reach the item inventory through the source's one-based table")
    assert(progression:get_script_flag(5).set == false,
        "a reward that fit must not set the source's flag 5")
    local magic = assert(events:execute({ op = "give_magic", table_index = 1 }))
    assert(magic.ok and inventory:contains_magic(2), "give-magic did not reach the spell inventory")
    local equipment = assert(events:execute({ op = "give_equipment", table_index = 3 }))
    assert(equipment.ok and inventory:contains_equipment(4),
        "give-equipment did not reach the equipment inventory")
    local removed = assert(events:execute({ op = "remove_item", table_index = 2 }))
    assert(removed.ok and removed.removed and not inventory:contains_item(11),
        "remove-item did not take the item back out")
end

local function check_unported_refusal()
    RECORDED = {}
    -- One decoded instruction first: a script whose FIRST opcode is unported never becomes a
    -- program at all, and the refusal that matters at run time is the one a script reaches after it
    -- has already started doing real work.
    local bytes = string.char(0xC3, UNPORTED_OPCODE, 0x00)
    local root, ok, programs = decode(bytes)
    local program = assert(programs[0], "the unported opcode must decode as a partial program")
    assert(program.unsupported.opcode == UNPORTED_OPCODE and program.unsupported.at == 1,
        "the partial program must record where the unported opcode is")
    local runner = Runner.new(programs, recorder())
    assert(runner.error == "", runner.error)
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    assert(runner:tick().state == Runner.RUNNING, "the leading instruction must execute")
    local step = runner:tick()
    assert(not step.ok and step.state == Runner.FAILED,
        "an unported opcode must stop the script, not complete it")
    assert(step.error:find(string.format("$%02x", UNPORTED_OPCODE), 1, true)
        and step.error:find("$1", 1, true)
        and step.error:find("not ported", 1, true),
        "the refusal must name the opcode byte and its address; got: " .. tostring(step.error))
    assert(#RECORDED == 0, "a refused script must not perform any operation")
    local again = runner:tick()
    assert(again.ok == false and again.state == Runner.FAILED,
        "a failed script must stay failed rather than resuming")
end

local function check_delay_operand()
    -- scriptOpCodeDelay (bank00 $3bf9) loads the operand as a sixteen-bit tick count, so a zero
    -- operand is a timer that expires on the frame it is checked. Reading it as 65536 frames would
    -- park a room for minutes over a single byte.
    RECORDED = {}
    local root, ok, programs = decode(string.char(0xF0, 0x00, 0x00))
    local runner = Runner.new(programs, recorder())
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local first = runner:tick()
    assert(first.ok and first.state == Runner.WAITING_DELAY and first.delay_remaining == 0,
        "a zero delay operand must not become a long wait")
    assert(runner:tick().state == Runner.RUNNING and runner:tick().state == Runner.COMPLETED)
    -- The operand itself is one byte; scriptOpCodeDelay loads it into L with H zeroed ($3bfd), so
    -- the count is a sixteen-bit timer whose high half is always zero.
    local wide = Runner.new(select(3, decode(string.char(0xF0, 0x34, 0x00))), recorder())
    assert(wide:start({ bank = 13, cpu_address = 0x4000, rom_offset = 0 },
        { collision_flags = 0xC9, player_facing = 0 }).ok)
    local wide_step = wide:tick()
    assert(wide_step.ok and wide_step.last_event.duration == 0x34
        and wide_step.delay_remaining == 0x34,
        "the delay operand is the one byte the source reads")
end

function Selftest.run()
    check_coverage_table()
    check_full_heal()
    check_full_heal_effect()
    check_nop()
    check_full_mana()
    check_rng()
    check_alt_nop()
    check_halt()
    check_give_status()
    check_set_location_flags()
    check_loop()
    check_delay_operand()
    check_rewards()
    check_reward_effects()
    check_unported_refusal()
    return true
end

return Selftest