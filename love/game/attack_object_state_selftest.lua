-- Attack-object state machine selftest: the state-3 wrap, the state-8 steering table, the placement
-- frequency, the seven-slot table, the special attack budget, and the control bytes this port
-- refuses instead of guessing. It uses synthetic frame headers and record streams so it asserts the
-- product's own state machine and never the ROM.
--
-- The guest evidence behind each assertion is tools/check_player_attack_oracle.py against
-- scratch/tests/player-attack-oracle: the 8,355 guest case and tick rows, the 20 ordinary lifecycle
-- rows and the three special timer samples.

local AttackRuntime = require("love.game.attack_runtime")
local ActiveAttack = require("love.game.active_attack")

local Selftest = {}

local ANCHOR = { x = 64, y = 64, z = 0 }

local function frame(speed_ticks, object_id, collision_flags)
    return { ok = true, speed_ticks = speed_ticks, collision_flags = collision_flags,
        object_id = object_id, range_pixels = 8, metasprite_row = 0, programs = {} }
end

local function program(records)
    return { ok = true, records = records, sprite_offset = 0, terminator_offset = 0 }
end

local function record(control, sprite_selector, source_y_offset, source_x_offset)
    return { control = control, sprite_selector = sprite_selector,
        source_y_offset = source_y_offset, source_x_offset = source_x_offset }
end

-- The standing full-Will sword's shape: eight records whose first control byte converts state 1
-- into the state-3 wrap, then a terminator. bank01 attackObjectFunction03 $53bd restarts at the
-- stream's first record instead of retiring, which is the whole point of the wrap.
local function wrapping_records(count)
    local records = {}
    for index = 1, count do
        records[index] = record(index == 1 and 0x01 or 0x00, 0x10 + index, 0, 0)
    end
    return records
end

local function steering_frame()
    -- Frame $1D carries exactly one record per stream and its control byte converts into state 8.
    local definition = frame(1, 0, 0x5A)
    definition.programs[1] = program({ record(0x03, 0x11, 0, 0) })
    return definition
end

local function wrapping_runtime(count, speed_ticks)
    local definition = frame(speed_ticks or 1, 2, 0x48)
    definition.programs[1] = program(wrapping_records(count or 8))
    local runtime = AttackRuntime.new()
    local queries = 0
    runtime:configure(nil, nil, function() return ANCHOR end,
        function() queries = queries + 1; return { ok = true, allowed = true } end)
    assert(runtime:begin(definition, definition.programs[1], 0, ANCHOR, {}))
    return runtime, runtime.slots[3], function() return queries end
end

-- The eight-record wrap runs forever: the old owner retired at end-of-records, so the state-3 loop
-- has to be shown surviving a whole pass and starting the next one.
local function assert_state_three_wraps()
    local runtime, slot, queries = wrapping_runtime(8)
    -- AttackRuntime:begin already ran the launch frame, so the entry record is applied and the
    -- first control byte has converted the slot into the state-3 wrap.
    assert(slot.function_state == ActiveAttack.FUNCTION_WRAPPING, "the entry did not convert to 03")
    assert(slot.current_step == 1 and slot.active, "the launch frame did not apply the first record")
    assert(queries() == 1, "the launch frame made " .. queries() .. " placement queries")
    for _ = 1, 7 do runtime:tick({}, 0) end
    assert(slot.current_step == 8 and slot.function_state == ActiveAttack.FUNCTION_WRAPPING,
        "eight records were not applied without retiring")
    assert(runtime:is_active(), "the eight-record wrap retired at end-of-records")
    assert(slot:sample().program_step == 8)
    runtime:tick({}, 0)
    assert(runtime:is_active(), "the wrap retired instead of restarting at the stream")
    assert(slot.function_state == ActiveAttack.FUNCTION_WRAPPING and slot.current_step == 1,
        "the wrap did not restart at the stream's first record")
    -- A ninth pass keeps wrapping rather than retiring, which is 64 further records.
    for _ = 1, 64 do runtime:tick({}, 0) end
    assert(runtime:is_active() and slot.function_state == ActiveAttack.FUNCTION_WRAPPING)
    assert(queries() == 1 + 7 + 1 + 64, "the wrap applied " .. queries() .. " records")
end

-- bank01 attackObjectFunction08 $531d..$5358: state 8 moves along the facing's fixed vector, and the
-- direction byte it writes afterwards is the facing code, not the sprite selector that table row
-- carries.
local function assert_state_eight_steers()
    local runtime = AttackRuntime.new()
    local queries = { count = 0 }
    runtime:configure(nil, nil, function() return ANCHOR end,
        function() queries.count = queries.count + 1; return { ok = true, allowed = true } end)
    local steering = steering_frame()
    assert(runtime:begin(steering, steering.programs[1], 0, ANCHOR, {}))
    local slot = runtime.slots[1]
    -- The launch frame applied the entry record and converted the slot into the steering state.
    assert(slot.function_state == ActiveAttack.FUNCTION_STEERING, "the entry did not convert to 08")
    local sample = slot:sample()
    assert(sample.x == 64 and sample.y == 64, "the entry record did not land on the anchor")
    assert(queries.count == 1, "the launch frame made " .. queries.count .. " placement queries")

    runtime:tick({}, 1)
    sample = slot:sample()
    assert(sample.x == 67 and sample.y == 64, "east steering moved " .. sample.x .. "/" .. sample.y)
    assert(sample.sprite_direction == 0x01 and sample.direction == 0x01)

    runtime:tick({}, 8)
    sample = slot:sample()
    assert(sample.x == 67 and sample.y == 67, "south steering moved " .. sample.x .. "/" .. sample.y)

    runtime:tick({}, 5)
    sample = slot:sample()
    assert(sample.x == 69 and sample.y == 65,
        "northeast steering moved " .. sample.x .. "/" .. sample.y)
    assert(sample.sprite_direction == 0x81, "the sprite selector is not the table row's $81")
    assert(sample.direction == 0x05, "the direction byte did not take the facing code it indexed with")

    -- A facing with no steer-table row takes bank01 $5316's A=0/DE=0 default: it moves nothing and
    -- presents selector $00.
    runtime:tick({}, 3)
    sample = slot:sample()
    assert(sample.x == 69 and sample.y == 65, "an unmapped facing moved the attack object")
    assert(sample.sprite_direction == 0x00, "an unmapped facing did not present selector $00")
    assert(sample.direction == 0x03, "the direction byte did not take the unmapped facing code")
end

-- bank00 moveGridlessObject's tile seam runs when a record is applied, not once per tick.
local function assert_placement_frequency()
    local runtime, slot, queries = wrapping_runtime(8, 3)
    local function applied() return slot:sample().tile_collision_calls end
    local base = queries()
    -- The launch frame applied record one, so the speed timer is counting down from 3 and both
    -- tallies already stand at one.
    for tick = 1, 2 do
        runtime:tick({}, 0)
        assert(slot.speed_timer == 3 - tick and applied() == 1 and queries() == base,
            "a steady tick queried the placement seam")
    end
    runtime:tick({}, 0)
    assert(queries() == base + 1 and applied() == 2,
        "the record application did not query exactly once")
    for _ = 1, 2 do runtime:tick({}, 0) end
    assert(queries() == base + 1, "the following steady ticks queried the seam again")
    runtime:tick({}, 0)
    assert(queries() == base + 2 and applied() == 3,
        "the second record application did not query once")
    slot:reset_call_counts()
    assert(applied() == 0, "resetting the call counts left the seam's own tally behind")
end

-- bank01 playerUseWeaponOrItem $59d0: the frame header's byte 3 names the slot.
local function assert_slot_comes_from_the_frame_header()
    for _, object_id in ipairs({ 0, 3, 6 }) do
        local definition = frame(1, object_id, 0x48)
        definition.programs[1] = program(wrapping_records(2))
        local runtime = AttackRuntime.new()
        runtime:configure(nil, nil, function() return ANCHOR end,
            function() return { ok = true, allowed = true } end)
        assert(runtime:begin(definition, definition.programs[1], 0, ANCHOR, {}))
        for index = 1, AttackRuntime.SLOT_COUNT do
            local slot = runtime.slots[index]
            if index == object_id + 1 then
                assert(slot and slot.slot == object_id,
                    "the attack is not in the slot its frame header names")
            else
                assert(slot == nil, "the attack was written into slot " .. (index - 1))
            end
        end
    end
    local definition = frame(1, AttackRuntime.SLOT_COUNT, 0x48)
    definition.programs[1] = program(wrapping_records(2))
    local runtime = AttackRuntime.new()
    runtime:configure(nil, nil, function() return ANCHOR end,
        function() return { ok = true, allowed = true } end)
    assert(not runtime:begin(definition, definition.programs[1], 0, ANCHOR, {}),
        "a frame header naming a slot outside the table was accepted")
end

-- bank00 initSpecialAttackTimer $2ec9: the special attack's own 480-tick budget ends the slot, and
-- nothing else does -- the state-3 wrap never retires on its own.
local function assert_special_attack_budget_expires_the_slot()
    local runtime, slot = wrapping_runtime(8)
    assert(runtime:special_timer_remaining() == 0, "an ordinary attack carries a special budget")
    local special = AttackRuntime.new()
    special:configure(nil, nil, function() return ANCHOR end,
        function() return { ok = true, allowed = true } end)
    local definition = frame(1, 2, 0x48)
    definition.programs[1] = program(wrapping_records(8))
    assert(special:begin(definition, definition.programs[1], 0, ANCHOR, {}, {}))
    assert(special:special_timer_remaining() == AttackRuntime.SPECIAL_ATTACK_TICKS,
        "a special attack does not carry the 480-tick budget")
    assert(AttackRuntime.SPECIAL_ATTACK_TICKS == 480)
    for _ = 1, AttackRuntime.SPECIAL_ATTACK_TICKS - 1 do special:tick({}, 0) end
    assert(special:special_timer_remaining() == 1, "the budget expired early")
    assert(special:is_active(), "the budget retired the slot before it ran out")
    special:tick({}, 0)
    assert(special:special_timer_remaining() == 0, "the budget did not expire")
    assert(not special:is_active(), "the expired budget left the slot alive")
    -- The ordinary attack has no budget, so the same 480 passes only ever leave it wrapping.
    for _ = 1, AttackRuntime.SPECIAL_ATTACK_TICKS do runtime:tick({}, 0) end
    assert(runtime:is_active() and slot.function_state == ActiveAttack.FUNCTION_WRAPPING,
        "the state-3 wrap retired without any budget to retire it")
    assert(runtime:special_timer_remaining() == 0)
end

-- A control byte this port does not model refuses with its reason; it never takes the normal path.
local function assert_unmapped_control_bytes_refuse()
    -- Bit 2 and control kind 5 apply the record and then refuse on the conversion, so the seam has
    -- already run once. Control bit 3 is NOT in this set: it is the modelled +$10 follow-up frame,
    -- asserted separately below, because the guest enters it rather than refusing on it.
    local cases = {
        { control = 0x04, reason = "control bit 2", queries = 1 },
        { control = 0x05, reason = "control kind 5", queries = 1 },
    }
    for _, case in ipairs(cases) do
        local definition = frame(1, 0, 0x48)
        definition.programs[1] = program({ record(case.control, 0x11, 0, 0) })
        local runtime = AttackRuntime.new()
        local tally = { count = 0 }
        runtime:configure(nil, nil, function() return ANCHOR end,
            function() tally.count = tally.count + 1; return { ok = true, allowed = true } end)
        -- The launch frame applies the entry record, so a control byte this port does not model
        -- refuses from begin() itself rather than from the first tick.
        assert(not runtime:begin(definition, definition.programs[1], 0, ANCHOR, {}))
        local message = runtime.last_error
        assert(type(message) == "string" and message:find(case.reason, 1, true),
            "control byte " .. string.format("$%02x", case.control) .. " did not refuse with its "
            .. case.reason .. " reason, but " .. tostring(message))
        assert(not runtime:is_active(), "a refused control byte left the attack alive")
        assert(tally.count == case.queries,
            "a refused control byte ran the collision seam " .. tally.count .. " times")
    end
    -- The kind-5 flying sword is a conversion the state-1 owner names, so a control byte that is
    -- otherwise ordinary still has to refuse rather than fall through to the next record.
    local definition = frame(1, 0, 0x48)
    definition.programs[1] = program({ record(0x05, 0x11, 0, 0), record(0x00, 0x12, 0, 0) })
    local runtime = AttackRuntime.new()
    runtime:configure(nil, nil, function() return ANCHOR end,
        function() return { ok = true, allowed = true } end)
    assert(not runtime:begin(definition, definition.programs[1], 0, ANCHOR, {}))
    assert(runtime.last_error and runtime.last_error:find("control kind 5", 1, true))
    -- Control bit 3 is the +$10 follow-up: the record applies normally and the slot publishes the
    -- follow-up animation type instead of refusing.
    local follow = frame(1, 0, 0x48)
    -- Only a frame that names its animation type can publish the +$10 follow-up; a decoded frame
    -- always does, and AttackRuntime:begin refuses to guess the type without one.
    follow.animation_type = 1
    follow.programs[1] = program({ record(0x08, 0x11, 0, 0) })
    local follow_runtime = AttackRuntime.new()
    follow_runtime:configure(nil, nil, function() return ANCHOR end,
        function() return { ok = true, allowed = true } end)
    assert(follow_runtime:begin(follow, follow.programs[1], 0, ANCHOR, {}))
    assert(follow_runtime.last_error == nil, "control bit 3 refused: " .. tostring(follow_runtime.last_error))
    local follow_slot = follow_runtime.slots[1]
    assert(follow_slot ~= nil, "the launched slot is missing from the table")
    assert(follow_slot:follow_up_type() == follow.animation_type + 0x10,
        "control bit 3 did not publish the +$10 follow-up type")
    assert(follow_runtime:is_active(), "control bit 3 retired the slot instead of following up")
end

function Selftest.run()
    assert_state_three_wraps()
    assert_state_eight_steers()
    assert_placement_frequency()
    assert_slot_comes_from_the_frame_header()
    assert_special_attack_budget_expires_the_slot()
    assert_unmapped_control_bytes_refuse()
    return true
end

return Selftest