-- The NPC runtime's per-tick behaviour transaction: the preflight delay gate, the behaviour
-- selector it feeds, the collision-gated blocking case, and the projectile-spawn request. These
-- cases need the authored world and the blocking model love/selftest.lua builds, so they take
-- those two as arguments rather than owning their own fixtures.

local NpcRuntime = require("love.game.npc_runtime")
local PropCollision = require("love.world.prop_collision")

local Selftest = {}

local function target(object_id, collision_flags, direction)
    return {
        object_id = object_id, active = true, current_hp = 10, pending_damage = 0,
        collision_flags = collision_flags, default_collision_flags = collision_flags,
        behavior_delay = 1, movement_speed = 2, default_movement_speed = 2, damage_timer = 0,
        saved_speed = 0, pending_pose_selector = 0xFF, action_counter = 0, status_flags = 0,
        current_behavior = 0, action_phase = 0, direction = direction, object_speed = 2,
        definition = { behavior_bytes = string.char(0, 0, 0, 0) },
        stats = { projectile_type = 0 },
        position = { x = 1, y = 0, z = 1 },
    }
end

local NO_RANDOM = { next_byte = function() return 0 end }
local INPUT = { x = 1, y = 0, z = 1 }

function Selftest.run(world, blocking_model)
    local behavior_table = { [0] = string.rep(string.char(4), 0x20) }

    local moving = target(7, 0x90, 0x08)
    local moving_npcs = NpcRuntime.new({ moving }, world, NO_RANDOM, behavior_table)
    moving_npcs:tick(INPUT, 19)
    assert(moving.position.z == 1 + 2 / 16 and moving.current_behavior == 4,
        "the due behaviour tick did not advance the actor along the behaviour's own step")

    -- bank03 $404b-$404f: the preflight tick reloads the delay from the movement speed, so the
    -- terminal phase waits movement_speed ticks before it runs rather than retiring on the next.
    local alternate = target(8, 0x91, 0x01)
    local alternate_table = { [0] = string.rep(string.char(0xC4), 0x20) }
    local alternate_npcs = NpcRuntime.new({ alternate }, world, NO_RANDOM, alternate_table)
    local alternate_tick = alternate_npcs:tick({ x = 8, y = 0, z = 8 }, 19)
    assert(alternate_tick.ok and alternate.position.x == 2 and alternate.current_behavior == 0xC4
        and alternate_npcs.actors[1].action_phase == 1,
        "the alternate action did not advance on its due tick")
    for _ = 1, alternate.movement_speed do
        alternate_npcs:tick({ x = 8, y = 0, z = 8 }, 19)
    end
    assert(alternate.current_behavior == 0 and alternate_npcs.actors[1].action_phase == 0,
        "the terminal phase ran before the reloaded delay elapsed")

    local blocker = PropCollision.new({ entries = { {
        model = blocking_model, position = { x = 1.03125, y = 0, z = 1.15625 },
    } } })
    local blocked = target(7, 0x90, 0x08)
    local blocked_npcs = NpcRuntime.new({ blocked }, world, NO_RANDOM, behavior_table, blocker)
    blocked_npcs:tick(INPUT, 19)
    assert(blocked.position.z == 1 and blocked.current_behavior == 4,
        "the authored blocker did not hold the actor on its behaviour's step")

    local projectile_table = { [0] = string.rep(string.char(0), 16) .. string.char(2)
        .. string.rep(string.char(0), 15) }
    local shooter = target(7, 0x90, 0x08)
    local shooter_npcs = NpcRuntime.new({ shooter }, world, NO_RANDOM, projectile_table)
    local spawn = shooter_npcs:tick(INPUT, 19)
    assert(spawn.ok and #spawn.spawn_requests == 1,
        "the projectile behaviour published " .. tostring(spawn.spawn_requests and #spawn.spawn_requests)
        .. " spawn requests")

    return true
end

return Selftest