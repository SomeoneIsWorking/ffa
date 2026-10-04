-- The guest's script-driven NPC movement, asserted through the shipping decoder, runner and effect
-- owner rather than against a table of expected answers.
--
-- What is asserted here is the mechanism, and the mechanism is worth this much because a script's
-- movement opcode does not move an NPC in the guest. It writes one action byte into a runtime record
-- and puts the NPC's object id into one of eight moving-list slots (objectBehaviorMove, bank03 $4B70),
-- and the script then waits while moveObjectsDuringScript ($4B4F) pumps that record through
-- npcRunBehavior ($404A) each frame. Each assertion below is one of those decisions, asserted where
-- the guest makes it.
--
-- The fixture NPC is a real entry -- object id, direction, position, collision flags, speed -- and the
-- floor and projection are the host's, so a step runs through love/game/npc_action.lua and
-- love/game/npc_motion.lua rather than being reimplemented here.
local Inventory = require("love.game.inventory")
local Movement = require("love.game.script_npc_movement")
local NpcAction = require("love.game.npc_action")
local PlayerMana = require("love.game.player_mana")
local PlayerStatus = require("love.game.player_status")
local PlayerVitals = require("love.game.player_vitals")
local Program = require("love.assets.room_story_program")
local Progression = require("love.game.progression")
local RoomStoryEvents = require("love.game.room_story_events")
local Runner = require("love.game.room_story_runner")

local Selftest = {}

-- The seven NPC rows, with the first opcode and first handler of each. The guest spells one block out
-- seven times: scriptOpCodeNpc1StepForward is at $125C, scriptOpCodeNpc2StepForward at $12D0, and each
-- row after that is $74 further on, so scriptOpCodeNpc7WalkSpeedDefault is at $157C.
local ROWS = {
    { base = 0x10, handler = 0x125C, npc = 0 },
    { base = 0x20, handler = 0x12D0, npc = 1 },
    { base = 0x30, handler = 0x1344, npc = 2 },
    { base = 0x40, handler = 0x13B8, npc = 3 },
    { base = 0x50, handler = 0x142C, npc = 4 },
    { base = 0x60, handler = 0x14A0, npc = 5 },
    { base = 0x70, handler = 0x1514, npc = 6 },
}

-- The nine ported operations. `slot` is the opcode's offset inside the row and `offset` the handler's
-- offset inside the block; `behavior` is the action byte the handler loads into A before calling
-- scriptObjectBehaviorMove ($2879), which objectBehaviorMove then stores at wNpcRuntimeData+4.
local OPERATIONS = {
    { slot = 0x00, offset = 0x00, name = "npc_step_forward", behavior = NpcAction.STEP_FORWARD },
    { slot = 0x01, offset = 0x0C, name = "npc_step_backward", behavior = NpcAction.STEP_BACKWARD },
    { slot = 0x06, offset = 0x18, name = "npc_face_right", behavior = 0x1C },
    { slot = 0x07, offset = 0x24, name = "npc_face_left", behavior = 0x1D },
    { slot = 0x04, offset = 0x30, name = "npc_face_up", behavior = 0x1E },
    { slot = 0x05, offset = 0x3C, name = "npc_face_down", behavior = 0x1F },
    { slot = 0x08, offset = 0x48, name = "npc_delete" },
    { slot = 0x0A, offset = 0x5C, name = "npc_walk_speed_4", behavior = NpcAction.WALK_SPEED_4 },
    { slot = 0x0B, offset = 0x68, name = "npc_walk_speed_default", behavior = NpcAction.WALK_SPEED_DEFAULT },
}

-- The follower's nine, with the addresses the guest's own separate block holds: StepForward $1606,
-- StepBackwards $1613, DirectionRight $1620, DirectionLeft $162D, DirectionUp $163A, DirectionDown
-- $1647, Delete $1654, WalkSpeed4 $1674, WalkSpeedDefault $1681.
local FOLLOWER_OPERATIONS = {
    { slot = 0x00, handler = 0x1606, name = "npc_step_forward", behavior = NpcAction.STEP_FORWARD },
    { slot = 0x01, handler = 0x1613, name = "npc_step_backward", behavior = NpcAction.STEP_BACKWARD },
    { slot = 0x06, handler = 0x1620, name = "npc_face_right", behavior = 0x1C },
    { slot = 0x07, handler = 0x162D, name = "npc_face_left", behavior = 0x1D },
    { slot = 0x04, handler = 0x163A, name = "npc_face_up", behavior = 0x1E },
    { slot = 0x05, handler = 0x1647, name = "npc_face_down", behavior = 0x1F },
    { slot = 0x08, handler = 0x1654, name = "npc_delete" },
    { slot = 0x0A, handler = 0x1674, name = "npc_walk_speed_4", behavior = NpcAction.WALK_SPEED_4 },
    { slot = 0x0B, handler = 0x1681, name = "npc_walk_speed_default", behavior = NpcAction.WALK_SPEED_DEFAULT },
}

-- scriptOpCodeNpc1SetPosition is $12AE, scriptOpCodeNpc2SetPosition $1322, and each row after that $74
-- on; the follower's is $1663. None is ported: the placement lives in updateNpcPosition ($4AF9),
-- which no owner reproduces, so all eight must keep refusing by name.
local UNPORTED_SET_POSITION = {
    { opcode = 0x19, handler = 0x12AE },
    { opcode = 0x29, handler = 0x1322 },
    { opcode = 0x39, handler = 0x1396 },
    { opcode = 0x49, handler = 0x140A },
    { opcode = 0x59, handler = 0x147E },
    { opcode = 0x69, handler = 0x14F2 },
    { opcode = 0x79, handler = 0x1566 },
    { opcode = 0x99, handler = 0x1663 },
}

-- The guest's dispatch table at bank $02 $4576 is file offset $8576, and getScriptOpcodeFunction
-- ($4567) indexes it with the opcode byte doubled. Every fixture here is a synthetic image, so the
-- table is written into it wherever a test cares about a refusal naming a handler -- which is the one
-- thing that reads the ROM rather than the ported table.
local DISPATCH_FILE_OFFSET = Program.DISPATCH_BANK * 0x4000 + (Program.DISPATCH_ADDRESS - 0x4000)
local IMAGE_SIZE = DISPATCH_FILE_OFFSET + 0x400

local function image(script, handlers)
    local bytes = {}
    for index = 1, IMAGE_SIZE do bytes[index] = "\0" end
    -- The script is at file offset zero, so its bytes are the image's first bytes.
    for index = 1, #script do bytes[index] = script:sub(index, index) end
    for opcode, handler in pairs(handlers or {}) do
        -- Program reads rom:byte(offset + 1), so an entry byte lands one past its zero-based offset.
        local offset = DISPATCH_FILE_OFFSET + opcode * 2 + 1
        bytes[offset] = string.char(handler % 0x100, math.floor(handler / 0x100))
    end
    return table.concat(bytes)
end

local function decode(script, handlers)
    local root = { bank = 13, cpu_address = 0x4000, rom_offset = 0 }
    local decoded = Program.decode_set(image(script, handlers), { root })
    return root, assert(decoded.ok, decoded.error), assert(decoded.programs)
end

-- One NPC with a live object id, facing east on an 8-pixel boundary. object_speed 8 lets one forward
-- step reach the next boundary in a handful of pump frames, so a step's completion is observable
-- without a long loop.
local function npc_entry(object_id, source_x, source_z, direction)
    return {
        object_id = object_id,
        runtime_slot = object_id - 7,
        position = { x = source_x / 16, y = 0, z = source_z / 16 },
        y = 0,
        direction = direction or 1,
        initial_direction = direction or 1,
        object_direction_byte = 0,
        runtime_direction_byte = 0,
        collision_flags = 0x90,
        default_collision_flags = 0x90,
        object_speed = 8,
        movement_speed = 1,
        default_movement_speed = 1,
        behavior_delay = 1,
        action_counter = 0,
        active = true,
    }
end

-- The host's two projections, as love/app/room_story_movement.lua supplies them: the authored floor
-- under a step, and the room-local source pixels an authored position projects to
-- (love/world/terrain.lua source_pixel_position).
local function floor_of(_, destination)
    return destination.y
end

local function source_pixels(position)
    local room_x = math.floor(position.x / 10)
    local room_z = math.floor(position.z / 8)
    return {
        x = math.floor((position.x - room_x * 10) * 16 + 0.5),
        y = math.floor((position.z - room_z * 8) * 16 + 0.5),
    }
end

-- A roster of runtime records, in the guest's own order: the first argument is record 0, which is
-- object 7. The guest's records are keyed by index rather than by list, so the fixture is too.
local function movement(roster, follower)
    local entries = roster or {}
    return assert(Movement.new(function(index)
        local entry = entries[index + 1]
        if entry == nil then return nil end
        return { entry = entry }
    end, function() return follower == true end, floor_of, source_pixels))
end

-- ---------------------------------------------------------------------------
-- 1. The table: every row, every operation, at the guest's own addresses.
-- ---------------------------------------------------------------------------
local function check_table()
    local ported = 0
    for _, row in ipairs(ROWS) do
        for _, operation in ipairs(OPERATIONS) do
            local opcode = row.base + operation.slot
            local handler = row.handler + operation.offset
            assert(Program.handler_for(opcode) == handler,
                string.format("opcode $%02x does not name its guest handler $%04x", opcode, handler))
            local root, ok, programs = decode(string.char(opcode, 0x00))
            assert(ok and programs[0], string.format("opcode $%02x did not decode", opcode))
            local instruction = programs[0].instructions[1]
            assert(instruction.op == operation.name and instruction.opcode == opcode
                and instruction.handler == handler,
                string.format("opcode $%02x decoded as %s at $%04x", opcode, tostring(instruction.op),
                    instruction.handler))
            -- $125F and its six siblings add the row number to checkForFollower's answer, so the
            -- decoded row is the NPC's own number, zero-based, and the follower row's is 0.
            assert(instruction.npc == row.npc,
                string.format("opcode $%02x carries the wrong runtime row", opcode))
            assert(instruction.behavior == operation.behavior,
                string.format("opcode $%02x carries action byte $%02x, not $%02x", opcode,
                    instruction.behavior or 0xFF, operation.behavior or 0xFF))
            -- No handler in this family reads the script pointer, so each is one byte.
            assert(instruction.next == instruction.at + 1,
                "a movement handler reads no operand bytes, so its instruction is one byte")
            ported = ported + 1
        end
    end
    for _, operation in ipairs(FOLLOWER_OPERATIONS) do
        local opcode = 0x90 + operation.slot
        assert(Program.handler_for(opcode) == operation.handler,
            string.format("follower opcode $%02x does not name its guest handler $%04x", opcode,
                operation.handler))
        local root, ok, programs = decode(string.char(opcode, 0x00))
        assert(ok and programs[0], string.format("follower opcode $%02x did not decode", opcode))
        local instruction = programs[0].instructions[1]
        -- The follower's handlers load C with $00 where the NPC rows add their row number.
        assert(instruction.op == operation.name and instruction.npc == 0
            and instruction.behavior == operation.behavior,
            string.format("follower opcode $%02x did not decode as the follower's row", opcode))
        ported = ported + 1
    end
    -- 72 of the guest's 80 row entries execute: nine operations across seven NPC rows and the
    -- follower's. The other eight are set-position, asserted to refuse below.
    assert(ported == 72, "the movement family must port 72 of the guest's 80 row entries, not "
        .. ported)
end

-- ---------------------------------------------------------------------------
-- 2. The runner: each of the 72 opcodes hands its row and action byte to the movement owner, and the
--    script advances only when objectBehaviorMove returned Z set.
-- ---------------------------------------------------------------------------
local function check_runner_transitions()
    local cases = {}
    for _, row in ipairs(ROWS) do
        for _, operation in ipairs(OPERATIONS) do
            cases[#cases + 1] = { opcode = row.base + operation.slot, npc = row.npc,
                name = operation.name, behavior = operation.behavior,
                handler = row.handler + operation.offset }
        end
    end
    for _, operation in ipairs(FOLLOWER_OPERATIONS) do
        cases[#cases + 1] = { opcode = 0x90 + operation.slot, npc = 0, name = operation.name,
            behavior = operation.behavior, handler = operation.handler }
    end
    assert(#cases == 72, "the movement family has 72 ported opcodes, not " .. #cases)
    for _, case in ipairs(cases) do
        local seen = {}
        local recorder = { execute = function(_, command)
            seen[#seen + 1] = command
            return { ok = true, queued = true }
        end }
        local root, ok, programs = decode(string.char(case.opcode, 0x00))
        assert(ok, string.format("opcode $%02x did not decode", case.opcode))
        local runner = Runner.new(programs, recorder)
        assert(runner.error == "", runner.error)
        assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
        local step = runner:tick()
        assert(step.ok and step.last_event.op == case.name
            and step.last_event.opcode == case.opcode and step.last_event.handler == case.handler,
            string.format("opcode $%02x did not execute its guest transition", case.opcode))
        assert(#seen == 1 and seen[1].op == case.name and seen[1].npc == case.npc
            and seen[1].behavior == case.behavior,
            string.format("opcode $%02x passed the wrong row or action byte to the movement owner",
                case.opcode))
        assert(runner:tick().state == Runner.COMPLETED,
            string.format("opcode $%02x did not advance when the guest's would", case.opcode))
    end
end

-- ---------------------------------------------------------------------------
-- 3. The stall. objectBehaviorMove ($4B8C-$4BA4) sees a record that still carries an action, returns
--    with Z clear, and scriptObjectBehaviorMove's `ret NZ` ($287E) leaves the script pointer on the
--    opcode -- so the runner must not advance, and must run the same opcode again next frame.
-- ---------------------------------------------------------------------------
local function check_stall_is_the_guests()
    local stalling = { execute = function(_, command)
        return { ok = true, queued = false, operation = command.op, reason = "already_moving" }
    end }
    local root, ok, programs = decode(string.char(0x10, 0x11, 0x00))
    assert(ok, "a two-step script did not decode")
    local runner = Runner.new(programs, stalling)
    assert(runner.error == "", runner.error)
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
    local first = runner:tick()
    assert(first.ok and first.state == Runner.RUNNING and first.instruction == 1,
        "a stalled movement must leave the script on its own opcode, as `ret NZ` does")
    local again = runner:tick()
    assert(again.ok and again.last_event.op == "npc_step_forward" and again.instruction == 1,
        "the second movement must re-run the first opcode rather than skip ahead")
    assert(runner:is_active(), "a stalled movement must leave the script holding the room, not fail")
end

-- ---------------------------------------------------------------------------
-- 4. checkForFollower ($28C2): object 7's collision flags with their high nibble equal to $D0 shift
--    every NPC row up one runtime record, and with nothing mounted the follower's own handlers branch
--    to noFollower ($165F), which fetches the next instruction and moves nothing.
-- ---------------------------------------------------------------------------
local function check_follower_offset()
    -- The guest's records in order: record 0 is object 7, record 1 is object 8.
    local entries = { npc_entry(7, 32, 32, 1), npc_entry(8, 64, 32, 1) }
    local plain = movement(entries, false)
    local mounted = movement(entries, true)
    assert(plain:follower_offset() == 0 and mounted:follower_offset() == 1,
        "checkForFollower's answer must come from the injected predicate")
    -- NPC 1 with no follower addresses runtime record 0; with one mounted, record 1.
    local bare = plain:execute({ op = "npc_face_right", npc = 0 })
    local shifted = mounted:execute({ op = "npc_face_right", npc = 0 })
    assert(bare.ok and bare.runtime_record == 0 and bare.object_id == 7,
        "NPC 1 addresses runtime record 0, object 7, while no follower is mounted: "
            .. tostring(bare.error))
    assert(shifted.ok and shifted.runtime_record == 1 and shifted.object_id == 8,
        "a mounted follower must shift every NPC row up one runtime record: "
            .. tostring(shifted.error))

    -- The follower's own opcodes carry `follower = true`; with nothing mounted they branch to noFollower
    -- and the script moves on without moving anything.
    local absent = movement({ npc_entry(7, 32, 32, 1) }, false)
    local skipped = assert(absent:execute({ op = "npc_step_forward", npc = 0, follower = true }))
    assert(skipped.queued and skipped.applied == false and skipped.reason == "no_follower",
        "with no follower mounted the guest performs the follower's operation on nothing and moves on: "
            .. tostring(skipped.error))
    assert(absent:find_slot(7) == nil,
        "a movement the guest performs on nothing must not claim a moving-list slot")
    -- ...and with one mounted, the follower's opcode moves record 0, because its handlers load C with
    -- $00 where the NPC rows add their row number -- and the follower occupies object 7 while mounted.
    local present = movement(entries, true)
    local mounted_follower = assert(present:execute({ op = "npc_step_forward", npc = 0,
        follower = true }))
    assert(mounted_follower.ok and mounted_follower.queued == true
        and mounted_follower.applied == true and mounted_follower.runtime_record == 0
        and mounted_follower.object_id == 7,
        "a mounted follower's opcode must move runtime record 0: "
            .. tostring(mounted_follower.error or mounted_follower.reason))

    -- The guest's seven NPC rows plus the follower are exactly its eight runtime records, so NPC 7 with
    -- a follower mounted addresses the LAST one rather than running off the end.
    local eight = {}
    for record = 0, 7 do eight[record + 1] = npc_entry(7 + record, 32 + record * 16, 32, 1) end
    local full = movement(eight, true)
    local last = assert(full:execute({ op = "npc_face_right", npc = 6 }))
    assert(last.runtime_record == 7 and last.object_id == 14,
        "NPC 7 with a follower mounted must address the eighth and last runtime record: "
            .. tostring(last.error))
    -- An NPC row never takes the follower's shortcut, even for the record the follower occupies.
    local npc_row = assert(full:execute({ op = "npc_face_right", npc = 0, follower = false }))
    assert(npc_row.runtime_record == 1 and npc_row.applied,
        "an NPC row must never branch to noFollower, got reason " .. tostring(npc_row.reason))
    -- A row the guest has no opcode for refuses rather than addressing a record that does not exist.
    local beyond = full:execute({ op = "npc_face_right", npc = 7 })
    assert(not beyond.ok and beyond.error:find("NPC 1..7", 1, true),
        "a row outside the guest's seven NPC opcodes must refuse: " .. tostring(beyond.error))
end

-- ---------------------------------------------------------------------------
-- 5. The queue: objectBehaviorMove stores the action byte at wNpcRuntimeData+4 and claims the FIRST
--    free moving-list entry, and a record already carrying an action stalls the script.
-- ---------------------------------------------------------------------------
local function check_queue_and_list()
    local entries = {}
    for index = 0, 7 do entries[index + 1] = npc_entry(7 + index, 32 + index * 16, 32, 1) end
    local owner = movement(entries, false)
    for index = 0, 2 do
        local result = assert(owner:execute({ op = "npc_face_right", npc = index }))
        assert(result.queued and result.runtime_record == index
            and result.object_id == 7 + index and result.list_slot == index + 1,
            "each queued NPC must take the next free moving-list entry in guest order")
        assert(owner:queued_action(index) == 0x1C,
            "the queued action byte must be the one the handler loaded into A")
    end
    assert(owner.moving[1] == 7 and owner.moving[2] == 8 and owner.moving[3] == 9,
        "the moving list holds object ids, in the entries the searches found")

    -- A second operation for an NPC that is already queued: the guest discards the new action byte and
    -- returns Z clear, so the script stalls and the running action is untouched.
    local stalled = assert(owner:execute({ op = "npc_step_forward", npc = 0 }))
    assert(stalled.queued == false and stalled.applied == false
        and stalled.reason == "already_moving" and stalled.object_id == 7,
        "a movement asked for while its NPC is moving must stall the script, not override it")
    assert(owner:queued_action(0) == 0x1C,
        "the discarded action byte must not replace the one the record is already running")

    -- checkForMovingObjects ($289B) ORs all eight moving-list bytes together and returns zero only when
    -- every one of them is clear, so ONE listed object is enough to hold up a delete. That is a different
    -- question from "is there a free entry", and conflating them would let a delete through while seven
    -- NPCs were still walking.
    for index = 3, 6 do
        assert(owner:execute({ op = "npc_face_left", npc = index }).queued,
            "record " .. index .. " could not claim a moving-list entry")
    end
    assert(owner:has_moving_objects(),
        "seven listed objects must already read as 'objects moving', since the gate ORs all eight bytes")
    for slot = 1, 7 do
        assert(owner.moving[slot] == 6 + slot,
            "moving-list entry " .. slot .. " holds " .. tostring(owner.moving[slot]))
    end
    assert(owner.moving[8] == 0 and owner:find_slot(0) == 8,
        "the eighth entry stays free until the follower claims it")

    -- The guest dispatches seven NPC rows for eight moving-list entries, and the eighth record belongs
    -- to the follower -- so a room without one can never fill the list. With one mounted, NPC 1..7
    -- address records 1..7 and the follower's own opcode takes record 0, and all eight are taken.
    local eight = {}
    for record = 0, 7 do eight[record + 1] = npc_entry(7 + record, 32 + record * 16, 32, 1) end
    local mounted = movement(eight, true)
    for npc = 0, 6 do
        assert(mounted:execute({ op = "npc_face_left", npc = npc }).queued,
            "NPC row " .. npc .. " could not claim a moving-list entry")
    end
    assert(mounted:execute({ op = "npc_face_left", npc = 0, follower = true }).queued,
        "the mounted follower must take the eighth and last moving-list entry")
    assert(mounted:find_slot(0) == nil,
        "eight listed objects must leave no free entry, which is the guest's full-list stall")
    local blocked = assert(mounted:execute({ op = "npc_delete", npc = 6 }))
    assert(blocked.queued == false and blocked.reason == "objects_moving",
        "a delete must wait while all eight moving-list entries are taken")
end

-- ---------------------------------------------------------------------------
-- 6. The drain: moveObjectsDuringScript ($4B4F) pumps each listed object once per frame through the
--    shared NPC action owner, and an action that reports completion retires the NEXT frame, because
--    npcRunBehavior clears the record's byte on the retiring tick ($40F3) while moveObjectDuringScript
--    reads it back at $4B39.
-- ---------------------------------------------------------------------------
local function check_drain()
    local entry = npc_entry(7, 32, 32, 1)
    local owner = movement({ entry }, false)
    local queued = assert(owner:execute({ op = "npc_face_right", npc = 0 }))
    assert(queued.action == 0x1C, "npc_face_right queues the guest's $1C")

    local frame = assert(owner:tick())
    assert(frame.moved == 1 and frame.retired == 0 and #frame.dispatched == 1,
        "the first frame must pump the queued NPC once and not yet release it")
    assert(frame.dispatched[1].retiring == true and frame.dispatched[1].action_result == 0,
        "npcFaceEast returns zero, which retires the action on that frame")
    -- npcFaceEast ($5055) passes $01 to processPhysicsForObject, so the NPC faces east.
    assert(entry.direction == 1, "the facing action must leave the NPC facing the direction it named")

    local released = assert(owner:tick())
    assert(released.retired == 1 and released.moved == 0,
        "the frame after the action retired must release the moving-list entry")
    assert(owner:find_slot(7) == nil and owner:queued_action(0) == 0,
        "a released NPC must hold no queued action and no list entry")

    -- An empty record is $FF, which is also the list's own free value: objectBehaviorMove queues it
    -- and moveObjectDuringScript frees it without ever running npcRunBehavior ($4B24-$4B2C).
    local empty = movement({}, false)
    local absent = assert(empty:execute({ op = "npc_face_right", npc = 0 }))
    assert(absent.queued and absent.object_id == Movement.EMPTY_RECORD and absent.runtime_record == 0,
        "an absent NPC is queued as $FF, which the guest reads as an empty record")
    local freed = assert(empty:tick())
    assert(freed.retired == 1 and freed.dispatched[1].released,
        "an empty record's entry must be freed without running anything")
end

-- ---------------------------------------------------------------------------
-- 7. A step moves the NPC, one pump frame at a time, through the existing motion owner. The bytes here
--    are produced by love/game/npc_motion.lua; this owner adds no movement rule of its own.
-- ---------------------------------------------------------------------------
local function check_step_moves_through_the_motion_owner()
    local entry = npc_entry(7, 32, 32, 1)
    local owner = movement({ entry }, false)
    assert(owner:execute({ op = "npc_step_forward", npc = 0 }).queued,
        "a forward step must queue")
    local frames = 0
    while frames < 8 do
        local frame = assert(owner:tick())
        if #frame.dispatched > 0 and frame.dispatched[1].retiring then break end
        frames = frames + 1
    end
    assert(frames > 0 and frames < 8, "a forward step must complete within the source's frames")
    assert(entry.position.x > 32 / 16,
        "the step must move the NPC east, the direction it was facing")
    -- npcStepForward's completion edge restores the object's direction byte ($4F14/$4F1C), so the
    -- movement owner records it rather than dropping it.
    assert(entry.object_direction_byte ~= 0,
        "the step's direction byte must be the one love/game/npc_motion.lua emits")

    -- A backward step from the same place goes the other way: getObjectDirectionReversed ($55AE)
    -- swaps east for west, and love/game/npc_motion.lua keeps that reversal.
    local back = npc_entry(8, 32, 32, 1)
    local backward = movement({ back }, false)
    assert(backward:execute({ op = "npc_step_backward", npc = 0 }).queued,
        "a backward step must queue")
    backward:tick()
    assert(back.position.x < 32 / 16,
        "a backward step must move the NPC away from the direction it faces")
end

-- ---------------------------------------------------------------------------
-- 8. The two walk speeds write the mutable speed byte their guest actions name: npcWalkSpeed4 ($4FF4)
--    stores 4, npcWalkSpeedDefault ($4FFD) stores the NPC type's own byte.
-- ---------------------------------------------------------------------------
local function check_walk_speeds()
    local entry = npc_entry(7, 32, 32, 1)
    local owner = movement({ entry }, false)
    assert(owner:execute({ op = "npc_walk_speed_4", npc = 0 }).action == NpcAction.WALK_SPEED_4)
    owner:tick()
    assert(entry.movement_speed == 4,
        "npcWalkSpeed4 writes the mutable speed byte with 4, got " .. tostring(entry.movement_speed))
    owner:tick()
    entry.default_movement_speed = 2
    assert(owner:execute({ op = "npc_walk_speed_default", npc = 0 }).action
        == NpcAction.WALK_SPEED_DEFAULT)
    owner:tick()
    assert(entry.movement_speed == 2,
        "npcWalkSpeedDefault restores the NPC type's own byte, got " .. tostring(entry.movement_speed))

    -- npcWalkSpeedDefault ($4FFD-$500C) reads that byte out of the NPC's decoded stat row through the
    -- pointer at runtime +$10, so a host that cannot supply it gets the action owner's refusal rather
    -- than a walk speed of zero.
    local blind = npc_entry(9, 32, 32, 1)
    blind.default_movement_speed = nil
    local without = movement({ entry, blind }, false)
    assert(without:execute({ op = "npc_walk_speed_default", npc = 1 }).queued,
        "the walk speed queues; whether the NPC type's byte exists is the action owner's question")
    local frame = without:tick()
    assert(frame.ok == false and frame.error:find("stat-row speed byte", 1, true),
        "a walk-speed-default with no decoded stat byte must refuse, got: " .. tostring(frame.error))
    assert(blind.movement_speed == 1,
        "a refused walk speed must leave the NPC's mutable speed byte alone")
end

-- ---------------------------------------------------------------------------
-- 9. Delete: gated on checkForMovingObjects ($289B), and an empty record is the guest's own stall.
-- ---------------------------------------------------------------------------
local function check_delete()
    local entries = { npc_entry(7, 32, 32, 1), npc_entry(8, 64, 32, 1) }
    local owner = movement(entries, false)
    assert(owner:execute({ op = "npc_face_right", npc = 0 }).queued)
    local blocked = owner:execute({ op = "npc_delete", npc = 1 })
    assert(blocked.queued == false and blocked.reason == "objects_moving",
        "a delete must wait while any object is moving, exactly as checkForMovingObjects gates it")
    owner:tick()
    owner:tick()
    local deleted = owner:execute({ op = "npc_delete", npc = 1 })
    assert(deleted.queued and deleted.deleted and deleted.object_id == 8,
        "once nothing is moving the delete empties the record and the script advances")

    local empty = movement({}, false)
    local stalled = empty:execute({ op = "npc_delete", npc = 0 })
    assert(stalled.queued == false and stalled.reason == "empty_record",
        "destroyNPC returns non-zero for a record with no object, so the script waits there")
end

-- ---------------------------------------------------------------------------
-- 10. The refusal contract: the eight unported set-position opcodes must stop the script naming the
--     opcode, its address and its guest handler, and the owner must refuse any operation it does not
--     run by name rather than standing in for one.
-- ---------------------------------------------------------------------------
local function check_refusals()
    for _, case in ipairs(UNPORTED_SET_POSITION) do
        assert(Program.handler_for(case.opcode) == nil,
            string.format("opcode $%02x must not be in the ported table", case.opcode))
        -- The dispatch table has to be IN the fixture, because the decoder reads the handler for an
        -- unported opcode out of the ROM rather than out of the ported table it is not in.
        local handlers = { [case.opcode] = case.handler }
        local root, ok, programs = decode(string.char(0xC3, case.opcode, 0x00), handlers)
        assert(ok, "a script containing an unported opcode must still decode as far as it can")
        local program = assert(programs[0], "the unported opcode must be a partial program")
        assert(program.unsupported.opcode == case.opcode and program.unsupported.at == 1,
            "the partial program must record where the unported opcode is")
        assert(program.unsupported.handler == case.handler,
            "the boundary must carry the handler its dispatch-table entry names")
        local executed = {}
        local runner = Runner.new(programs, { execute = function(_, command)
            executed[#executed + 1] = command
            return { ok = true, queued = true }
        end })
        assert(runner.error == "", runner.error)
        assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).ok)
        assert(runner:tick().ok, "the leading instruction must execute")
        local stopped = runner:tick()
        assert(not stopped.ok and stopped.state == Runner.FAILED,
            string.format("opcode $%02x must stop the script, not complete it", case.opcode))
        -- The boundary message names the opcode byte, the source address it sits at, and the guest
        -- handler from the ROM's dispatch table -- which is the one fact the ported table cannot supply
        -- for an opcode it does not contain.
        assert(stopped.error:find(string.format("$%02x", case.opcode), 1, true)
            and stopped.error:find(string.format("at $%x ", program.unsupported.at), 1, true)
            and stopped.error:find(string.format("$%04x", case.handler), 1, true)
            and stopped.error:find("not ported", 1, true),
            "the refusal must name the opcode, its address and its guest handler; got: "
                .. tostring(stopped.error))
        -- The leading $C3 is the guest's alternate NOP, which performs no operation at all, so a refused
        -- script reaches no effect owner before the boundary stops it.
        assert(#executed == 0, "a refused script must perform nothing past its decoded boundary")
    end
    local owner = movement({ npc_entry(7, 32, 32, 1) }, false)
    local unknown = owner:execute({ op = "npc_set_position", npc = 0, tile_x = 2, tile_z = 3 })
    assert(unknown.ok == false and unknown.error:find("scriptNpcSetPosition", 1, true)
        and unknown.error:find("updateNpcPosition", 1, true),
        "set-position must refuse naming both guest routines it would need: "
            .. tostring(unknown.error))
    local nonsense = owner:execute({ op = "npc_teleport", npc = 0 })
    assert(nonsense.ok == false and nonsense.error:find("npc_teleport", 1, true),
        "an operation this owner does not run must refuse by name")
    local bad_row = owner:execute({ op = "npc_face_right", npc = 9 })
    assert(bad_row.ok == false and bad_row.error:find("NPC 1..7", 1, true),
        "a row outside the guest's seven must refuse rather than address a record")
    local no_owner = RoomStoryEvents.new(nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil,
        nil, nil)
    local refused = no_owner:execute({ op = "npc_face_right", npc = 0 })
    assert(refused.ok == false and refused.error:find("movement owner", 1, true),
        "a room story with no movement owner must refuse the operation by name")
    -- Movement.new refuses a missing seam rather than composing an owner that cannot move an NPC.
    for _, arguments in ipairs({
        { nil, function() return true end, function() return 0 end,
            function() return { x = 0, y = 0 } end },
        { function() return nil end, nil, function() return 0 end,
            function() return { x = 0, y = 0 } end },
        { function() return nil end, function() return true end, nil,
            function() return { x = 0, y = 0 } end },
        { function() return nil end, function() return true end, function() return 0 end, nil },
    }) do
        local composed, reason = Movement.new(unpack(arguments))
        assert(composed == nil and type(reason) == "string" and #reason > 0,
            "a movement owner with a missing seam must refuse with a reason, not compose")
    end
end

function Selftest.run()
    check_table()
    check_runner_transitions()
    check_stall_is_the_guests()
    check_follower_offset()
    check_queue_and_list()
    check_drain()
    check_step_moves_through_the_motion_owner()
    check_walk_speeds()
    check_delete()
    check_refusals()
    return true
end

return Selftest
