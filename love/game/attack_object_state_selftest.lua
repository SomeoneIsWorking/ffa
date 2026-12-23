-- Attack-object state machine selftest: the state-3 wrap, the state-8 steering table, the placement
-- frequency, the seven-slot table, the special attack budget, the thrown weapon and the frame launched
-- beside another. It uses synthetic frame headers and record streams so it asserts the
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
    assert(special:begin(definition, definition.programs[1], 0, ANCHOR, {}, { special = true }))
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

local function free_runtime()
    local runtime = AttackRuntime.new()
    runtime:configure(nil, nil, function() return ANCHOR end,
        function() return { ok = true, allowed = true } end)
    return runtime
end

-- jr_01_55a9 and attackObjectFunction02 $53f2: control bit 2 throws the slot from the player's place at the
-- record's speed, the launch counts no survivor, and the flight ends at the picture's edge. With the low bits 5
-- it also asks for the flying sword's state.
local function assert_a_throw_flies_to_the_edge()
    for control, state in pairs({ [0x04] = false, [0x05] = ActiveAttack.STATE_FLYING_SWORD }) do
        local definition, thrown = frame(2, 1, 0x48), record(control, 6)
        thrown.flight = { record(0, 0x11, -4, 2), record(0, 0x21, 4, 2) }
        definition.programs[1] = program({ thrown })
        local runtime = free_runtime()
        assert(not runtime:begin(definition, definition.programs[1], 0, ANCHOR, {}), "a throw counted a survivor")
        assert(runtime.last_error == nil and runtime:is_active(), tostring(runtime.last_error))
        assert((runtime.requested_state or false) == state, "the throw asked for the wrong player state")
        local sample = runtime.slots[2]:sample()
        assert(sample.function_state == ActiveAttack.FUNCTION_THROWN and sample.collision_flags == 0x4A
            and sample.x == 64 + 6 + 2 and sample.y == 64 - 4, "the flight does not start from the player")
        runtime:tick({}, 0)
        sample = runtime.slots[2]:sample()
        assert(sample.x == 64 + 12 + 2 and sample.y == 64 + 4, "the flight's second record is misplaced")
        for _ = 1, 40 do runtime:tick({}, 0) end
        assert(not runtime:is_active(), "the flight did not end at the edge")
    end
end

-- advanceAttackFrameAndCallFunctionNormal $5b46: control bit 3 starts the frame $10 on in its own slot, and
-- both go on.
local function assert_control_bit_three_launches_beside()
    local first, beside = frame(1, 0, 0x48), frame(1, 1, 0x40)
    first.animation_type, beside.animation_type = 1, 0x11
    first.programs[1] = program({ record(0x08, 0x11, 0, 0), record(0, 0x11, 0, 0) })
    beside.programs[1] = program({ record(0, 0x11, 0, 8), record(0, 0x11, 0, 8) })
    local runtime = free_runtime()
    runtime:set_frames(function(frame_type) return frame_type == 0x11 and beside or nil, "absent" end)
    assert(runtime:begin(first, first.programs[1], 0, ANCHOR, {}), tostring(runtime.last_error))
    assert(runtime.slots[1].active and runtime.slots[2].active and runtime.slots[2]:sample().x == 72,
        "the frame beside did not start in its own slot")
    -- A frame the table does not have refuses by its type instead of going on alone.
    local alone = free_runtime()
    alone:set_frames(function() return nil, "absent" end)
    assert(not alone:begin(first, first.programs[1], 0, ANCHOR, {})
        and alone.last_error:find("$11", 1, true), tostring(alone.last_error))
end

function Selftest.run()
    assert_state_three_wraps()
    assert_state_eight_steers()
    assert_placement_frequency()
    assert_slot_comes_from_the_frame_header()
    assert_special_attack_budget_expires_the_slot()
    assert_a_throw_flies_to_the_edge()
    assert_control_bit_three_launches_beside()
    return true
end

return Selftest
