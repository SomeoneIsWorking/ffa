local NpcAction = require("love.game.npc_action")
local NpcActor = require("love.game.npc_actor")
local NpcCollisionAdapter = require("love.game.npc_collision_adapter")
local NpcMotion = require("love.game.npc_motion")
local Playfield = require("love.game.playfield")
local Terrain = require("love.world.terrain")

-- Asserts the four guest runtime stores love/game/npc_actor owns for one npcRunBehavior tick:
-- wNpcRuntimeData+6 (bank03 $5513-$5517), the object's direction byte (bank03 $4f14/$4f3b with the
-- phase-two preservation at $4f0a/$4f20), the per-tick behavior delay gate ($404b-$404f) and the
-- direction-byte-to-metasprite-row selection (bank00 $085d-$0875).
local Selftest = {}

local function floor_everywhere(_, destination)
    return destination.y
end

local function entry(overrides)
    local value = {
        object_id = 7, direction = 1, active = true, damage_timer = 0, current_hp = 9,
        movement_speed = 9, default_movement_speed = 9, object_speed = 2, behavior_delay = 1,
        collision_flags = 0x91, default_collision_flags = 0x91, pending_pose_selector = 0xFF,
        action_counter = 0, pose_animation = 0,
        position = { x = 4.9375, y = 0, z = 3.9375 },
    }
    for key, item in pairs(overrides or {}) do
        value[key] = item
    end
    return value
end

local function actor_for(value, floor_query)
    local world = { floor_for_step = floor_query or floor_everywhere,
        source_pixel_position = Terrain.source_pixel_position }
    return NpcActor.new(value, world, nil, nil, nil)
end

-- Owner 1: wNpcRuntimeData+6. The four direction branches of call_03_5499 ($54c4/$54d4/$54e4/$54f4)
-- and their lateral forms ($54ca/$54da/$54ea/$54fa, selected by bit 7 of the record's z byte).
-- Owner 1: wNpcRuntimeData+6. The four direction branches of call_03_5499 ($54c4/$54d4/$54e4/$54f4)
-- and their lateral forms ($54ca/$54da/$54ea/$54fa, selected by bit 7 of the record's z byte).
local function preflight_bytes()
    -- Each row is one wrapper argument whose bank01 $772f record has a known z sign, placed so the
    -- $54fc-$5510 field bounds still hold for all four direction branches.
    local expectations = {
        { action = 0x90, direction = 0x01, byte = 0x81, source = { x = 88, y = 72 } },
        { action = 0x93, direction = 0x01, byte = 0x41, source = { x = 88, y = 80 } },
        { action = 0x90, direction = 0x02, byte = 0x42, source = { x = 88, y = 72 } },
        { action = 0x93, direction = 0x02, byte = 0x82, source = { x = 88, y = 56 } },
        { action = 0x94, direction = 0x04, byte = 0x14, source = { x = 88, y = 72 } },
        { action = 0x95, direction = 0x04, byte = 0x24, source = { x = 88, y = 72 } },
        { action = 0x94, direction = 0x08, byte = 0x28, source = { x = 88, y = 72 } },
        { action = 0x95, direction = 0x08, byte = 0x18, source = { x = 88, y = 72 } },
    }
    for _, expectation in ipairs(expectations) do
        local position = { x = expectation.source.x / 16, y = 0, z = expectation.source.y / 16 }
        local preflight = NpcCollisionAdapter.preflight(expectation.action, 0x91, expectation.source,
            position, expectation.direction, floor_everywhere)
        assert(preflight.ok and preflight.allowed,
            string.format("preflight $%02x direction $%02x did not pass", expectation.action,
                expectation.direction))
        assert(preflight.runtime_direction_byte == expectation.byte,
            string.format("preflight $%02x direction $%02x wrote $%02x, expected $%02x",
                expectation.action, expectation.direction, preflight.runtime_direction_byte,
                expectation.byte))
        end
    -- $5511-$5517 stores the byte only when the guest reached the tile check, so a probe outside the
    -- collision field must leave it unwritten: source (0,0) puts the nearest tile at (-1,-2), and the
    -- $90 record's eight-column offset cannot lift its row back into the field.
    local outside = NpcCollisionAdapter.preflight(0x90, 0x91, { x = 0, y = 0 },
        { x = 0, y = 0, z = 0 }, 0x01, floor_everywhere)
    assert(outside.ok and not outside.allowed and outside.reason == "playfield_boundary"
        and outside.runtime_direction_byte == nil,
        "a preflight outside the collision field carried a runtime direction byte")
end

local function actor_owns_runtime_byte()
    local value = entry({ direction = 0x01 })
    local actor = actor_for(value)
    assert(value.runtime_direction_byte == 0 and value.object_direction_byte == 0x01,
        "a spawned NPC must start with the guest's zeroed runtime direction byte and facing mask")
    actor.current_action = 0xC4
    actor.action_phase = 0
    local result = actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(result.ok and result.collision_preflight and result.collision_preflight.allowed,
        "the $c4 phase-zero preflight did not run")
    assert(value.runtime_direction_byte == 0x81,
        "the actor did not store the preflight's $81 runtime direction byte")
    assert(value.collision_flags == 0x90,
        "the passing preflight did not clear the collision flags' low nibble")

    -- A preflight the occupancy query refuses leaves the byte as it was: the guest's $5507-$550f
    -- returns on the tile verdict before the $5517 store and before the low-nibble clear.
    local blocked_value = entry({ direction = 0x01, runtime_direction_byte = 0x42 })
    local blocked_actor = NpcActor.new(blocked_value,
        { floor_for_step = function() return nil end, source_pixel_position = Terrain.source_pixel_position },
        nil, nil, nil)
    blocked_actor.current_action = 0xC4
    blocked_actor.action_phase = 0
    local blocked = blocked_actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(blocked.ok and blocked.collision_preflight and not blocked.collision_preflight.allowed,
        "the $c4 preflight did not report a blocked verdict")
    assert(blocked_value.runtime_direction_byte == 0x42,
        "a blocked preflight overwrote the runtime direction byte")
    assert(blocked_value.collision_flags == 0x91,
        "a blocked preflight cleared the collision flags' low nibble")
end

-- Owner 2: the object's direction byte. love/game/npc_motion emits what bank03 $4f14/$4f3b write, and
-- preserve_object_direction when the phase-two step returns before the write at $4f0a/$4f20.
local function actor_owns_object_direction()
    local value = entry({ direction = 0x01 })
    local actor = actor_for(value)
    actor.current_action = 0x04
    actor.action_phase = 0
    local moved = actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(moved.ok and value.object_direction_byte == 0x91 and value.direction == 0x01,
        "the forward step did not store the $90 object direction byte")
    actor.action_phase = moved.action_result
    local preserved = actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(preserved.ok and value.object_direction_byte == 0x91,
        "the forward step lost its stored object direction byte")

    local backward_value = entry({ direction = 0x01 })
    local backward_actor = actor_for(backward_value)
    backward_actor.current_action = 0x05
    backward_actor.action_phase = 0
    local stepped = backward_actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(stepped.ok and stepped.preserve_object_direction == false
        and backward_value.object_direction_byte == 0xB2 and backward_value.direction == 0x02,
        "the backward step did not store the $b0 object direction byte")

    -- The phase-two step emits no byte at all, so the stored one must survive untouched.
    local terminal_value = entry({ direction = 0x01, object_direction_byte = 0xB2 })
    local terminal_actor = actor_for(terminal_value)
    terminal_actor.current_action = 0x05
    terminal_actor.action_phase = 2
    local terminal = terminal_actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(terminal.ok and terminal.preserve_object_direction
        and terminal_value.object_direction_byte == 0xB2,
        "the phase-two step did not preserve the stored object direction byte")
end

-- Owner 3: the per-tick gate. $404b decrements the delay byte and returns; $404e/$404f reload it from
-- the movement speed on the tick the behavior runs, so the guest goes 1 -> 9 and then 9 -> 8.
local function actor_gates_on_the_behavior_delay()
    local value = entry({ direction = 0x01 })
    local actor = actor_for(value)
    actor.current_action = 0x04
    actor.action_phase = 0
    local first = actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(first.ok and value.behavior_delay == 9 and actor.action_phase == 1,
        "the due tick did not reload the delay from the movement speed")
    for expected = 8, 1, -1 do
        local waiting = actor:tick({ x = 0, y = 0, z = 0 }, 19)
        assert(waiting.ok and waiting.phase == "waiting" and value.behavior_delay == expected
            and actor.action_phase == 1,
            string.format("a gated tick moved the action or the delay away from %d", expected))
    end
    local due = actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(due.ok and due.phase ~= "waiting" and value.behavior_delay == 9,
        "the delay did not reopen after reaching one")

    -- A completed action puts the guest back to 1 ($40f3/$40f8), so the next tick is due again.
    local completed = entry({ direction = 0x01 })
    local completing = actor_for(completed)
    completing.current_action = 0x0F
    completing.action_phase = 0
    local done = completing:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(done.ok and done.complete and completed.behavior_delay == 1
        and completing.current_action == -1,
        "a completed action did not restore the guest's ready delay")

    -- A cadence owner writes its own delay byte inside the action ($5341-$5354), which the completion
    -- path then overwrites with 1 exactly as $40f8 does.
    local cadence = entry({ direction = 0x01 })
    local cadencing = actor_for(cadence)
    cadencing.current_action = 0x90
    cadencing.action_phase = 0
    local cadenced = cadencing:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(cadenced.ok and cadenced.behavior_delay == 4 and cadence.behavior_delay == 4,
        "the actor did not store the cadence owner's delay byte")
end

-- Owner 4: the metasprite row. bank00 $085d-$0875 reads bit 0, bit 1, bit 2 and falls through to
-- south, so every direction byte the guest's objects can hold has a presentation row.
local function actor_presents_every_direction_mask()
    local expected = {
        [0x01] = 0, [0x02] = 1, [0x04] = 2, [0x08] = 3,
        [0x05] = 0, [0x06] = 1, [0x09] = 0, [0x0A] = 1,
    }
    for mask, row in pairs(expected) do
        local selected = NpcActor.pose_direction(mask)
        assert(selected.ok and selected.value == row,
            string.format("direction mask $%02x presented row %s, expected %d", mask,
                tostring(selected.value), row))
    end
    for _, invalid in ipairs({ 0, 0x10, 1.5, "1" }) do
        local refused = NpcActor.pose_direction(invalid)
        assert(not refused.ok and refused.error:find("direction mask", 1, true),
            "an out-of-domain direction mask was accepted for presentation")
    end
    -- A diagonal mask also runs a step: $4f07-$4f19 passes the low nibble straight through.
    local value = entry({ direction = 0x05 })
    local actor = actor_for(value)
    actor.current_action = 0x04
    actor.action_phase = 0
    local stepped = actor:tick({ x = 0, y = 0, z = 0 }, 19)
    assert(stepped.ok and stepped.direction == 0x05 and value.direction == 0x05
        and value.object_direction_byte == 0x95,
        "the forward step refused a diagonal direction mask")
end

-- call_03_4e15: a push ends the running action, so the NPC chooses anew instead of ending its step.
local function a_push_ends_the_action()
    local value = entry({ behavior_delay = 5, action_dropped = true, jump_height = 9 })
    local actor = actor_for(value)
    actor.current_action, actor.action_phase = 0x04, 3
    assert(actor:tick({ x = 0, y = 0, z = 0 }, 19).phase == "waiting" and actor.current_action == -1
        and actor.action_phase == 0 and value.jump_height == nil and value.action_dropped == nil)
end

-- An object on the line between two rooms stops there, as on its own room's lower edge (issue 0199).
local function lower_edge_belongs_to_the_room_above()
    local world = setmetatable({}, { __index = Terrain })
    local edge = { x = 5.5, y = 0, z = 8 }
    local source, room = Playfield.source_of(world, edge), Playfield.room_of(world, edge)
    assert(source.x == 88 and source.y == Playfield.MAX_Y and room.x == 0 and room.z == 0)
    local step = NpcMotion.dispatch({ direction = 8, phase = 0, position = edge, source = source, object_speed = 2,
        collision_flags = 0x91, floor_query = function() return 0 end })
    assert(step.ok and step.movement == "playfield_boundary" and step.position.z == 8, "a monster walks out of its room")
end

function Selftest.run()
    lower_edge_belongs_to_the_room_above()
    a_push_ends_the_action()
    preflight_bytes()
    actor_owns_runtime_byte()
    actor_owns_object_direction()
    actor_gates_on_the_behavior_delay()
    actor_presents_every_direction_mask()
    assert(NpcAction.is_action == nil and NpcAction.STEP_FORWARD == 0x04,
        "the action owner no longer publishes the step codes this selftest exercises")
    return true
end

return Selftest