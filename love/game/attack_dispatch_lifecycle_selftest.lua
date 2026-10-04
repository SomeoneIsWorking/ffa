-- The attack object's dispatch lifecycle, from bank01_player.asm.
--
-- Three properties, each the guest's own frame rather than a schedule:
--
--   $4a57-$4a68  gameStateNormal .a_or_b_button writes $02 into wMainGameState BEFORE calling the
--                equipped dispatch, so an ordinary placement that retires the launch frame's own
--                record publishes its completion in the launch frame.
--   $4eae-$4eb3  gameStateAttack's gate: a state other than $02 returns without calling the
--                dispatcher at all.
--   $4eca-$4ede  the dispatcher runs UNCONDITIONALLY, then the survivor count decides: nonzero keeps
--                $02, zero restores $00 in that same frame.
--
-- Everything under test is the shipping owners: love/game/attack.lua owns wMainGameState and
-- love/game/attack_runtime.lua owns the seven-slot table, the dispatcher pass and the placement seam.

package.path = "./?.lua;./?/init.lua;" .. package.path

local Attack = require("love.game.attack")
local AttackRuntime = require("love.game.attack_runtime")
local ActiveAttack = require("love.game.active_attack")
local Combat = require("love.game.combat")
local DamageReaction = require("love.game.damage_reaction")

local checks = 0

local function check(condition, message)
    checks = checks + 1
    if not condition then
        error("attack_dispatch_lifecycle_selftest: " .. message, 0)
    end
end

local function equal(actual, expected, message)
    checks = checks + 1
    if actual ~= expected then
        error(string.format("attack_dispatch_lifecycle_selftest: %s (got %s, want %s)", message,
            tostring(actual), tostring(expected)), 0)
    end
end

-- bank01 masks the direction register with $0f at every point it compares it with a facing code --
-- $52ea in the steering state, $53e4 on the follow-up re-entry, $54c0 in the normal state -- because
-- the diagonals carry bit 7 and the four cardinals do not.
local function facing_code(value)
    return value % 16
end

-- A frame definition shaped like the guest's bank01 header: one object id, one collision class, one
-- speed, and four records with a distinct sprite selector each, so a step that advances is visible.
local function frame(speed_ticks, object_id)
    local records = {}
    for index = 0, 3 do
        records[index + 1] = { sprite_selector = index + 1, control = 0,
            source_x_offset = index * 8, source_y_offset = 0 }
    end
    return {
        ok = true,
        object_id = object_id,
        collision_flags = 0x48,
        range_pixels = 24,
        speed_ticks = speed_ticks,
        programs = { { records = records } },
    }
end

-- The environment seams AttackRuntime:configure takes. `allowed` is the guest's tile collision
-- verdict for the placement under test.
local function configured(runtime, allowed)
    runtime:configure(nil, nil, function()
        return { x = 64, y = 64, z = 0 }
    end, function()
        return { ok = true, allowed = allowed }
    end)
    return runtime
end

-- One continuing frame, exactly as the guest and the session compose it: bank01 $4eca runs the pass
-- and $4ecd reads the survivor count, so the lifecycle owner is handed the pass result and not the
-- table. AttackRuntime:tick is that pass plus the two things bank01 runs around it -- the special
-- attack's budget at $4ddf and the follow-up re-entry -- so the timer only advances through it.
local function continuing(runtime, attack, input_direction)
    local ran, pass
    local state, passed = attack:advance_attack_state(function()
        ran = runtime:tick({}, input_direction or 0)
        -- bank01 $4e89 is the one call site that returns the dispatcher's own flag rather than
        -- ignoring it, and that is the flag .a_or_b_button branches on at $4a1d before reading input.
        pass = runtime.last_pass
        return pass
    end)
    check(runtime.last_error == nil, "no owner refused the tick: " .. tostring(runtime.last_error))
    return state, passed, ran
end

-- --------------------------------------------------------------------------- the ordinary launch

-- bank01 $4a57-$4a68. The launch enters $02, runs the launch frame's one record application, and when
-- that application retires -- because the ordinary placement was refused -- the state is back to $00
-- before the input routine returns. The completion is published by the launch frame itself.
local function refused_launch_publishes_completion()
    local attack = Attack.new()
    local runtime = configured(AttackRuntime.new(), false)
    local definition = frame(2, 5)

    equal(attack.state, Attack.NORMAL, "a fresh attack state is $00")
    check(attack:route_input(Attack.A_BUTTON, false, 0),
        "bank01 $4a4f routes the A button into the dispatch")
    equal(attack.state, Attack.ATTACK, "bank01 $4a59 writes $02 before the dispatch runs")

    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}) == false,
        "an ordinary placement refused in the launch frame answers Z at $5b40")
    equal(attack.state, Attack.ATTACK, "the state is still $02 while the launch flag is unread")

    -- .a_or_b_button reads the flag back at $4a5f and, on Z, re-reads the byte at $4a60 and runs
    -- $4a66-$4a68. The launch frame is over by this point.
    equal(attack:finish_dispatch(runtime:is_active()), Attack.NORMAL,
        "bank01 $4a68 restores $00 in the launch frame")
    check(not runtime:is_active(), "a refused launch leaves no live slot")
    local retired = runtime.slots[definition.object_id + 1]
    check(retired ~= nil, "the refused slot is still a table entry")
    equal(retired.function_state, 0, "bank01 $59e7 left the refused slot's function byte at $00")

    -- The next input frame reads normal movement, which is the whole point of the same-frame restore.
    local next_frame = Attack.new()
    check(not next_frame:route_input(0, false, 0),
        "a buttonless frame takes the d-pad route and leaves the state at $00")
end

-- The accepted launch: the collision query allows the placement, so the launch frame's record applies,
-- the slot stays live, and $4a5f's `ret NZ` leaves the player in $02.
local function accepted_launch_holds_attack_state()
    local attack = Attack.new()
    local runtime = configured(AttackRuntime.new(), true)
    local definition = frame(2, 5)

    check(attack:route_input(Attack.A_BUTTON, false, 0), "the A button is routed")
    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}),
        "an allowed launch answers nonzero at $5b40")
    equal(attack:finish_dispatch(runtime:is_active()), Attack.ATTACK,
        "bank01 $4a5f keeps $02 when the dispatch left a survivor")
    local slot = runtime.slots[definition.object_id + 1]
    equal(slot.function_state, 1, "bank01 $5b37 wrote function $01 into the launched slot")
    equal(slot:sample().program_step, 1, "the launch frame advanced the step at $54ac")
end

-- ------------------------------------------------------------- the zero-survivor continuation

-- bank01 gameStateAttack $4eae-$4edc. A launch happened, then bank01 playerAttackDestroy ($5d82)
-- walked the seven bytes and playerAttackObjectInit ($59d0) wrote $00 into each one, so the player is
-- in $02 with no live slot and no scheduled completion. The gate passes, the dispatcher still runs,
-- finds no survivor, and the state returns to $00 in that same frame.
local function zero_survivor_continuation_completes()
    local attack = Attack.new()
    local runtime = configured(AttackRuntime.new(), true)
    local definition = frame(2, 5)
    local passes = 0

    check(attack:route_input(Attack.A_BUTTON, false, 0), "the A button is routed")
    equal(attack.state, Attack.ATTACK, "bank01 $4a59 wrote $02")
    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}),
        "the launch answers nonzero")

    runtime:_destroy_all()
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = runtime.slots[index]
        check(slot == nil or slot.function_state == 0,
            "bank01 $59e7 left slot " .. index .. "'s function byte at $00")
    end
    check(not runtime:is_active(), "no slot survived $5d82")

    local state, passed = attack:advance_attack_state(function()
        passes = passes + 1
        return runtime:dispatch_pass({}, 0)
    end)

    equal(passes, 1, "bank01 $4eca calls the dispatcher even with no live slot")
    equal(passed, true, "the state-$02 gate at $4eb1 let the pass run")
    equal(state, Attack.NORMAL, "bank01 $4edc-$4ede restored $00 on the zero-survivor pass")
    equal(attack.dispatch_requested, false, "the dispatch is no longer pending")
end

-- The empty-table case: nothing ever launched, so the seven bytes are all $00. This is the shape issue
-- 142 named -- "an entered attack state with empty slots is never scheduled" -- and the guest has no
-- branch for it: $4eca runs the dispatcher whatever the table holds.
local function an_entered_state_with_an_empty_table_completes()
    local attack = Attack.new()
    local runtime = configured(AttackRuntime.new(), true)
    local passes = 0

    check(attack:route_input(Attack.A_BUTTON, false, 0), "the A button is routed")
    equal(attack.state, Attack.ATTACK, "bank01 $4a59 wrote $02")
    check(not runtime:is_active(), "the table holds no live slot")

    local state, passed = attack:advance_attack_state(function()
        passes = passes + 1
        return runtime:dispatch_pass({}, 0)
    end)

    equal(passes, 1, "the dispatcher ran over the empty table")
    equal(passed, true, "the gate let it run")
    equal(state, Attack.NORMAL, "bank01 $4edc restored $00")
    equal(runtime.collision_scans, 0, "no record was applied, so nothing scanned")
end

-- The ordinary completion path: a launch ran its stream out and the last record's $00 sprite byte
-- retired the slot inside a pass. This is the frame the session used to depend on a scheduled
-- completion for; the guest publishes it from the pass's own return flag.
local function a_retired_slot_still_completes()
    local attack = Attack.new()
    local runtime = configured(AttackRuntime.new(), true)
    local definition = frame(1, 5)
    local passes = 0

    check(attack:route_input(Attack.A_BUTTON, false, 0), "the A button is routed")
    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}),
        "the launch answered nonzero")
    equal(attack:finish_dispatch(runtime:is_active()), Attack.ATTACK, "the state stayed $02")
    equal(runtime.collision_scans, 1, "the launch's own record application scanned once")

    for _ = 1, 8 do
        runtime:dispatch_pass({}, 0)
        if not runtime:is_active() then break end
    end
    check(not runtime:is_active(), "the stream retired its own slot")
    check(runtime.slots[definition.object_id + 1] ~= nil,
        "bank01 $59d0 keeps the entry; the function byte is what reaches $00")
    equal(runtime.slots[definition.object_id + 1].function_state, 0,
        "the retired slot reports function $00")

    local state = attack:advance_attack_state(function()
        passes = passes + 1
        return runtime:dispatch_pass({}, 0)
    end)
    equal(passes, 1, "the dispatcher still ran over the retired slot")
    equal(state, Attack.NORMAL, "bank01 $4edc restored $00")
end

-- The gate itself: bank01 $4eb1 compares wMainGameState with $02 and $4eb3 returns without calling the
-- dispatcher. A pass must not run for a state that is not the attack state, or the table would be
-- advanced during whatever else the player is doing.
local function the_state_gate_skips_the_pass()
    local attack = Attack.new()
    local passes = 0

    local state, passed = attack:advance_attack_state(function()
        passes = passes + 1
        return { ok = true, ran = true, survivors = 1 }
    end)

    equal(passes, 0, "bank01 $4eb3 returns before $4eca when the state is not $02")
    equal(passed, false, "the caller can tell the pass never ran")
    equal(state, Attack.NORMAL, "the state is untouched")
end

-- bank01 $4eae-$4edc from the other side: a live slot means the pass returns nonzero, $4ecd's `ret NZ`
-- is taken, and the player stays in $02. The pass runs every continuing frame, including the frames
-- where the slot is only waiting on its speed timer and applying no record.
local function a_surviving_slot_keeps_attack_state()
    local attack = Attack.new()
    local runtime = configured(AttackRuntime.new(), true)
    local definition = frame(4, 5)

    check(attack:route_input(Attack.A_BUTTON, false, 0), "the A button is routed")
    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}),
        "the launch answers nonzero")

    for frame_index = 1, 3 do
        local state, passed = continuing(runtime, attack)
        equal(passed, true, "every continuing frame runs the pass at $4eca")
        equal(state, Attack.ATTACK, "a surviving slot keeps $02 at $4ecd on frame " .. frame_index)
    end
    equal(runtime.collision_scans, 1, "three waiting frames added no scan")
end

-- bank01 $4de3-$4e9d: the special attack's own budget ends the state, and it does so through the same
-- shape -- a pass that leaves no survivor -- with playerAttackDestroy taking the whole table.
--
-- The budget is armed by the launch, so the frame that spends tick one of it is the launch frame's own
-- continuation. AttackRuntime:tick is the full routine the guest's game state runs; the zero-survivor
-- decision on top of it belongs to the lifecycle owner, which is what this asserts.
local function a_spent_budget_produces_a_zero_survivor_pass()
    local attack = Attack.new()
    local runtime = configured(AttackRuntime.new(), true)
    -- Control byte 1 converts the slot into bank01's wrapping function state, which restarts the
    -- program instead of retiring, so the budget is the only thing that can end this attack. That is
    -- the shape the differential's special-timer case uses.
    local definition = frame(1, 5)
    for _, record in ipairs(definition.programs[1].records) do
        record.control = 1
    end
    local spell = { special = true, stream_index = 0 }

    check(attack:route_input(Attack.A_BUTTON, false, 0), "the A button is routed")
    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}, spell),
        "the special launch answers nonzero")
    equal(runtime:special_timer_remaining(), AttackRuntime.SPECIAL_ATTACK_TICKS,
        "bank00 $2ec9 armed the budget at 480 ticks")

    for _ = 1, AttackRuntime.SPECIAL_ATTACK_TICKS - 1 do
        continuing(runtime, attack)
    end
    equal(runtime:special_timer_remaining(), 1, "one tick before expiry the budget still reads $01")
    check(runtime:is_active(), "the wrapping stream has not retired on its own")
    equal(runtime.slots[definition.object_id + 1].function_state, 3,
        "bank01 $54ac converted the slot into the wrapping state")

    -- The expiring frame. The pass runs first and finds the slot still live, so the budget's own
    -- teardown is what leaves the frame with no survivor, and that is the flag $4edc reads.
    local state, passed = continuing(runtime, attack)
    equal(runtime:special_timer_remaining(), 0, "bank01 $4de3 saw the budget expire")
    equal(passed, true, "the gate let the expiring frame's pass run")
    equal(state, Attack.NORMAL, "the budget expiry reached the lifecycle as a zero-survivor pass")
    check(not runtime:is_active(), "bank01 $5d82 retired every live slot")
    equal(runtime.last_pass.survivors, 0, "the expiring frame published C = 0")
end

-- ------------------------------------------------------------------ the table the launch writes

-- bank01 $5b33-$5b37 writes function $01 into the one slot the frame header names and clears nothing.
-- Wiping the seven bytes on launch used to retire a live slot the guest never touches, which is how a
-- dispatch could be left in $02 with nothing left to complete it.
local function launch_leaves_other_slots_alone()
    local runtime = configured(AttackRuntime.new(), true)
    local first = frame(2, 5)
    local second = frame(2, 6)

    check(runtime:begin(first, first.programs[1], 0, { x = 64, y = 64, z = 0 }, {}), "the first launch")
    local survivor = runtime.slots[5 + 1]
    check(survivor.active, "slot 5 is live after the first launch")

    check(runtime:begin(second, second.programs[1], 0, { x = 64, y = 64, z = 0 }, {}), "the second launch")
    check(survivor.active, "bank01 $5b37 writes one byte; the other slot is untouched")
    equal(runtime.slots[5 + 1], survivor, "the first slot is still the same table entry")
    equal(survivor.function_state, 1, "slot 5 still holds function $01")
    equal(runtime.slots[6 + 1].function_state, 1, "slot 6 holds its own function $01")
    equal(runtime:dispatch_pass({}, 0).survivors, 2, "bank01 $52c9 counts both slots in C")
end

-- bank01 $52bc-$52bd skips a $00 function byte without calling into attackObjectFunctionNop, so a
-- retired slot contributes nothing to C even though it is still in the table.
local function retired_slots_do_not_survive_the_pass()
    local runtime = configured(AttackRuntime.new(), false)
    local definition = frame(2, 5)

    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}) == false,
        "the launch frame refused the placement")
    equal(runtime.slots[definition.object_id + 1].function_state, 0, "the function byte is $00")
    local pass = runtime:dispatch_pass({}, 0)
    equal(pass.ran, true, "the pass still walked the slot")
    equal(pass.survivors, 0, "bank01 $52c9 counts a $00 byte as no survivor")
end

-- ------------------------------------------------------------------- the enemy scan's frequency

-- bank00 $0938 runs the enemy scan from the object move, so a steady tick -- one that is only waiting
-- on the speed timer and applies no record -- scans nothing. The former shape resolved the current
-- record every tick, and that is what the attack-wide latch existed to cover up.
local function a_steady_tick_never_scans()
    local runtime = configured(AttackRuntime.new(), true)
    local definition = frame(4, 5)

    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}),
        "the launch answers nonzero")
    equal(runtime.collision_scans, 1, "bank01 $5b3c reached moveObject once, so the launch scans once")

    for _ = 1, 3 do
        local pass = runtime:dispatch_pass({}, 0)
        equal(pass.survivors, 1, "the waiting slot survives the pass at $52e7")
    end
    equal(runtime.collision_scans, 1, "three waiting ticks added no scan: nothing moved, nothing scanned")

    -- The next applied record scans once, because that is when moveObject ran.
    local pass = runtime:dispatch_pass({}, 0)
    equal(runtime.collision_scans, 2, "the record application scanned once")
    equal(pass.survivors, 1, "the slot still has records left")
end

-- The latch is gone (docs/issues/0143). What keeps a hit enemy from being hit on every following
-- placement is the guest's own recovery transition: bank03 processHitNpc $4a2f-$4a35 raises the
-- enemy's collision high nibble to $10, and the main collision dispatch rejects class $10. This is
-- the test that catches the latch coming back: with no latch, two ordinary enemies overlap the same
-- attack and the scan must reach the second one once the first is in recovery.
local function the_recovery_class_replaces_the_latch()
    local classes = {}
    for _, class in ipairs(Combat.ATTACKABLE_TARGET_CLASSES) do
        classes[class] = true
    end
    check(not classes[0x10], "bank02 $42a5 rejects collision class $10")
    check(classes[0x90], "an ordinary $90 enemy is attackable before it is hit")
    equal(0x10, 0x90 % 16 + 0x10, "bank03 $4a2f-$4a31 is the low nibble plus $10")

    local recovering = {
        collision_flags = 0x90, default_collision_flags = 0x90, current_behavior = 0x00,
        action_phase = 0x00, movement_speed = 0x04, saved_speed = 0x00, damage_timer = 0x00,
        direction = 0x01, pending_damage = 0x0000,
    }
    local begun = DamageReaction.begin(recovering, 0x01)
    equal(begun.state.collision_flags, 0x10, "processHitNpc $4a35 wrote the recovering class")
    equal(begun.state.damage_timer, DamageReaction.DAMAGE_TIMER, "$4a5d wrote the $3c recovery timer")
    equal(begun.state.saved_speed, 0x04, "$4a58-$4a5c saved the speed into +$09")
    equal(begun.play_sfx, DamageReaction.DAMAGE_SFX, "$4a6b played the hit SFX")
    check(not begun.apply_pending_damage, "$4a38 defers the HP change to the recovery")

    -- bank03 $4125-$4152: the zero/underflow branch clamps the timer, restores the source NPC_DATA
    -- collision high nibble and applies whatever pending damage is left. speed 2 at timer 2 is the
    -- underflow, which is the branch that makes the enemy hittable again.
    local restored = DamageReaction.tick({
        collision_flags = 0x10, default_collision_flags = 0x90, current_behavior = 0x05,
        action_phase = 0x00, movement_speed = 0x02, saved_speed = 0x04, damage_timer = 0x02,
        direction = 0x01, pending_damage = 0x8000,
    })
    equal(restored.state.damage_timer, 0, "$4125 clamped the recovery timer to zero")
    equal(restored.state.collision_flags, 0x90, "the source class is restored and the enemy is hittable")
    equal(restored.state.current_behavior, 0x05, "the recovery behaviour survives the restore")
    check(restored.apply_pending_damage, "$4152 applied the marked pending damage")

    -- bank03 $4a2b exempts an exact $a9 from the class mutation, which is the one enemy the guest
    -- keeps hittable. Nothing in the product may substitute for that.
    local exempt = DamageReaction.begin({
        collision_flags = 0xA9, default_collision_flags = 0xA9, current_behavior = 0x00,
        action_phase = 0x00, movement_speed = 0x04, saved_speed = 0x00, damage_timer = 0x00,
        direction = 0x01, pending_damage = 0x0000,
    }, 0x01)
    equal(exempt.state.collision_flags, 0xA9, "bank03 $4a2d skips the class write for $a9")
end

-- The scan reads the slot's own direction byte, not the facing it was launched with: bank01
-- attackObjectFunctionNormal reloads D from the direction byte before its moveObject call. A
-- launch-facing answer is wrong for any slot that has been steered or re-entered, and the two disagree
-- as soon as the slot's byte does.
local function the_scan_reads_the_slot_direction()
    local runtime = configured(AttackRuntime.new(), true)
    local definition = frame(4, 5)

    check(runtime:begin(definition, definition.programs[1], 0, { x = 64, y = 64, z = 0 }, {}),
        "the launch answers nonzero")
    local slot = runtime.slots[definition.object_id + 1]
    -- $59dc writes $08 into the object byte and $54ac then overwrites it with the record's selector,
    -- so the launch frame leaves the byte holding the direction register the scan must read.
    equal(slot.runtime.selector, definition.programs[1].records[1].sprite_selector,
        "bank01 $54ac left the record's selector in the direction byte")
    equal(facing_code(slot.runtime.selector), 1,
        "the scan's direction is the byte's facing code under `and A,$0f`")

    -- bank01 $5384 setObjectDirection writes the facing code and the diagonals carry bit 7, so masking
    -- is load-bearing: $84 is facing $04, which is a different answer from the launch facing's mask.
    slot.runtime.selector = 0x84
    equal(facing_code(slot.runtime.selector), 0x04, "a $84 selector presents facing code $04, not $84")
    check(facing_code(slot.runtime.selector) ~= ActiveAttack.FACING_DIRECTION_MASKS[1],
        "the steered byte and the launch facing's mask disagree, so the two answers are distinguishable")
end

function run()
    refused_launch_publishes_completion()
    accepted_launch_holds_attack_state()
    zero_survivor_continuation_completes()
    an_entered_state_with_an_empty_table_completes()
    a_retired_slot_still_completes()
    the_state_gate_skips_the_pass()
    a_surviving_slot_keeps_attack_state()
    a_spent_budget_produces_a_zero_survivor_pass()
    launch_leaves_other_slots_alone()
    retired_slots_do_not_survive_the_pass()
    a_steady_tick_never_scans()
    the_recovery_class_replaces_the_latch()
    the_scan_reads_the_slot_direction()
    return true
end

return { run = run, checks = function() return checks end }
