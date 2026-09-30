package.path = "./?.lua;./?/init.lua;" .. package.path
local Input = require("love.input"); local Terrain = require("love.world.terrain")
local SupportGeometrySelftest = require("love.world.support_geometry_selftest")
local DioramaSelftest = require("love.render.diorama_selftest")
local TerrainArtSelftest = require("love.render.terrain_art_selftest")
local SpriteGeometrySelftest = require("love.render.sprite_geometry_selftest")
local NavigationSelftest = require("love.game.navigation_selftest")
local Attack = require("love.game.attack")
local Combat = require("love.game.combat")
local WeaponDamage = require("love.game.weapon_damage")
local Target = require("love.game.target")
local DamageReaction = require("love.game.damage_reaction")
local NpcMotion = require("love.game.npc_motion")
local Props = require("love.world.props")
local PropCollision = require("love.world.prop_collision")
local Actors = require("love.world.actors")
local Player = require("love.assets.player")
local AttackAssets = require("love.assets.attack")
local ActiveAttack = require("love.game.active_attack")
local AttackRuntime = require("love.game.attack_runtime")
local NpcRuntime = require("love.game.npc_runtime")
local NpcActor = require("love.game.npc_actor")
local NpcBehavior = require("love.game.npc_behavior")
local NpcAction = require("love.game.npc_action")
local NpcCollisionAdapter = require("love.game.npc_collision_adapter")
local NpcProjectile = require("love.game.npc_projectile")
local PlayerCombat = require("love.game.player_combat")
local PlayerHitDamage = require("love.game.player_hit_damage")
local ProjectileAssets = require("love.assets.projectile")
local ProjectileDamage = require("love.game.projectile_damage")
local ProjectileRuntime = require("love.game.projectile_runtime")
local PlayerShieldBlock = require("love.game.player_shield_block")
local PlayerStatusSelftest = require("love.game.player_status_selftest")
local RomSetupSelftest = require("love.app.rom_setup_selftest")
local RomArchiveSelftest = require("love.assets.rom_archive_selftest")
local SaveSelftest = require("love.save_selftest")
local Random = require("love.game.random")
local Npc = require("love.assets.npc")
local NpcRoster = require("love.assets.npc_roster")
local NpcSpawnAssets = require("love.assets.npc_spawn")
local NpcSpawnableAssets = require("love.assets.npc_spawnable_assets")
local ItemTables = require("love.assets.item_tables")
local ProgressionAssets = require("love.assets.progression")
local ProgressionSelftest = require("love.game.progression_selftest")
local LevelUpSelftest = require("love.game.level_up_selftest")
local PlayerEffectsSelftest = require("love.game.player_effects_selftest")
local AttackSelftests = require("love.game.attack_selftests"); local AttackMagicSelftest = require("love.game.attack_magic_selftest")
local RoomNpcSelftest = require("love.game.room_npc_selftest")
local ChestSessionSelftest = require("love.app.chest_session_selftest")
local NpcSpawnStateSelftest = require("love.game.npc_spawn_state_selftest")
local RoomNpcLifecycleSelftest = require("love.game.room_npc_lifecycle_selftest"); local RoomArtRuntimeSelftest = require("love.game.room_art_runtime_selftest")
local function table_count(values)
    local count = 0
    for _ in pairs(values) do count = count + 1 end
    return count
end
local attack_bytes = {}
for index = 1, 0x7100 do
    attack_bytes[index] = string.char(0)
end
local function attack_byte(offset, value)
    attack_bytes[offset + 1] = string.char(value)
end
attack_byte(AttackAssets.SWORD_FRAME_OFFSET, 4)
attack_byte(AttackAssets.SWORD_FRAME_OFFSET + 1, 0x48)
attack_byte(AttackAssets.SWORD_FRAME_OFFSET + 2, 2)
attack_byte(AttackAssets.SWORD_FRAME_OFFSET + 3, 5)
attack_byte(AttackAssets.SWORD_FRAME_OFFSET + 4, 10)
local stream_table = AttackAssets.SWORD_FRAME_OFFSET + AttackAssets.FRAME_FIXED_BYTES
for stream_index = 0, AttackAssets.DIRECTIONAL_STREAM_COUNT - 1 do
    attack_byte(stream_table + stream_index * 2, 0)
    attack_byte(stream_table + stream_index * 2 + 1, 0x70)
end
attack_byte(0x6FFF, 0x91)
attack_byte(0x7000, 0x11)
attack_byte(0x7001, 3)
attack_byte(0x7002, 0x10)
attack_byte(0x7003, 0x50)
attack_byte(0x7004, 0x91)
attack_byte(0x7005, 0xF6)
attack_byte(0x7006, 0x0A)
attack_byte(0x7007, 0x90)
local sword_frame, sword_error = AttackAssets.decode_sword_frame(table.concat(attack_bytes))
assert(sword_frame and not sword_error and sword_frame.speed_ticks == 4
    and sword_frame.collision_flags == 0x48 and #sword_frame.programs == 16)
assert(sword_frame.programs[1].records[2].source_x_offset == 10
    and sword_frame.programs[1].terminator_offset == 0x7008)
local malformed_frame = AttackAssets.decode_frame(string.rep("\0", AttackAssets.SWORD_FRAME_OFFSET),
    AttackAssets.SWORD_FRAME_OFFSET)
assert(not malformed_frame)
local attack_timeline = ActiveAttack.new()
assert(ActiveAttack.normal_stream_index(0, true) == 0
    and ActiveAttack.normal_stream_index(3, false) == 7
    and ActiveAttack.special_stream_index(0, true) == 8)
assert(attack_timeline:begin(sword_frame, sword_frame.programs[8], 3, { x = 2, y = 1, z = 4 }))
assert(attack_timeline.current_step == 0 and attack_timeline.current_source_position.x == 3)
for _ = 1, 3 do
    assert(not attack_timeline:tick())
end
assert(attack_timeline:tick() and attack_timeline.current_step == 1)
for _ = 1, 4 do
    attack_timeline:tick()
end
assert(not attack_timeline.active and attack_timeline.current_record == nil)
local attack_runtime = AttackRuntime.new()
local runtime_target = {
    object_id = 7,
    active = true,
    current_hp = 10,
    collision_flags = 0x90,
    position = { x = 3, y = 1, z = 4 },
    direction = 0x02,
}
attack_runtime:configure(nil, nil,
    function() return { x = 64, y = 64 } end,
    function() return { ok = true, allowed = true } end)
assert(attack_runtime:begin(sword_frame, sword_frame.programs[8], 3,
    { x = 2, y = 1, z = 4 }, { runtime_target }))
assert(attack_runtime:is_active() and attack_runtime.last_hit_target == 7
    and attack_runtime.last_collision_direction == 0x08)
attack_runtime:tick({ runtime_target })
assert(attack_runtime.last_hit_target == 7 and runtime_target.current_hp == 10)
local damage_runtime = AttackRuntime.new()
damage_runtime:configure({ attack_power = 20, attack_elements = 0,
    weapon_bonus_elements = 0, will_charge = 0 }, { next_byte = function() return 0 end },
    function() return { x = 64, y = 64 } end,
    function() return { ok = true, allowed = true } end)
local damage_target = {
    object_id = 7, active = true, current_hp = 50, pending_damage = 0,
    collision_flags = 0x90, default_collision_flags = 0x90, behavior_delay = 1,
    movement_speed = 2, default_movement_speed = 2, damage_timer = 0, saved_speed = 0,
    pending_pose_selector = 0xFF, action_counter = 0, status_flags = 0,
    current_behavior = 0x10, action_phase = 2, direction = 0x02,
    stats = { physical_defense = 1, weakness_mask = 0, immunity_mask = 0 },
    position = { x = 3, y = 1, z = 4 },
}
assert(damage_runtime:begin(sword_frame, sword_frame.programs[8], 3,
    { x = 2, y = 1, z = 4 }, { damage_target }))
assert(damage_runtime.last_hit_damage == 19 and damage_target.pending_damage == 0x8013
    and damage_target.damage_timer == 0x3C and damage_target.collision_flags == 0x10)
local npc_runtime = NpcRuntime.new({ damage_target })
for _ = 1, 70 do
    npc_runtime:tick()
end
assert(damage_target.current_hp == 31 and damage_target.pending_damage == 0
    and damage_target.damage_timer == 0 and damage_target.collision_flags == 0x90)
local files = {
    ["data/diorama/terrain/00-00-00.terrain"] = "level-row 0 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 1 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 2 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 3 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 4 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 5 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 6 0 0 0 0 0 0 0 0 0 0\n"
        .. "level-row 7 0 0 0 0 0 0 0 0 0 0\n",
    ["data/diorama/terrain/00-map.terrain"] = "support ground level=0 wall=$00 projection=world 0 0 1 0 1 1 0 1\n",
    ["data/diorama/native-start.txt"] = "spawn 1 1 0\n",
}
local fs = {
    read = function(_, path) assert(files[path], "missing fixture " .. path); return files[path] end,
    list = function() return { "00-00-00.terrain", "00-map.terrain" } end,
    exists = function(_, path) return files[path] ~= nil end,
}
local world = Terrain.from_filesystem(fs, "data/diorama/terrain")
local map_path = "data/diorama/terrain/00-map.terrain"
local valid_map = files[map_path]
files[map_path] = valid_map:gsub("projection=world", "projection=unknown")
local malformed_projection = pcall(Terrain.from_filesystem, fs, "data/diorama/terrain")
files[map_path] = valid_map
assert(not malformed_projection, "invalid support projection must fail during world construction")
assert(SupportGeometrySelftest.run())
assert(DioramaSelftest.run())
assert(TerrainArtSelftest.run())
assert(SpriteGeometrySelftest.run())
local blocking_model = NavigationSelftest.run(world)
local input = Input.new()
input:keypressed("right")
input:keypressed("left")
assert(input:actions().right and input:actions().left)
input:keyreleased("right")
assert(not input:actions().right and input:actions().left)
local attack = Attack.new()
assert(attack:route_input(Input.A, false, 0) and attack.state == Attack.ATTACK)
assert(attack:finish_dispatch(false) == Attack.NORMAL)
assert(not attack:route_input(Input.A, true, 0))
assert(not attack:route_input(Input.A, false, Attack.MOOGLE_FLAG))
assert(attack:route_input(Input.B, false, 0))
assert(attack:finish_dispatch(true) == Attack.ATTACK)
PlayerStatusSelftest.run()
ProgressionSelftest.run()
assert(LevelUpSelftest.run())
assert(require("love.game.level_up_window_selftest").run())
assert(require("love.game.message_selftest").run()); assert(require("love.game.npc_chest_script_runner_selftest").run())
assert(require("love.game.death_chest_selftest").run())
assert(require("love.game.room_story_spawns_selftest").run())
assert(require("love.app.probe_selftest").run())
assert(PlayerEffectsSelftest.run())
RomSetupSelftest.run(); RomArchiveSelftest.run()
local attack_record = {
    collision_flags = 0x30,
    object_id = 2,
    position = { x = 8.5, y = 4, z = 6 },
    range_pixels = 16,
}
local targets = {
    { object_id = 7, active = true, current_hp = 12, collision_flags = 0x80,
        position = { x = 8.75, y = 4, z = 6 }, has_shield = true, direction = 0x02 },
    { object_id = 8, active = true, current_hp = 12, collision_flags = 0x20,
        position = { x = 8.5, y = 4, z = 6 } },
}
local hit = Combat.first_player_attack_hit(attack_record, targets)
assert(hit.hit and hit.target_id == 7 and hit.shielded and hit.collision_direction == 0x02)
targets[1].direction = 0x01
hit = Combat.first_player_attack_hit(attack_record, targets)
assert(hit.hit and not hit.shielded and hit.target_id == 7)
targets[1].current_hp = 0
hit = Combat.first_player_attack_hit(attack_record, targets)
assert(hit.hit and hit.target_id == 8)
targets[1].current_hp = 12
targets[1].position = { x = 8.5, y = 4, z = 6.25 }
targets[1].direction = 0x06
hit = Combat.first_player_attack_hit(attack_record, targets)
assert(hit.hit and hit.target_id == 7 and hit.shielded and hit.collision_direction == 0x04)
attack_record.collision_flags = 0x20
assert(not Combat.first_player_attack_hit(attack_record, targets).hit)
local damage = WeaponDamage.resolve({
    attack_power = 80, physical_defense = 20, attack_elements = 0x04,
    weapon_bonus_elements = 0x08, weakness_mask = 0x08, immunity_mask = 0,
    charge = 0x20, random_byte = 128,
})
assert(damage.ok and damage.weakness_applied and damage.adjusted_physical_defense == 5
    and damage.base_damage == 75 and damage.charge_contribution == 37
    and damage.random_contribution == 9 and damage.queued_damage == 121)
damage = WeaponDamage.resolve({
    attack_power = 200, physical_defense = 1, attack_elements = 0x10,
    weapon_bonus_elements = 0x10, weakness_mask = 0x10, immunity_mask = 0x10,
    charge = 0x40, random_byte = 0xFF,
})
assert(damage.ok and damage.elementally_immune and damage.queued_damage == 0
    and not damage.weakness_applied)
damage = WeaponDamage.resolve({
    attack_power = 20, physical_defense = 20, attack_elements = 0,
    weapon_bonus_elements = 0, weakness_mask = 0, immunity_mask = 0,
    charge = 0, random_byte = 0xFF,
})
assert(damage.ok and damage.base_damage == 0 and damage.queued_damage == 0)
local invalid_damage = WeaponDamage.resolve({
    attack_power = 20, physical_defense = 4, attack_elements = 0,
    weapon_bonus_elements = 0, weakness_mask = 0, immunity_mask = 0,
    charge = 0x41, random_byte = 0,
})
assert(not invalid_damage.ok and invalid_damage.error:find("0..$40", 1, true))
local target, target_error = Target.new({
    object_id = 7, current_hp = 100, pending_damage = 0, behavior_delay = 3,
    movement_speed = 2, default_movement_speed = 2, damage_timer = 0, saved_speed = 0,
    pending_pose_selector = 0xFF, action_counter = 0, status_flags = 0,
    collision_flags = 0x21, default_collision_flags = 0x21, current_behavior = 0x10,
    action_phase = 2, direction = 0x01,
})
assert(target and not target_error)
assert(target:queue_damage(34))
local reaction = DamageReaction.begin(target, 0x04)
assert(reaction.ok and reaction.snap_to_grid and reaction.play_sfx == 0x0D)
assert(reaction.state.current_behavior == 0 and reaction.state.action_phase == 0
    and reaction.state.saved_speed == 2 and reaction.state.movement_speed == 1
    and reaction.state.direction == 0x04 and reaction.state.damage_timer == 0x3C)
local recovery = DamageReaction.tick(reaction.state)
for _ = 1, 14 do
    recovery = DamageReaction.tick(recovery.state)
end
assert(recovery.ok and recovery.state.damage_timer == 0x2D and recovery.state.current_behavior == 5)
recovery = DamageReaction.tick(recovery.state)
assert(recovery.ok and recovery.state.damage_timer == 0x2C and recovery.state.movement_speed == 1)
recovery = DamageReaction.tick(recovery.state)
assert(recovery.ok and recovery.apply_pending_damage and recovery.state.damage_timer == 0x2B
    and recovery.state.movement_speed == 2 and recovery.state.saved_speed == 0
    and recovery.state.direction == 0x08)
local applied = target:apply_pending_damage()
assert(applied.applied and applied.damage == 34 and applied.remaining_hp == 66)
local expired = target:clone()
assert(expired:queue_damage(5))
expired.damage_timer = 2
expired.movement_speed = 2
expired.collision_flags = 0x11
local expired_result = DamageReaction.tick(expired)
assert(expired_result.ok and expired_result.apply_pending_damage and expired_result.state.damage_timer == 0
    and expired_result.state.collision_flags == 0x21)
local motion_input = {
    backward = false, direction = 0x01, phase = 0,
    position = { x = 1, y = 0, z = 1 }, source = { x = 8, y = 8 },
    object_speed = 2, collision_flags = 0,
    floor_query = function(_, destination) return destination.x <= 2 and 0 or nil end,
}
local motion = NpcMotion.dispatch(motion_input)
assert(motion.ok and motion.movement == "forward" and motion.action_result == 1
    and motion.source_pixels.x == 10 and motion.position.x == 1 + 2 / 16
    and motion.object_direction_byte == 0x91)
motion_input.source = { x = 14, y = 8 }
motion_input.position = { x = 1.875, y = 0, z = 1 }
motion = NpcMotion.dispatch(motion_input)
assert(motion.ok and motion.movement == "grid_complete" and motion.action_result == 2
    and motion.source_pixels.x == 16 and motion.object_direction_byte == 0x11)
motion_input.backward = true
motion_input.source = { x = 12, y = 8 }
motion_input.position = { x = 1.75, y = 0, z = 1 }
motion = NpcMotion.dispatch(motion_input)
assert(motion.ok and motion.movement == "backward" and motion.direction == 0x02
    and motion.source_pixels.x == 10)
motion_input.floor_query = function() return nil end
motion_input.source = { x = 10, y = 8 }
motion_input.position = { x = 1.625, y = 0, z = 1 }
motion = NpcMotion.dispatch(motion_input)
assert(motion.ok and motion.movement == "authored_obstruction" and motion.action_result == 2
    and motion.source_pixels.x == 10 and motion.object_direction_byte == 0x01)
motion_input.backward = false
motion_input.direction = 0x02
motion_input.source = { x = 8, y = 16 }
motion_input.position = { x = 0.5, y = 0, z = 1 }
motion_input.floor_query = function() return 0 end
motion = NpcMotion.dispatch(motion_input)
assert(motion.ok and motion.movement == "playfield_boundary" and motion.action_result == 2
    and motion.source_pixels.x == 8 and motion.object_direction_byte == 0x02)
local invalid_motion = NpcMotion.dispatch({ direction = 1, phase = 0, position = {}, source = {},
    object_speed = 1, collision_flags = 0, floor_query = function() return 0 end })
assert(not invalid_motion.ok)
local behavior_table = { [0] = string.rep(string.char(4), 0x20) }
local behavior = NpcBehavior.tick({
    delay_ticks = 1, movement_speed = 2, current_behavior = 0, random_byte = 0,
    npc_x = 16, npc_z = 16, player_x = 16, player_z = 16, player_hp = 19, npc_hp = 10,
}, string.char(0, 0, 0, 0), behavior_table)
assert(behavior.ok and behavior.phase == "behavior_candidate" and behavior.candidate_action == 4)
local projectile_request = NpcAction.dispatch(NpcAction.SPAWN_PROJECTILE, 8, 0,
    { x = 1, y = 0, z = 1 }, function() return 0 end,
    { projectile_type = 0, owner_object_id = 7 })
assert(projectile_request.ok and projectile_request.projectile_spawn_request
    and projectile_request.projectile_type == 0 and projectile_request.owner_object_id == 7)
local alternate_action = NpcCollisionAdapter.dispatch(0xC4, 0, 0x91,
    { x = 16, y = 16 }, { x = 1, y = 0, z = 1 }, 1,
    function() return 0 end)
assert(alternate_action.ok and not alternate_action.complete
    and alternate_action.movement == "alternate_gridless"
    and alternate_action.position.x == 2)
local alternate_complete = NpcCollisionAdapter.dispatch(0xC4, 1, 0x91,
    { x = 16, y = 16 }, alternate_action.position, 1,
    function() return 0 end)
assert(alternate_complete.ok and alternate_complete.complete
    and alternate_complete.restore_collision_flags)
local alternate_boundary = NpcCollisionAdapter.dispatch(0xC4, 0, 0x91,
    { x = 8, y = 8 }, { x = 1, y = 0, z = 1 }, 1,
    function() return 0 end)
assert(alternate_boundary.ok and not alternate_boundary.collision_preflight.allowed
    and alternate_boundary.collision_preflight.reason == "playfield_boundary")
local alternate_obstruction = NpcCollisionAdapter.dispatch(0xC4, 0, 0x91,
    { x = 16, y = 16 }, { x = 1, y = 0, z = 1 }, 1,
    function(_, destination)
        if destination.x == 1.5 then
            return nil
        end
        return 0
    end)
assert(alternate_obstruction.ok and alternate_obstruction.complete
    and alternate_obstruction.movement == "preflight_blocked"
    and alternate_obstruction.collision_preflight.reason == "authored_floor_occupancy")
local object_jump = NpcAction.dispatch(0x20, 1, 0, { x = 1, y = 0, z = 1 },
    function() return 0 end, {})
assert(object_jump.ok and object_jump.movement == "object_jump"
    and object_jump.position.x == 1 + 2 / 16 and object_jump.position.z == 1)
local object_jump_complete = NpcAction.dispatch(0x20, 1, 14, object_jump.position,
    function() return 0 end, {})
assert(object_jump_complete.ok and object_jump_complete.complete
    and object_jump_complete.restore_collision_flags)
local object_jump_handler = NpcAction.dispatch(0x6C, 1, 0, { x = 1, y = 0, z = 1 },
    function() return 0 end, {})
assert(object_jump_handler.ok and object_jump_handler.movement == "object_jump_handler"
    and object_jump_handler.position.x == 1 + 1 / 16
    and object_jump_handler.position.z == 1 - 4 / 16)
local cadenced_action = NpcAction.dispatch(0x90, 1, 0, { x = 1, y = 0, z = 1 },
    function() return 0 end, {
        actor_source = { x = 16, y = 16 }, collision_flags = 0x91,
        action_counter = 0, movement_speed = 2,
    })
assert(cadenced_action.ok and cadenced_action.movement == "cadenced_gridless"
    and cadenced_action.position.x == 1 + 2 / 16 and cadenced_action.action_result == 1
    and cadenced_action.behavior_delay == 4 and cadenced_action.action_counter == 0
    and cadenced_action.coordinate_toggle_count == 2)
local melee_action = NpcAction.dispatch(0xB0, 1, 0, { x = 1, y = 0, z = 1 },
    function() return 0 end, {
        actor_source = { x = 16, y = 16 }, collision_flags = 0x91,
    })
assert(melee_action.ok and melee_action.movement == "melee_gridless"
    and melee_action.position.x == 1 + 2 / 16 and melee_action.action_result == 1
    and melee_action.pending_pose_selector == 0)
local player_hit = PlayerHitDamage.resolve(10, 3, 0)
assert(player_hit.ok and player_hit.base_damage == 8 and player_hit.damage == 8)
local projectile_damage = ProjectileDamage.resolve(10, 1, 0, 3, 1, 0)
assert(projectile_damage.ok and projectile_damage.element_resisted and projectile_damage.damage == 6)
local behavior_target = {
    object_id = 7, active = true, current_hp = 10, pending_damage = 0,
    collision_flags = 0x90, default_collision_flags = 0x90, behavior_delay = 1,
    movement_speed = 2, default_movement_speed = 2, damage_timer = 0, saved_speed = 0,
    pending_pose_selector = 0xFF, action_counter = 0, status_flags = 0,
    current_behavior = 0, action_phase = 0, direction = 0x08, object_speed = 2,
    definition = { behavior_bytes = string.char(0, 0, 0, 0) }, stats = { projectile_type = 0 },
    position = { x = 1, y = 0, z = 1 },
}
local moving_npcs = NpcRuntime.new({ behavior_target }, world,
    { next_byte = function() return 0 end }, behavior_table)
moving_npcs:tick({ x = 1, y = 0, z = 1 }, 19)
assert(behavior_target.position.z == 1 + 2 / 16 and behavior_target.current_behavior == 4)
local alternate_target = {
    object_id = 8, active = true, current_hp = 10, pending_damage = 0,
    collision_flags = 0x91, default_collision_flags = 0x91, behavior_delay = 1,
    movement_speed = 2, default_movement_speed = 2, damage_timer = 0, saved_speed = 0,
    pending_pose_selector = 0xFF, action_counter = 0, status_flags = 0,
    current_behavior = 0, action_phase = 0, direction = 0x01, object_speed = 2,
    definition = { behavior_bytes = string.char(0, 0, 0, 0) }, stats = { projectile_type = 0 },
    position = { x = 1, y = 0, z = 1 },
}
local alternate_behavior_table = { [0] = string.rep(string.char(0xC4), 0x20) }
local alternate_npcs = NpcRuntime.new({ alternate_target }, world,
    { next_byte = function() return 0 end }, alternate_behavior_table)
local alternate_tick = alternate_npcs:tick({ x = 8, y = 0, z = 8 }, 19)
assert(alternate_tick.ok and alternate_target.position.x == 2
    and alternate_target.current_behavior == 0xC4 and alternate_npcs.actors[1].action_phase == 1)
alternate_npcs:tick({ x = 8, y = 0, z = 8 }, 19)
assert(alternate_target.current_behavior == 0 and alternate_npcs.actors[1].action_phase == 0)
local npc_blocker = PropCollision.new({ entries = { {
    model = blocking_model, position = { x = 1.03125, y = 0, z = 1.15625 },
} } })
behavior_target.position = { x = 1, y = 0, z = 1 }
behavior_target.behavior_delay = 1
behavior_target.current_behavior = 0
local blocked_npcs = NpcRuntime.new({ behavior_target }, world,
    { next_byte = function() return 0 end }, behavior_table, npc_blocker)
blocked_npcs:tick({ x = 1, y = 0, z = 1 }, 19)
assert(behavior_target.position.z == 1 and behavior_target.current_behavior == 4)
local projectile_behavior_table = { [0] = string.rep(string.char(0), 16) .. string.char(2)
    .. string.rep(string.char(0), 15) }
behavior_target.position = { x = 1, y = 0, z = 1 }
behavior_target.behavior_delay = 1
behavior_target.current_behavior = 0
local projectile_npcs = NpcRuntime.new({ behavior_target }, world,
    { next_byte = function() return 0 end }, projectile_behavior_table)
local npc_update = projectile_npcs:tick({ x = 1, y = 0, z = 1 }, 19)
assert(npc_update.ok and #npc_update.spawn_requests == 1
    and npc_update.spawn_requests[1].projectile_type == 0)
local function u32(value)
    return string.char(value % 256, math.floor(value / 256) % 256,
        math.floor(value / 65536) % 256, math.floor(value / 16777216) % 256)
end
local vox_fixture = "VOX " .. u32(150)
    .. "MAIN" .. u32(0) .. u32(1060)
    .. "SIZE" .. u32(12) .. u32(0) .. u32(1) .. u32(1) .. u32(1)
    .. "XYZI" .. u32(8) .. u32(0) .. u32(1) .. string.char(0, 0, 0, 1)
    .. "RGBA" .. u32(1024) .. u32(0) .. string.rep(string.char(255, 80, 40, 255), 256)
local prop_model, prop_error = Props.parse_vox(vox_fixture, "fixture.vox")
assert(prop_model and not prop_error and prop_model.size.x == 1
    and #prop_model.voxels == 1 and prop_model.voxels[1].color == 1)
local prop_document, document_error = Props.parse_document(
    "# fixture\nprop crystal 1.0 2.0 3.0\n", "fixture-props.txt")
assert(prop_document and not document_error and prop_document.entries[1].position.x == 1
    and prop_document.entries[1].position.z == 3)
local prop_fs = {
    read = function(_, path)
        if path == "fixture-props.txt" then
            return "prop crystal 1.0 2.0 3.0\n"
        end
        return vox_fixture
    end,
}
local loaded_props = Props.from_filesystem(prop_fs, "fixture-props.txt", "models")
assert(loaded_props and #loaded_props.entries == 1 and loaded_props.entries[1].model.size.x == 1
    and loaded_props.entries[1].position.z == 3)
local actor_document, actor_error = Actors.parse(
    "# fixture\nactor rabite 7 1.0 0.0 2.0 south\n", "fixture-actors.txt")
assert(actor_document and not actor_error and #actor_document.entries == 1
    and actor_document.entries[1].actor_id == Npc.TARGET_ACTOR_ID
    and actor_document.entries[1].direction_index == 3)
local duplicate_actor = Actors.parse(
    "actor rabite 7 1 0 2 south\nactor goblin 7 2 0 2 east\n", "duplicate-actors.txt")
assert(not duplicate_actor)
local real_fs
if love and love.filesystem then
    real_fs = {
        read = function(_, path) return assert(love.filesystem.read(path)) end,
        exists = function(_, path) return love.filesystem.getInfo(path) ~= nil end,
    }
else
    real_fs = {
        read = function(_, path)
            local file = assert(io.open(path, "rb"))
            local data = file:read("*a")
            file:close()
            return data
        end,
        exists = function(_, path)
            local file = io.open(path, "rb")
            if file then file:close() end
            return file ~= nil
        end,
    }
end
local real_props = Props.from_filesystem(real_fs, "data/diorama/native-props.txt", "data/diorama/voxels")
local real_voxel_count = 0
for _, entry in ipairs(real_props.entries) do
    real_voxel_count = real_voxel_count + #entry.model.voxels
end
assert(#real_props.entries == 8 and real_voxel_count == 9934)
local real_prop_collision = PropCollision.new(real_props)
assert(real_prop_collision:occupied_footprint_count() > 0
    and real_prop_collision:blocks_step({ x = 75, y = 3, z = 44 }, 3)
    and not real_prop_collision:blocks_step({ x = 77, y = 3, z = 44.5 }, 3)
    and real_prop_collision:blocks_step({ x = 79, y = 3, z = 43.5 }, 3))
local real_rom = real_fs:read("third_party/FFA-Disassembly/rom.gb")
assert(require("love.assets.map00_art_selftest").run(real_rom)
    and require("love.assets.room_setup_program_selftest").run(real_rom)
    and require("love.assets.room_story_program_selftest").run(real_rom)
    and require("love.render.ffa_hud_selftest").run(real_rom))
assert(require("love.app.room_session_selftest").run(real_fs, real_rom))
local source_spawns = assert(NpcSpawnAssets.decode(real_rom))
local spawnable_npcs = assert(NpcSpawnableAssets.decode(real_rom, source_spawns))
assert(spawnable_npcs.actor_count == 182 and spawnable_npcs.definitions[0x11]
    and spawnable_npcs.stats[0x11] and not NpcSpawnableAssets.decode(real_rom, {}))
local source_actor = { actor_id = 0x11, position = { x = 77, y = 3, z = 44.5 },
    direction_index = 3, initial_direction = 8 }
local rom_random = assert(Random.from_rom(real_rom, 0, 0))
local assets_random = assert(Random.from_rom(real_rom, 0, 0))
local rom_actor = assert(NpcRoster.entry_from_source(real_rom, source_actor, {}, rom_random))
local assets_actor = assert(NpcRoster.entry_from_assets(spawnable_npcs, source_actor, assets_random))
assert(rom_actor.current_hp == assets_actor.current_hp
    and rom_actor.behavior_delay == assets_actor.behavior_delay
    and rom_actor.pose.tiles[1][1] == assets_actor.pose.tiles[1][1]
    and rom_random.state0 == assets_random.state0 and rom_random.state1 == assets_random.state1)
assert(not NpcRoster.entry_from_assets({ definitions = {}, stats = {} }, source_actor))
local item_tables, item_tables_error = ItemTables.decode_tables(real_rom)
assert(item_tables and not item_tables_error and table_count(item_tables.items) == 57
    and #item_tables.spells == 8
    and #item_tables.equipment == 46 and item_tables.items[9].multi_use
    and item_tables.items[9].default_amount == 2 and item_tables.spells[1].mana_cost == 2)
local item_attack_set, item_attack_error = AttackAssets.decode_item_animation_set(real_rom)
assert(item_attack_set and not item_attack_error and #item_attack_set.animation_types == 65
    and item_attack_set.animation_types[1] == 0x08 and item_attack_set.animation_types[5] == 0x0C
    and item_attack_set.animation_types[0x15] == 0x0F
    and item_attack_set.animation_types[0x17] == 0x0C and item_attack_set.frames[0x0F]
    and item_attack_set.frames[0x18] and item_attack_set.frames[0x2C])
assert(not AttackAssets.decode_animation_frame("", 0))
local fire_patterns, fire_pattern_error = AttackAssets.decode_fire_homing_patterns(real_rom)
assert(fire_patterns and not fire_pattern_error and #fire_patterns.patterns == 16
    and #fire_patterns.patterns[1].steps > 0)
local progression_tables, progression_tables_error = ProgressionAssets.decode(real_rom)
assert(progression_tables and not progression_tables_error and progression_tables.thresholds[1] == 0
    and progression_tables.thresholds[2] == 16 and progression_tables.thresholds[101] == 0x0FFFFF
    and progression_tables.choices[1][1] == 1 and progression_tables.choices[1][4] == 1)
local rabite = Npc.decode_actor_definition(real_rom, Npc.TARGET_ACTOR_ID)
assert(rabite and rabite.actor_name == "NPC_RABBITE" and rabite.stat_table_index == 0x11
    and rabite.graphics.bank == 0x0A and rabite.graphics.rom_offset == 0x29000
    and rabite.graphics.tile_count == 12 and #rabite.tile_order.entries == 12)
local rabite_pose = Npc.decode_pose(rabite, 0, 0)
assert(rabite_pose and #rabite_pose.tiles == 2 and rabite_pose.source_tiles[1] == 1)
local rabite_stats = Npc.decode_stats(real_rom, rabite.stat_table_index)
assert(rabite_stats and rabite_stats.speed == 6 and rabite_stats.physical_defense == 1); assert(require("love.assets.npc_chest_scripts_selftest").run(real_rom))
local projectile_tables, projectile_table_error = ProjectileAssets.decode_definitions(real_rom)
assert(projectile_tables and not projectile_table_error)
local projectile_definition_count = 0
for _ in pairs(projectile_tables.definitions) do
    projectile_definition_count = projectile_definition_count + 1
end
assert(projectile_definition_count == ProjectileAssets.RECORD_COUNT)
local cardinal_projectile = projectile_tables.definitions[0]
assert(cardinal_projectile.collision_flags == NpcProjectile.CARDINAL
    and cardinal_projectile.speed == 8 and cardinal_projectile.size_pixels == 8
    and cardinal_projectile.element == 1 and cardinal_projectile.power == 10
    and #cardinal_projectile.pattern.records == 1
    and cardinal_projectile.pattern.bytes == string.char(0x11, 0x08, 0x00, 0x00))
local projectile_tile = ProjectileAssets.decode_tile(cardinal_projectile,
    cardinal_projectile.tile_order.entries:byte(1))
assert(projectile_tile and #projectile_tile.pixels == 64)
local found_projectile_families = {}
for projectile_type, definition in pairs(projectile_tables.definitions) do
    found_projectile_families[definition.collision_flags] = projectile_type
end
assert(found_projectile_families[NpcProjectile.MELEE]
    and found_projectile_families[NpcProjectile.FREE_DIRECTION])
local behavior_table = Npc.decode_behavior_table(real_rom)
assert(behavior_table and #behavior_table.rows[0] == 32 and #behavior_table.rows[29] == 32)
assert(not Npc.decode_actor_definition("", Npc.TARGET_ACTOR_ID))
local real_roster, roster_error = NpcRoster.from_filesystem(real_fs,
    "data/diorama/native-actors.txt", real_rom)
assert(real_roster and not roster_error and #real_roster.entries == 6
    and real_roster.entries[1].pose and #real_roster.entries[1].pose.tiles == 2
    and real_roster.entries[1].stats and real_roster.entries[1].pending_damage == 0)
local presentation_entry = real_roster.entries[1]
local presentation_actor = NpcActor.new(presentation_entry, world,
    { next_byte = function() return 0 end }, behavior_table)
presentation_entry.pending_pose_selector = 1
local pose_override = presentation_actor:consume_pose_override()
assert(pose_override.ok and pose_override.consumed and pose_override.selector == 1
    and pose_override.pose_animation == presentation_entry.definition.unknown_bytes:byte(2)
    and presentation_entry.pending_pose_selector == 0xFF)
local turned_pose = presentation_actor:refresh_pose(1)
assert(turned_pose.ok and turned_pose.pose_direction == 0
    and presentation_entry.pose.direction == 0
    and presentation_entry.pose.animation == presentation_entry.pose_animation)
presentation_entry.pending_pose_selector = 6
local invalid_pose_override = presentation_actor:consume_pose_override()
assert(not invalid_pose_override.ok and invalid_pose_override.error:find("outside NPC_DATA", 1, true))
local player_combat, player_combat_error = PlayerCombat.from_rom(real_rom)
assert(player_combat and not player_combat_error and player_combat.attack_power == 6
    and player_combat.total_dp == 6 and player_combat.weapon_id == 1)
local random_state, random_error = Random.from_rom(real_rom, 0, 0)
assert(random_state and not random_error)
local expected_random = (real_rom:byte(Random.TABLE_OFFSET + 2)
    + real_rom:byte(Random.TABLE_OFFSET + 1)) % 256
assert(random_state:next_byte() == expected_random and random_state.state0 == 1)
local projectile_runtime = ProjectileRuntime.new()
projectile_runtime:configure(projectile_tables.definitions, world,
    { next_byte = function() return 0 end }, { total_dp = 0, elemental_resistances = 0 })
local shielded_projectile = PlayerShieldBlock.projectile(
    { x = 1, y = 0, z = 1 }, 1, { x = 0, y = 0, z = 1 }, 1, 0x80, 0x80, 0)
assert(shielded_projectile.ok and shielded_projectile.shielded
    and shielded_projectile.collision_direction == 2)
local diagonal_shield = PlayerShieldBlock.projectile(
    { x = 1, y = 0, z = 1 }, 1, { x = 0, y = 0, z = 0 }, 1, 0x80, 0x80, 0)
assert(diagonal_shield.ok and diagonal_shield.shielded
    and diagonal_shield.collision_direction == 6)
local unshielded_projectile = PlayerShieldBlock.projectile(
    { x = 1, y = 0, z = 1 }, 0, { x = 0, y = 0, z = 1 }, 1, 0x80, 0x80, 0)
assert(unshielded_projectile.ok and not unshielded_projectile.shielded)
local projectile_spawn = projectile_runtime:spawn({ position = { x = 1, y = 0, z = 1 },
    direction = 1, owner_object_id = 7, projectile_type = 0 }, { x = 1.5, y = 0, z = 1 })
assert(projectile_spawn.ok and projectile_spawn.spawned and #projectile_spawn.projectile.pose.tiles == 8)
local projectile_tick = projectile_runtime:tick({ x = 1.5, y = 0, z = 1 }, 0, {})
assert(projectile_tick.ok and #projectile_tick.hits == 1 and projectile_tick.hits[1].damage == 11
    and #projectile_runtime.projectiles == 0)
local random_reads = 0
local shielded_runtime = ProjectileRuntime.new()
shielded_runtime:configure(projectile_tables.definitions, world,
    { next_byte = function()
        random_reads = random_reads + 1
        return 0
    end }, { total_dp = 0, elemental_resistances = 0,
        shield_elements = 0x80, main_game_state = 0 })
local shield_hit = { position = { x = 1, y = 0, z = 1 }, direction = 1,
    power = 23, element = 0x80, status_effect = 0 }
local shield_damage, shield_error = shielded_runtime:_damage_result(shield_hit,
    { x = 1.5, y = 0, z = 1 }, 1)
assert(shield_damage and not shield_error and shield_hit.shielded
    and shield_hit.damage == 0 and random_reads == 0)
local projectile_blocker = PropCollision.new({ entries = { {
    model = blocking_model, position = { x = 1.53125, y = 0, z = 1.03125 },
} } })
local blocked_projectile_runtime = ProjectileRuntime.new()
blocked_projectile_runtime:configure(projectile_tables.definitions, world,
    { next_byte = function() return 0 end }, { total_dp = 0, elemental_resistances = 0 },
    projectile_blocker)
assert(blocked_projectile_runtime:spawn({ position = { x = 1, y = 0, z = 1 },
    direction = 1, owner_object_id = 7, projectile_type = 0 }, { x = 99, y = 0, z = 99 }).spawned)
local blocked_projectile_tick = blocked_projectile_runtime:tick({ x = 99, y = 0, z = 99 }, 0, {})
assert(blocked_projectile_tick.ok and blocked_projectile_tick.results[1].phase == "blocked"
    and #blocked_projectile_runtime.projectiles == 0)
local free_projectile = NpcProjectile.create(projectile_tables.definitions[1],
    { x = 1, y = 0, z = 1 }, 1, 7, { x = 1.5, y = 0, z = 1 })
assert(free_projectile and free_projectile.movement_speed >= 4
    and free_projectile.movement_speed <= 8)
local free_tick = free_projectile:tick(function() return 0 end,
    { x = 99, y = 0, z = 99 })
assert(free_tick.ok and free_tick.phase == "moved")
local melee_projectile = NpcProjectile.create(projectile_tables.definitions[0x10],
    { x = 1, y = 0, z = 1 }, 1, 7)
assert(melee_projectile)
local melee_tick = melee_projectile:tick(function() return 0 end,
    { x = 99, y = 0, z = 99 }, { ok = true, active = true,
        position = { x = 1, y = 0, z = 1 }, direction = 1 })
assert(melee_tick.ok and melee_tick.phase == "melee_moved")
local function put_bytes(data, offset, bytes)
    return data:sub(1, offset) .. bytes .. data:sub(offset + #bytes + 1)
end
local synthetic_rom = string.rep(string.char(0), 0x40000)
local tile_pattern = string.char(0xFF, 0x00, 0x00, 0xFF, 0xFF, 0x00, 0x00, 0xFF,
    0xFF, 0x00, 0x00, 0xFF, 0xFF, 0x00, 0x00, 0xFF)
for _, tile in ipairs({ 1, 2, 3, 4, 0x9C, 0x9D, 0x9E, 0x9F }) do
    synthetic_rom = put_bytes(synthetic_rom, Player.PLAYER_GRAPHICS_OFFSET + tile * 16, tile_pattern)
end
for _, animation in ipairs({ 0, 4, 8, 12, 16, 20, 24, 28,
    0xC0, 0xC4, 0xC8, 0xCC, 0xD0, 0xD4, 0xD8, 0xDC }) do
    local order = Player.TILE_ORDER_TABLE_OFFSET + (animation % 4) * 0x100
        + animation - animation % 4
    local tiles = animation >= 0xC0 and string.char(0x9C, 0x9D, 0x9E, 0x9F)
        or string.char(1, 2, 3, 4)
    synthetic_rom = put_bytes(synthetic_rom, order, tiles)
end
local pose_set = Player.decode_pose_set(synthetic_rom)
assert(pose_set and #pose_set.poses == 16 and pose_set.poses[1].source_tiles[1] == 1
    and pose_set.poses[9].source_tiles[1] == 0x9C and pose_set.poses[1].tiles[1][1] == 1)
assert(require("love.assets.player_selftest").run())
assert(require("love.app_selftest").run(fs, sword_frame)); assert(AttackSelftests.run() and RoomNpcSelftest.run() and AttackMagicSelftest.run(sword_frame))
assert(NpcSpawnStateSelftest.run() and RoomNpcLifecycleSelftest.run() and RoomArtRuntimeSelftest.run())
assert(require("love.game.player_form_selftest").run() and require("love.game.player_shield_contact_reaction_selftest").run())
assert(require("love.game.room_story_visual_effects_selftest").run())
assert(require("love.game.room_story_player_step_selftest").run() and require("love.game.room_setup_runtime_selftest").run() and require("love.game.room_story_runner_selftest").run() and require("love.game.room_story_session_selftest").run() and ChestSessionSelftest.run())
