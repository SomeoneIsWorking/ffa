local App = require("love.app")
local DeathChestPosition = require("love.game.death_chest_position")
local RoomNpcContext = require("love.game.room_npc_context")
local SetupRuntime = require("love.game.room_setup_runtime")
local TitleScreen = require("love.game.title_screen")
local Terrain = require("love.world.terrain")
local RoomFlow = require("love.app.room_flow")
local SessionSnapshot = require("love.game.session_snapshot")
local SessionLifecycle = require("love.app.session_lifecycle")

local Selftest = {}

-- Map-space supports: AoM drafts carry none, so the FFA-staged long-cliff rooms are a fixture.
local function check_supports(filesystem)
    local world = Terrain.from_filesystem(filesystem, "tests/fixtures/terrain_long_cliff", 0x00)
    assert(world:floor_at({ x = 79.5, z = 44.5 }) == 3
        and world:floor_at({ x = 80, z = 44.5 }) == 3
        and world:floor_at({ x = 80.5, z = 44.5 }) == 3
        and world:floor_at({ x = 86, z = 44.5 }) == 0,
        "the authored support must continue across the eastern room seam")
    assert(world:floor_for_step({ x = 79.9375, z = 44.5 },
        { x = 80, z = 44.5 }) == 3)
    local projected = assert(world:project_position({ x = 79.5, z = 44.5 }))
    assert(projected.x == 79.5 and projected.y == 3 and projected.z == 47.5,
        "source-projected support must align the player with its visible cap")
    local placed = assert(world:position_from_source({ x = 7, z = 5 }, { x = 152, y = 72 }))
    assert(placed.x == 79.5 and placed.y == 3 and placed.z == 44.5,
        "source pixels on a source-projected support must map to the map position, not its presentation")
    local round_trip = assert(world:source_pixel_position(placed))
    assert(round_trip.x == 152 and round_trip.y == 72)
    local chest = DeathChestPosition.nearest_authored(world, { x = 79.4375, y = 3, z = 44.5625 })
    assert(chest.ok and chest.source.x == 152 and chest.source.y == 72 and chest.position.z == 44.5
        and chest.position.y == 3)
    assert(world:position_from_source({ x = 7, z = 5 }, { x = 160, y = 72 }) == nil
        and world:position_from_source({ x = 7, z = 5 }, { x = 152.5, y = 72 }) == nil,
        "a source pixel outside the room or between pixels has no map position")
    local cap_voxels = 0
    local seam_left, seam_right = false, false
    for _, cap in ipairs(world.support_caps) do
        cap_voxels = cap_voxels + cap.voxel_count
        if cap.y == 3 and cap.z0 <= 47.5 and cap.z1 > 47.5 then
            seam_left = seam_left or (cap.x0 <= 79.5 and cap.x1 > 79.5)
            seam_right = seam_right or (cap.x0 <= 80.5 and cap.x1 > 80.5)
        end
    end
    assert(cap_voxels > 1000 and seam_left and seam_right,
        "support caps must cover both sides of the room seam")
    assert(#world.support_sides > 0, "raised support must expose 3D cliff side surfaces")
end

function Selftest.run(filesystem, rom)
    local app_filesystem = setmetatable({ list = function()
        return { "00-07-05.terrain", "00-07-06.terrain", "00-08-05.terrain" }
    end }, { __index = filesystem })
    local app = App.new(app_filesystem)
    app:load(rom)
    assert(app.rom_ready and not app.error_message and app.hud_font and app.status_hud,
        "validated ROM startup must bind the live HUD to decoded source art")
    assert(app.simulation == nil and app.room_session == nil and #app.actors == 0,
        "a validated ROM must reach the title screen, not a running session")
    assert(app.title_screen:is_active() and app.title_screen:current_phase() == TitleScreen.TITLE,
        "validated ROM startup must open the title menu")
    -- bank02 titleScreenOptions lists New Game first, so Z is the whole decision.
    app.input:keypressed("z")
    app:advance_title_screen()
    app.input:keyreleased("z")
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.simulation ~= nil and app.room_session ~= nil and not app.error_message,
        "the New Game decision must install the canonical session")
    assert(app.status_hud.font == app.hud_font
        and app.status_hud.top_source[2] == 0x41
        and app.status_hud.will_source[2] == 0xF8)
    check_supports(filesystem)
    assert(app.room_session.npcs.actor_count == 182 and app.room_session.rom == nil)
    assert(app.room_session.active_room.x == 7 and app.room_session.active_room.z == 5)
    assert(#app.actors == 3 and app.chest_session.lifecycle == app.room_npc_lifecycle)
    local source_script = app.room_session:record({ x = 13, z = 10 })
    assert(source_script.script_index == 214 and source_script.setup_program,
        "the room with nested source setup must retain its decoded program")
    local flags = { [120] = true }
    local progression = {
        get_script_flag = function(_, index) return { ok = true, set = flags[index] == true } end,
        set_script_flag = function(_, index, value) flags[index] = value; return { ok = true } end,
    }
    local random = { next_byte = function() return 0 end }
    local context = RoomNpcContext.new(app.room_session.scripts, app.room_session.spawns,
        progression, random)
    local first_setup = context:activate({ x = 13, z = 10 })
    assert(first_setup.ok and first_setup.active and first_setup.table_index == 3
        and first_setup.spawn_columns[1] == 0 and first_setup.spawn_columns[2] == 1
        and flags[120] == true, "room setup must stage its clear before room construction")
    assert(SetupRuntime.commit(first_setup.flag_writes, progression).ok and flags[120] == false)
    flags[13], flags[120] = true, true
    local alternate = context:activate({ x = 13, z = 10 })
    assert(alternate.ok and alternate.active and alternate.spawn_columns[1] == 2
        and alternate.spawn_columns[2] == 2 and flags[120] == true,
        "the real ROM's nested sELSE must choose its alternate spawn columns")
    flags[7] = true
    local skipped = context:activate({ x = 13, z = 10 })
    assert(skipped.ok and not skipped.active and #skipped.flag_writes == 1,
        "the outer false path must skip NPC setup but retain the source flag clear")
    local story = context:activate({ x = 7, z = 3 })
    assert(story.ok and not story.active and story.unsupported,
        "the long source story script must remain explicitly unported")
    local mixed = context:activate({ x = 9, z = 8 })
    assert(mixed.ok and mixed.active and mixed.table_index == 42
        and mixed.spawn_columns[1] == 0 and mixed.spawn_columns[2] == 2
        and mixed.unsupported,
        "an unported story suffix must not erase source NPC setup that ran first")
    local checkpoint = SessionSnapshot.capture(app)
    assert(checkpoint.ok, checkpoint.error)
    local first_actors = app.actors
    local random0, random1 = app.random_state.state0, app.random_state.state1
    local unchanged = RoomFlow.activate(app, false)
    assert(unchanged.ok and not unchanged.changed and app.actors == first_actors
        and app.random_state.state0 == random0 and app.random_state.state1 == random1)
    local floor_at = app.world.floor_at
    app.world.floor_at = function() return nil end
    local refused = app.room_session:activate(app.simulation.position, true)
    app.world.floor_at = floor_at
    assert(not refused.ok and app.room_session.active_room.x == 7
        and app.room_session.current.actors == first_actors and app.actors == first_actors
        and app.random_state.state0 == random0
        and app.random_state.state1 == random1)
    local invalid = app.room_session:activate({ x = -1, z = 44.5 })
    assert(not invalid.ok and app.room_session.active_room.x == 7
        and app.random_state.state0 == random0 and app.random_state.state1 == random1)

    local departed_chests = app.chests
    departed_chests[1] = { object_id = 7, actor_id = 0x0F }
    app.simulation.position = { x = 85, y = 0, z = 44.5 }
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.room_session.active_room.x == 8 and app.room_session.active_room.z == 5
        and app.actors ~= first_actors and app.targets == app.actors
        and app.npc_runtime.targets == app.targets
        and app.chests ~= departed_chests and #app.chests == 0
        and app.chest_session.lifecycle == app.room_npc_lifecycle)
    for _, actor in ipairs(app.actors) do
        assert(app.world:room_position(actor.position).x == 8)
    end

    app.room_session.runner.state = "running"
    local interrupted = SessionLifecycle.restore_save(app, checkpoint.snapshot)
    app.room_session.runner.state = "idle"
    assert(not interrupted.ok and app.room_session.active_room.x == 8
        and app.simulation.position.x == 85)

    local eastern_actors = app.actors
    local restored = SessionLifecycle.restore_save(app, checkpoint.snapshot)
    assert(restored.ok, restored.error)
    assert(app.room_session.active_room.x == 7 and app.room_session.active_room.z == 5
        and app.actors ~= eastern_actors and app.targets == app.actors
        and app.chest_session.lifecycle == app.room_npc_lifecycle)

    app.simulation.position = { x = 77, y = 0, z = 47.9375 }
    local southern_actors = app.actors
    app:keypressed("down")
    app:update(App.FIXED_STEP_SECONDS)
    app.input:keyreleased("down")
    assert(app.simulation.position.z == 48 and app.simulation.walking
        and app.room_session.active_room.x == 7 and app.room_session.active_room.z == 6
        and app.actors ~= southern_actors and app.npc_runtime.targets == app.actors)
    local script_record = app.room_session:record({ x = 7, z = 6 })
    local original_program = script_record.setup_program
    local start = script_record.script_source.rom_offset
    script_record.setup_program = { start = start, instructions = {
        { at = start, next = start + 2, op = "clear_flag", index = 120 },
        { at = start + 2, next = start + 4, op = "set_npc_types", table_index = 0 },
        { at = start + 4, next = start + 6, op = "spawn_npc", column = 0 },
        { at = start + 6, next = start + 7, op = "end" },
    } }
    assert(app.progression:set_script_flag(120, true).ok)
    local original_projection = app.world.source_pixel_position
    app.world.source_pixel_position = function() return nil end
    local before0, before1 = app.random_state.state0, app.random_state.state1
    local rejected = app.room_session:activate(app.simulation.position, true)
    app.world.source_pixel_position = original_projection
    assert(not rejected.ok and app.progression:get_script_flag(120).set
        and app.random_state.state0 == before0 and app.random_state.state1 == before1,
        "failed room construction must not commit staged script flags or RNG")
    script_record.setup_program = { start = start, instructions = {
        { at = start, next = start + 2, op = "clear_flag", index = 120 },
        { at = start + 2, next = start + 3, op = "end" },
    } }
    local committed = app.room_session:activate(app.simulation.position, true)
    script_record.setup_program = original_program
    assert(committed.ok and committed.changed and not app.progression:get_script_flag(120).set,
        "a completed room activation must commit its source flag write")
    return true
end

return Selftest
