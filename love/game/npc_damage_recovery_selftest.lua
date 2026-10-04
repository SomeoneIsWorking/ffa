local DamageReaction = require("love.game.damage_reaction")
local NpcRuntime = require("love.game.npc_runtime")
local Target = require("love.game.target")

-- Asserts the defeat transition the NPC damage-recovery differential compares: damageNpc's .killed
-- branch (bank03 03:48fb: ld DE,$0004 / ld A,$00 / ld [HL+],A / ld [HL+],A) runs after subHPNpc has
-- written the HP word and left Z set, so it zeroes wNpcRuntimeData+4 (behaviour) and +5 (action
-- phase) itself. processNpcDeath is reached later and only runs the reward transaction and
-- destroyNPC, so the clearing belongs to the damage application, not to the death transaction.
local Selftest = {}

local function target(overrides)
    local values = {
        object_id = 7, current_hp = 8, pending_damage = 0x8008, behavior_delay = 1,
        movement_speed = 1, default_movement_speed = 1, damage_timer = 0x2C, saved_speed = 5,
        pending_pose_selector = 0xFF, action_counter = 0, status_flags = 0,
        collision_flags = 0x19, default_collision_flags = 0x91, current_behavior = 0x20,
        action_phase = 3, direction = 0x91, kind = "source_npc",
    }
    for key, value in pairs(overrides or {}) do
        values[key] = value
    end
    local entry, entry_error = Target.new(values)
    assert(entry, tostring(entry_error))
    return entry
end

-- $404b decrements the behaviour delay, $404e/$404f reload it from the movement speed, and $405b calls
-- npcDamageKnockback, which reaches the reversal branch at the $2c threshold and reports that the
-- pending damage is due. This is the one tick on which the guest applies damage.
local function recovery_tick(entry)
    local timer = entry:tick_behavior_timer()
    assert(timer.phase == "ready" and entry.behavior_delay == entry.movement_speed,
        "the recovery tick was not the guest's due tick")
    local recovery = DamageReaction.tick(entry)
    assert(recovery.ok and recovery.apply_pending_damage,
        "the $2c recovery tick did not report the pending damage as due")
    for key, value in pairs(recovery.state) do
        entry[key] = value
    end
    return entry
end

-- The kill: $48fb zeroes both action bytes, and only on the applied, non-zero-damage, zero-HP path.
local function kill_clears_the_action_bytes()
    local entry = recovery_tick(target({ current_behavior = 0x20, action_phase = 3 }))
    assert(entry.current_behavior ~= 0 and entry.action_phase ~= 0,
        "the $48fb branch's precondition was not a non-zero behaviour/action pair")
    local applied = entry:apply_pending_damage()
    assert(applied.applied and applied.damage == 8 and applied.remaining_hp == 0 and applied.defeated,
        "the queued $0008 damage did not kill an eight-HP target")
    assert(entry.current_hp == 0 and entry.pending_damage == 0,
        "the guest's pending-damage word and HP word were not both written")
    assert(entry.current_behavior == 0 and entry.action_phase == 0,
        "a defeated NPC kept its behaviour and action-phase bytes")

    -- Any surviving pair of action bytes is cleared, not just a zero or one already.
    for _, pair in ipairs({ { 0, 1 }, { 5, 27 }, { 0x20, 0x1F }, { 0xFF, 0xFF } }) do
        local killed = target({ current_behavior = pair[1], action_phase = pair[2] })
        recovery_tick(killed)
        local result = killed:apply_pending_damage()
        assert(result.defeated and killed.current_behavior == 0 and killed.action_phase == 0,
            string.format("a kill at behaviour $%02x/action $%02x left the pair behind",
                pair[1], pair[2]))
    end
end

-- Damage that does not reach zero HP reaches no $48fb: $48fa's `ret NC` leaves both bytes alone.
local function survived_hit_keeps_the_action_bytes()
    for _, damage in ipairs({ 1, 7 }) do
        local entry = recovery_tick(target({ current_hp = 8, pending_damage = 0x8000 + damage,
            current_behavior = 0x20, action_phase = 3 }))
        local applied = entry:apply_pending_damage()
        assert(applied.applied and applied.damage == damage and not applied.defeated
            and entry.current_hp == 8 - damage, "the surviving hit did not spend exactly its damage")
        assert(entry.current_behavior == 0x20 and entry.action_phase == 3,
            string.format("a surviving %d-point hit cleared the action bytes", damage))
    end
end

-- .zeroDamage ($48f2) is a marked word with no damage in its low fifteen bits: it reaches no HP write
-- and therefore no clearing, even on a record whose HP is already zero.
local function zero_damage_touches_nothing()
    local idle = target({ current_hp = 0, pending_damage = 0x8000, current_behavior = 0x20,
        action_phase = 3 })
    local applied = idle:apply_pending_damage()
    assert(applied.applied and applied.damage == 0 and applied.defeated and idle.current_hp == 0,
        "the .zeroDamage path did not report a zero-point hit on an already empty record")
    assert(idle.current_behavior == 0x20 and idle.action_phase == 3,
        "the .zeroDamage early return reached the .killed branch's stores")

    -- An unmarked word never enters damageNpc at all: $414b/$414d/$414e call it only when bit 7 of
    -- the pending-damage high byte is set.
    local unmarked = target({ current_hp = 8, pending_damage = 0, current_behavior = 0x20,
        action_phase = 3 })
    local untouched = unmarked:apply_pending_damage()
    assert(not untouched.applied and untouched.damage == 0 and not untouched.defeated
        and unmarked.current_hp == 8 and unmarked.pending_damage == 0,
        "an unmarked target spent damage")
    assert(unmarked.current_behavior == 0x20 and unmarked.action_phase == 3,
        "an unmarked target lost its action bytes")
end

-- NpcRuntime:tick composes the same transition for a live room NPC: the recovery tick applies the
-- damage, the defeated target is retired, and its action bytes are already clear by then.
local function runtime_retires_a_defeated_target()
    local killed = target({})
    local speed = killed.movement_speed
    local runtime = NpcRuntime.new({ killed })
    local result = runtime:tick({ x = 4, z = 4 }, 19)
    assert(result.ok and #runtime.targets == 1 and killed.active == false,
        "a killed room NPC was not retired by NpcRuntime:tick")
    assert(killed.current_hp == 0 and killed.current_behavior == 0 and killed.action_phase == 0,
        "the retired target did not carry the guest's cleared action bytes")
    assert(killed.damage_timer == DamageReaction.REVERSE_THRESHOLD - speed,
        "the reversal branch did not retire the timer by the pre-recovery movement speed")
    assert(killed.pending_damage == 0, "the retired target kept its pending damage")

    -- A target that is not in its recovery must not be touched at all.
    local idle = target({ current_hp = 8, pending_damage = 0x8008, damage_timer = 0,
        current_behavior = 0x20, action_phase = 3 })
    NpcRuntime.new({ idle }):tick({ x = 4, z = 4 }, 19)
    assert(idle.current_hp == 8 and idle.current_behavior == 0x20 and idle.action_phase == 3,
        "an idle target lost HP or its action bytes")
end

function Selftest.run()
    kill_clears_the_action_bytes()
    survived_hit_keeps_the_action_bytes()
    zero_damage_touches_nothing()
    runtime_retires_a_defeated_target()
    return true
end

return Selftest