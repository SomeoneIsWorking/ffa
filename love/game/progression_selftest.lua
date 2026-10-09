local Inventory = require("love.game.inventory")
local NpcDeathRewards = require("love.game.npc_death_rewards")
local NpcRuntime = require("love.game.npc_runtime")
local Progression = require("love.game.progression")
local ScriptEvents = require("love.game.script_events")
local PlayerStatus = require("love.game.player_status")
local Target = require("love.game.target")
local Terrain = require("love.world.terrain")

local function sequence_random(values)
    local state = { values = values, index = 0 }
    function state:next_byte()
        self.index = self.index + 1
        return self.values[self.index]
    end
    return state
end

local function run()
    local progression = assert(Progression.new(1, 0, 0))
    local inventory = assert(Inventory.new({ [9] = { multi_use = false, default_amount = 0 },
        [10] = { multi_use = false, default_amount = 0 } }, { [1] = {}, [2] = {} },
        { [1] = { power = 4, category_flags = Inventory.CATEGORY_WEAPON },
            [2] = { power = 5, category_flags = Inventory.CATEGORY_ARMOR } }))
    local status = PlayerStatus.new(0)
    assert(status:apply(PlayerStatus.POISON + PlayerStatus.DARK))
    local events = ScriptEvents.new(progression, inventory, function(request)
        return { ok = request <= 30, request = request }
    end, status)
    assert(events:execute({ op = "set_flag", index = 5 }).ok)
    assert(not events:execute({ op = "if_flags", conditions = { 0x85 } }).matched)
    assert(events:execute({ op = "if_flags", conditions = { 0x05 } }).matched)
    assert(events:execute({ op = "give_xp", amount = 40 }).gained == 40)
    assert(events:execute({ op = "give_money", amount = 12 }).money == 12)
    assert(events:execute({ op = "take_money", amount = 7 }).spent == 7)
    assert(events:execute({ op = "take_money", amount = 99 }).insufficient_money)
    assert(progression:get_script_flag(6).set)
    assert(events:execute({ op = "give_item", table_index = 0 }).stored_id == 9)
    assert(events:execute({ op = "give_magic", table_index = 1 }).slot == 1)
    assert(events:execute({ op = "give_equipment", table_index = 1 }).slot == 1)
    assert(events:execute({ op = "remove_item", table_index = 0 }).removed)
    assert(events:execute({ op = "set_rng_bits", value = 2 }).ok)
    -- scriptOpCodeRNG ORs `random & 3` into wScriptFlags0F, so value 2 sets bit 1 of byte 16. Under
    -- getScriptFlag's reversed numbering bit 1 of $d7d5 is flag 126, and bit 0 is flag 127. Asserted by
    -- the physical bit as well as the index, because an index-only assertion round-trips fine while
    -- every bit in the byte is transposed -- which is exactly the bug this pins.
    assert(progression:get_script_flag(126).set and not progression:get_script_flag(127).set)
    assert(math.floor(progression.script_flags[16] / 2) % 2 == 1)
    assert(math.floor(progression.script_flags[16] / 1) % 2 == 0)
    assert(events:execute({ op = "set_rng_bits", value = 1 }).ok)
    assert(not progression:get_script_flag(126).set and progression:get_script_flag(127).set)
    assert(math.floor(progression.script_flags[16] / 1) % 2 == 1)
    assert(math.floor(progression.script_flags[16] / 2) % 2 == 0)
    assert(events:execute({ op = "set_music", request = 7 }).music_request == 7)
    assert(events:execute({ op = "clear_status", mask = PlayerStatus.POISON }).ok
        and not status:has(PlayerStatus.POISON) and status:has(PlayerStatus.DARK))
    assert(not events:execute({ op = "set_music", request = 31 }).ok)
    assert(not events:execute({ op = "give_item", table_index = 99 }).ok)

    local reward_progression = assert(Progression.new(1, 0, 0))
    local rewards = NpcDeathRewards.new(reward_progression, sequence_random({ 255, 128, 0 }))
    local reward = rewards:apply({ object_id = 7, actor_id = 0x11, collision_flags = 0x91,
        experience = 80, gold = 40 })
    assert(reward.ok and reward.eligible and reward.xp_award == 89 and reward.gold_award == 42
        and reward.drop_roll_hit and reward_progression.experience == 89
        and reward_progression.money == 42)
    local non_reward = NpcDeathRewards.new(reward_progression, sequence_random({ 1, 2, 3}))
    reward = non_reward:apply({ object_id = 7, actor_id = 0x11, collision_flags = 0x40,
        experience = 80, gold = 40 })
    assert(reward.ok and not reward.eligible and reward_progression.experience == 89)
    assert(not rewards:apply({}).ok)

    local target = assert(Target.new({ object_id = 7, current_hp = 1, pending_damage = 0x8001,
        behavior_delay = 1, movement_speed = 1, default_movement_speed = 1, damage_timer = 1,
        saved_speed = 0, pending_pose_selector = 0xFF, action_counter = 0, status_flags = 0,
        collision_flags = 0x10, default_collision_flags = 0x90, current_behavior = 0,
        action_phase = 0, direction = 2, stats = { experience = 10, gold = 4 }, actor_id = 0x11 }))
    local runtime_progression = assert(Progression.new())
    local runtime = NpcRuntime.new({ target }, nil, sequence_random({ 0, 0, 0 }), nil, nil,
        runtime_progression)
    assert(runtime:tick().ok and not target.active and runtime.last_death_reward.eligible
        and runtime_progression.experience == 10 and runtime_progression.money == 54)
    local source_target = target:clone()
    source_target.active, source_target.current_hp = true, 1
    source_target.pending_damage, source_target.damage_timer = 0x8001, 1
    source_target.kind = "source_npc"
    source_target.position = { x = 74, y = 3, z = 43 }
    source_target.definition = { chest_script_index = 0x438 }
    local world = {
        room_position = function() return { x = 7, z = 5 } end,
        source_pixel_position = function() return { x = 60, y = 44 } end,
        floor_at = function() return 3 end,
        position_from_source = Terrain.position_from_source,
    }
    local source_runtime = NpcRuntime.new({ source_target }, world,
        sequence_random({ 0, 0, 0 }), nil, nil, assert(Progression.new()),
        { 0x11, 0x12, 0x14 })
    local death = source_runtime:tick()
    local selection = death.chest_selections[1].selection
    assert(selection.converted and selection.spawn_slot == 0
        and selection.chest_actor_id == 0x0C and selection.position.x == 74
        and selection.position.z == 43
        and source_runtime.last_death_chest_selection == selection)
    local missed_target = source_target:clone()
    missed_target.active, missed_target.current_hp = true, 1
    missed_target.pending_damage, missed_target.damage_timer = 0x8001, 1
    local missed_runtime = NpcRuntime.new({ missed_target }, nil,
        sequence_random({ 0, 0, 1 }), nil, nil, assert(Progression.new()),
        { 0x11, 0x12, 0x14 })
    assert(missed_runtime:tick().chest_selections[1].selection.reason == "drop_roll_missed")
end

return { run = run }
