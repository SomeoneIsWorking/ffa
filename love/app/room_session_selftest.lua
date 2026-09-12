local App = require("love.app")

local Selftest = {}

function Selftest.run(filesystem, rom)
    local app_filesystem = setmetatable({ list = function()
        return { "00-07-05.terrain", "00-07-06.terrain", "00-08-05.terrain", "00-map.terrain" }
    end }, { __index = filesystem })
    local app = App.new(app_filesystem)
    app:load(rom)
    assert(app.rom_ready and not app.error_message and app.room_session)
    assert(app.world:floor_at({ x = 79.5, z = 44.5 }) == 3
        and app.world:floor_at({ x = 80, z = 44.5 }) == 3
        and app.world:floor_at({ x = 80.5, z = 44.5 }) == 3
        and app.world:floor_at({ x = 86, z = 44.5 }) == 0,
        "the authored support must continue across the eastern room seam")
    assert(app.world:floor_for_step({ x = 79.9375, z = 44.5 },
        { x = 80, z = 44.5 }) == 3)
    local projected = assert(app.world:project_position({ x = 79.5, z = 44.5 }))
    assert(projected.x == 79.5 and projected.y == 3 and projected.z == 47.5,
        "source-projected support must align the player with its visible cap")
    local cap_voxels = 0
    local seam_left, seam_right = false, false
    for _, cap in ipairs(app.world.support_caps) do
        cap_voxels = cap_voxels + cap.voxel_count
        if cap.y == 3 and cap.z0 <= 47.5 and cap.z1 > 47.5 then
            seam_left = seam_left or (cap.x0 <= 79.5 and cap.x1 > 79.5)
            seam_right = seam_right or (cap.x0 <= 80.5 and cap.x1 > 80.5)
        end
    end
    assert(cap_voxels > 1000 and seam_left and seam_right,
        "real authored support caps must cover both sides of the room seam")
    assert(#app.world.support_sides > 0, "raised support must expose 3D cliff side surfaces")
    assert(app.room_session.npcs.actor_count == 182 and app.room_session.rom == nil)
    assert(app.room_session.active_room.x == 7 and app.room_session.active_room.z == 5)
    assert(#app.actors == 2 and app.chest_session.lifecycle == app.room_npc_lifecycle)
    local checkpoint = app:capture_save()
    assert(checkpoint.ok, checkpoint.error)
    local first_actors = app.actors
    local random0, random1 = app.random_state.state0, app.random_state.state1
    local unchanged = app:activate_room(false)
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
    local interrupted = app:restore_save(checkpoint.snapshot)
    app.room_session.runner.state = "idle"
    assert(not interrupted.ok and app.room_session.active_room.x == 8
        and app.simulation.position.x == 85)

    local eastern_actors = app.actors
    local restored = app:restore_save(checkpoint.snapshot)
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
    return true
end

return Selftest
