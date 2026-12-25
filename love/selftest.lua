package.path = "./?.lua;./?/init.lua;" .. package.path
do
    local file = assert(io.open("third_party/FFA-Disassembly/rom.gb", "rb"), "the selftest needs your ROM at third_party/FFA-Disassembly/rom.gb")
    require("love.assets.npc_motion_tables").load(file:read("*a"))
    file:close()
end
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
local DifficultySelftest = require("love.game.difficulty_selftest")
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
-- A slot's dispatcher entry returns the guest's {ok, survivors} verdict and takes the placement
-- callback, because one pass of runPlayerAttackObjectFunctions decides both.
local function always_place()
    return { allowed = true }
end
assert(attack_timeline:begin(sword_frame, sword_frame.programs[8], 3, { x = 2, y = 1, z = 4 },
    { x = 32, y = 64 }))
assert(attack_timeline.current_step == 0 and attack_timeline.current_position.x == 3)
-- The frame header's speed is 4 ticks, so three passes only count the timer down; the fourth
-- applies record one, whose control byte $01 converts the slot into the state-3 wrap.
for _ = 1, 3 do
    assert(attack_timeline:tick(0, always_place).survivors == 1 and attack_timeline.current_step == 0)
end
local requested_state
local state_host = { enter_state = function(_, state) requested_state = state end }
local applied = attack_timeline:tick(0, always_place, state_host)
assert(applied.ok and applied.survivors == 1 and attack_timeline.current_step == 1
    and attack_timeline.function_state == ActiveAttack.FUNCTION_WRAPPING
    and requested_state == ActiveAttack.STATE_SPINNING)
-- The wrap restarts at the stream instead of retiring, so the slot stays alive across passes.
for _ = 1, 12 do
    attack_timeline:tick(0, always_place, state_host)
end
assert(attack_timeline.active,
    "the state-3 wrap retired at end-of-records")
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
for _, path in ipairs({ "data/palettes/colour.txt", "data/diorama/voxels/conifer.vox" }) do
    local fixture_file = assert(io.open(path, "rb"))
    files[path] = fixture_file:read("*a")
    fixture_file:close()
end
local fs = {
    read = function(_, path) assert(files[path], "missing fixture " .. path); return files[path] end,
    list = function() return { "00-00-00.terrain", "00-map.terrain" } end,
    exists = function(_, path) return files[path] ~= nil end,
}
local world = Terrain.from_filesystem(fs, "data/diorama/terrain", 0x00)
-- One lattice step is one guest pixel; a position between lattice points has no guest Y/X.
local lattice_source = world:source_pixel_position({ x = 17.5, y = 0, z = 15.0625 })
assert(lattice_source.x == 120 and lattice_source.y == 113)
assert(world:source_pixel_position({ x = 17.53, y = 0, z = 15 }) == nil
    and world:source_pixel_position({ x = 17.5, y = 0, z = 15.01 }) == nil)
local map_path = "data/diorama/terrain/00-map.terrain"
local valid_map = files[map_path]
files[map_path] = valid_map:gsub("projection=world", "projection=unknown")
local malformed_projection = pcall(Terrain.from_filesystem, fs, "data/diorama/terrain", 0x00)
files[map_path] = valid_map
assert(not malformed_projection, "invalid support projection must fail during world construction")
files[map_path] = nil
local unsupported = Terrain.from_filesystem(fs, "data/diorama/terrain", 0x00)
assert(#unsupported.supports == 0 and unsupported:floor_at({ x = 0.5, z = 0.5 }) == 0,
    "a map without a map file has no supports and keeps its room floors")
files[map_path] = "# no supports\n"
local empty_map = pcall(Terrain.from_filesystem, fs, "data/diorama/terrain", 0x00)
files[map_path] = valid_map
assert(not empty_map, "a map file without records is refused; a map without supports has no map file")
assert(SupportGeometrySelftest.run())
assert(require("love.world.terrain_climb_selftest").run())
assert(require("love.world.terrain_occupancy_selftest").run())
assert(DioramaSelftest.run())
assert(TerrainArtSelftest.run())
assert(SpriteGeometrySelftest.run())
local blocking_model = NavigationSelftest.run(world)
local input = Input.new()
input:keypressed("right")
input:keypressed("left")
assert(input:actions().right and input:actions().left)
input:consume_frame()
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
assert(DifficultySelftest.run())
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
-- bank00 $0749-$0752 consults the authored gate only from an 8-pixel-aligned source, so the
-- obstruction case has to start aligned; the unaligned source that reached the gate before is
-- covered by the NPC action differential's own collision-call comparison.
motion_input.floor_query = function() return nil end
motion_input.source = { x = 8, y = 8 }
motion_input.position = { x = 1, y = 0, z = 1 }
motion = NpcMotion.dispatch(motion_input)
assert(motion.ok and motion.movement == "authored_obstruction" and motion.action_result == 2
    and motion.source_pixels.x == 8 and motion.object_direction_byte == 0x01)
-- The same unaligned source the guest walks straight through: the gate is never consulted, so the
-- refused floor cannot become an obstruction and the step lands on the grid instead.
motion_input.source = { x = 10, y = 8 }
motion_input.position = { x = 1.625, y = 0, z = 1 }
motion = NpcMotion.dispatch(motion_input)
assert(motion.ok and motion.movement == "grid_complete" and motion.action_result == 2
    and motion.source_pixels.x == 8 and motion.object_direction_byte == 0x01)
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
    real_fs = require("love.app.game_files").new()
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
        list = function(_, path)
            local items, pipe = {}, assert(io.popen("ls " .. path))
            for line in pipe:lines() do items[#items + 1] = line end
            pipe:close()
            return items
        end,
    }
end
local real_props = Props.from_filesystem(real_fs, "data/diorama/props/00.props", "data/diorama/voxels")
local real_voxel_count = 0
for _, entry in ipairs(real_props.entries) do
    real_voxel_count = real_voxel_count + #entry.model.voxels
end
assert(#real_props.entries == 8 and real_voxel_count == 9934)
local real_prop_collision = PropCollision.new(real_props)
assert(real_prop_collision:occupied_footprint_count() > 0
    and real_prop_collision:blocks_step({ x = 75, y = 0, z = 44 }, 0)
    and not real_prop_collision:blocks_step({ x = 77, y = 3, z = 44.5 }, 3)
    and real_prop_collision:blocks_step({ x = 79, y = 3, z = 43.5 }, 3))
local real_rom = real_fs:read("third_party/FFA-Disassembly/rom.gb")
assert(require("love.assets.map_art_selftest").run(real_rom)
    and require("love.assets.room_setup_program_selftest").run(real_rom)
    and require("love.assets.room_story_program_selftest").run(real_rom)
    and require("love.game.room_setup_handoff_selftest").run(real_rom)
    and require("love.game.room_story_special_effect_selftest").run(real_rom)
    and require("love.render.ffa_hud_selftest").run(real_rom)
    and require("love.game.shop_window_selftest").run(real_rom))
assert(require("love.app.room_session_selftest").run(real_fs, real_rom))
assert(require("love.app.room_story_activation_selftest").run(real_fs, real_rom))
assert(require("love.app.authored_reach_selftest").run(real_fs, real_rom))
assert(require("love.app.hillside_walk_selftest").run(real_fs, real_rom))
assert(require("love.app.stage_design_selftest").run(real_fs, real_rom))
assert(require("love.app.dungeon_selftest").run(real_fs, real_rom))
assert(require("love.app.stage_story_selftest").run(real_fs, real_rom))
assert(require("love.app.quest_area_selftest").run(real_fs, real_rom))
assert(require("love.app.player_contact_selftest").run(real_fs, real_rom))
assert(require("love.app.story_operations_selftest").run(real_fs, real_rom))
assert(require("love.game.boss_runtime_selftest").run(real_rom))
assert(require("love.app.boss_fight_selftest").run(real_fs, real_rom))
assert(require("love.app.follower_selftest").run(real_fs, real_rom))
assert(require("love.app.mount_selftest").run(real_fs, real_rom))
assert(require("love.app.creature_places_selftest").run(real_fs, real_rom))
assert(require("love.world.stage_slopes_selftest").run(real_fs))
assert(require("love.app.round_world_selftest").run(real_fs, real_rom))
assert(require("love.app.map_overview_selftest").run(real_fs, real_rom))
assert(require("love.app.ending_selftest").run(real_fs, real_rom))
assert(require("love.app.player_slide_selftest").run(real_fs, real_rom))
assert(require("love.app.push_object_selftest").run(real_fs, real_rom))
assert(require("love.app.opening_selftest").run(real_fs, real_rom))
assert(require("love.app.room_load_selftest").run(real_fs, real_rom))
assert(require("love.app.room_touch_selftest").run(real_fs, real_rom))
assert(require("love.app.attack_launch_selftest").run(real_fs, real_rom))
assert(require("love.app.player_attack_selftest").run(real_fs, real_rom))
assert(require("love.app.topple_interiors_selftest").run(real_fs, real_rom))
assert(require("love.app.shop_talk_selftest").run(real_fs, real_rom))
assert(require("love.app.room_door_selftest").run(real_fs, real_rom))
assert(require("love.game.gear_upgrade_selftest").run(real_fs, real_rom))
assert(require("love.app.handy_play_selftest").run(real_fs, real_rom))
assert(require("love.app.secret_wall_selftest").run(real_fs, real_rom))
assert(require("love.app.jingle_selftest").run(real_fs, real_rom))
assert(require("love.app.save_resume_selftest").run(real_fs, real_rom))
assert(require("love.app.cave_route_selftest").run(real_fs, real_rom))
assert(require("love.app.town_reach_selftest").run(real_fs, real_rom))
assert(require("love.app.passive_respawn_selftest").run(real_fs, real_rom))
assert(require("love.game.actor_walkability_selftest").run(real_fs, real_rom))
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
local item_attack_set, item_attack_error = AttackAssets.decode_animation_set(real_rom)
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
for _, case in ipairs({ { 0x20, 0, 0 }, { 0x20, 4, 1 }, { 0x20, 6, 0 }, { 0x60, 4, 2 }, { 2, 0, 4 } }) do
    assert(presentation_actor:step_pose(case[1], { x = 16, y = case[2] }).ok
        and presentation_entry.pose.animation == presentation_entry.definition.unknown_bytes:byte(case[3] + 1))
end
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
assert(projectile_spawn.ok and projectile_spawn.spawned and #projectile_spawn.projectile.pose.tiles == 2)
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
    { x = 1, y = 0, z = 1 }, 1, 7, { x = 1.5, y = 0, z = 1 },
    function(position) return world:source_pixel_position(position) end)
assert(free_projectile and free_projectile.movement_speed >= 4
    and free_projectile.movement_speed <= 8)
local free_tick = free_projectile:tick(function() return 0 end,
    { x = 99, y = 0, z = 99 })
assert(free_tick.ok and free_tick.phase == "moved")
local melee_projectile = NpcProjectile.create(projectile_tables.definitions[0x10],
    { x = 1, y = 0, z = 1 }, 1, 7)
assert(melee_projectile)
-- A flyer shoots over water at any height (issue 0225); a place between two pixels is still refused.
assert(NpcProjectile.create(projectile_tables.definitions[0x10], { x = 1, y = -0.4, z = 1 }, 1, 7)
    and not NpcProjectile.create(projectile_tables.definitions[0x10], { x = 1.01, y = 0, z = 1 }, 1, 7))
local melee_tick = melee_projectile:tick(function() return 0 end,
    { x = 99, y = 0, z = 99 }, { ok = true, active = true,
        position = { x = 1, y = 0, z = 1 }, direction = 1 })
assert(melee_tick.ok and melee_tick.phase == "melee_moved")
-- Its owner reels from a slanting blow, facing two ways: the blade goes with the first of them (rotateVector 09:41AD).
melee_projectile.movement_delay = 1
local reeling_tick = melee_projectile:tick(function() return 0 end,
    { x = 99, y = 0, z = 99 }, { ok = true, active = true, position = { x = 1, y = 0, z = 1 }, direction = 5 })
assert(reeling_tick and reeling_tick.phase == "melee_moved" and reeling_tick.direction == 1)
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
assert(require("love.npc_behavior_selftest").run(world, blocking_model))
assert(require("love.selftest_suite").run({
    ["love.app_selftest"] = { fs, sword_frame },
    ["love.game.attack_magic_selftest"] = { sword_frame },
}))
