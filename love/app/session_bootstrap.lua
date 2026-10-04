-- Builds every owner a live session needs from the canonical new-game projection.
--
-- This is the composition the startup decision hands off to: love/game/new_game_state.lua projects
-- FFA's initStartingStatsAndTimers and returns the player owners it built, and this module binds
-- those owners to the assets love/app.lua decoded, so a session never restates a startup value or a
-- decode of its own.
--
-- It reads app fields and returns owners; it installs nothing. love/app.lua is what puts them in
-- the session, and what tears them down again if a later step refuses.

local AttackObjectCollision = require("love.game.attack_object_tile_collision")
local NewGameState = require("love.game.new_game_state")
local PlayerCombat = require("love.game.player_combat")
local PlayerEffects = require("love.game.player_effects")
local Random = require("love.game.random")
local RoomSession = require("love.app.room_session")

local Bootstrap = {}

function Bootstrap.start(app)
    -- startLevelUp writes `hCurrentMusic = $1c` (bank00 00:3e6b); the session's playback owner is what
    -- turns that request id into audio, so the boundary is injected here rather than decoded from the
    -- ROM by the startup projection.
    local projection, session = NewGameState.from_rom(app.rom_bytes, app.progression_tables,
        function(request_id) return app.audio_session:music_request(request_id) end)
    if not projection then return nil, session end
    local random_state, random_error = Random.from_rom(app.rom_bytes, projection.authored_random.state0,
        projection.authored_random.state1)
    if not random_state then return nil, random_error end
    local attack_collision = AttackObjectCollision.new(app.map_collision,
        function(position) return app.world:room_position(position) end,
        function(_, probe) return app.world:floor_at(probe) end)
    if attack_collision.error then return nil, attack_collision.error end
    local player_effects = PlayerEffects.new(session.inventory, app.item_tables.items,
        app.item_tables.spells, session.vitals, session.mana, session.status, random_state, session.will,
        session.stats, function(stats) return PlayerCombat.refresh(session.combat, stats) end)
    local room_session, room_error = RoomSession.from_rom(app.rom_bytes, app.map_collision, app.world,
        session.progression, session.inventory, random_state, app.behavior_table, app.audio_session)
    if not room_session then return nil, room_error end
    return { projection = projection, combat = session.combat, inventory = session.inventory,
        progression = session.progression, level_up = session.level_up, vitals = session.vitals,
        mana = session.mana, stats = session.stats, status = session.status, will = session.will,
        random_state = random_state, player_effects = player_effects, room_session = room_session,
        attack_collision = attack_collision }
end

return Bootstrap