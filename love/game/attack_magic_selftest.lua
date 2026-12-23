local AttackRuntime = require("love.game.attack_runtime")

local Selftest = {}

function Selftest.run(frame)
    local runtime = AttackRuntime.new()
    runtime:configure({ attack_power = 20, attack_elements = 0, weapon_bonus_elements = 0,
        will_charge = 0, main_game_state = 0 }, { next_byte = function() return 0 end },
        function() return { x = 64, y = 64 } end,
        function() return { ok = true, allowed = true } end)
    local target = {
        object_id = 7, active = true, current_hp = 50, pending_damage = 0,
        collision_flags = 0x90, default_collision_flags = 0x90, behavior_delay = 1,
        movement_speed = 2, default_movement_speed = 2, damage_timer = 0, saved_speed = 0,
        pending_pose_selector = 0xFF, action_counter = 0, status_flags = 0,
        current_behavior = 0, action_phase = 0, direction = 0x02,
        stats = { magical_defense = 1, weakness_mask = 0, immunity_mask = 0 },
        position = { x = 3, y = 1, z = 4 },
    }
    assert(runtime:begin(frame, frame.programs[8], 3, { x = 2, y = 1, z = 4 }, { target },
        { spell_id = 5, attack_spell = true, magic_power = 20, attack_elements = 0x10, will_used = 0 }))
    -- 03:4797 keeps a spell's damage unmarked: the recoil does not spend it, the end of the impact does.
    assert(runtime.last_hit_damage == 19 and target.pending_damage == 0x13)
    return true
end

return Selftest
