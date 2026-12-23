-- Installs the room session's current area into the live session: its actors as the targets, its
-- lifecycle and chests, a chest session over them, and the NPC runtime. Walking into an area and a
-- script's room load ($F3/$F4) both end here, so the two paths cannot disagree about what an area owns.
local BossFight = require("love.app.boss_fight")
local ChestSession = require("love.app.chest_session")
local LiveTiles = require("love.app.live_tiles")
local PlayerAttack = require("love.app.player_attack")

local RoomArea = {}

function RoomArea.install(app, current)
    local chest_session, chest_error = ChestSession.new(current.lifecycle,
        app.world, app.simulation, app.message_controller, app.room_session.runner)
    if not chest_session then return { ok = false, error = chest_error } end
    BossFight.enter_room(app, current.room)
    -- playerAttackDestroy 01:4417 (instant), 01:43E7 (shutter): nothing flies on into a room.
    PlayerAttack.stop(app)
    app.actors, app.targets = current.actors, current.actors
    app.room_npc_lifecycle = current.lifecycle
    app.chests = current.lifecycle.chests
    app.chest_session = chest_session
    app.npc_runtime:set_targets(app.targets, app.world, app.random_state, app.behavior_table,
        app.prop_collision, app.progression, current.spawn_types)
    app.npc_runtime:set_status_effects(app.player_effects.npc_status)
    app.npc_runtime:set_tile_words(LiveTiles.words(app, current.room))
    -- removeNpcObjects 00:0375 destroys enemy projectiles with the NPCs.
    app.projectile_runtime:clear()
    return { ok = true }
end

return RoomArea
