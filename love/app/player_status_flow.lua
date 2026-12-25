-- The player's status ailments in the live session: the per-tick status consequence, the infliction roll
-- a damaging hit queues, and the status window that applies the ailment when it closes.
local Difficulty = require("love.game.difficulty")
local LevelUp = require("love.game.level_up")
local PlayerStatus = require("love.game.player_status")

local PlayerStatusFlow = {}

function PlayerStatusFlow.tick(app)
    local result = app.player_status:tick(app.player_vitals.max_hp, app.player_vitals.current_hp, 0)
    assert(result.ok, result.error)
    if result.damage > 0 then
        assert(app.player_vitals:subtract_damage(Difficulty.poison(app.player_combat, result.damage, app.player_vitals.current_hp)).ok)
    end
    if result.healing > 0 then
        assert(app.player_vitals:restore_health(result.healing).ok)
    end
    app.last_status_tick = result
    PlayerStatusFlow.settle_music(app)
end

-- endStatusEffectMusicIfGood 02:79D2, once the last ailment is over or healed.
function PlayerStatusFlow.settle_music(app)
    local audio = app.audio_session
    if audio and audio.jingle and audio.jingle ~= LevelUp.FANFARE_MUSIC_REQUEST and app.player_status.flags % 16 == 0 then
        assert(audio:resume_song())
    end
end

function PlayerStatusFlow.queue_after_hit(app, hit)
    if app.status_infliction:is_active() or not app.random_state
        or hit.damage == nil or hit.damage <= 0 then
        return false
    end
    local roll = PlayerStatus.resolve_infliction(hit.status_effect or 0, app.random_state:next_byte())
    assert(roll.ok, roll.error)
    hit.status_inflicted = roll.inflicted
    hit.status_random_byte = roll.random_byte
    if roll.inflicted ~= 0 then
        local queued = app.status_infliction:begin(roll.inflicted, app.input.held_buttons)
        assert(queued.ok, queued.error)
        if queued.started then assert(app.audio_session:sound_effect(queued.sfx_id)) end
        return queued.started
    end
    return false
end

-- Returns whether the window blocks gameplay this tick.
function PlayerStatusFlow.advance_window(app, held_buttons)
    local was_active = app.status_infliction:is_active()
    local result = app.status_infliction:tick(held_buttons)
    assert(result.ok, result.error)
    if result.completed then
        local applied = app.player_status:inflict(result.status_mask)
        assert(applied.ok, applied.error)
        if app.player_combat.expert and result.status_mask / PlayerStatus.MOOGLE % 2 >= 1 then
            app.player_status.duration_remaining[PlayerStatus.MOOGLE] = Difficulty.MOOGLE_FRAMES
        end
        assert(app.audio_session:play_jingle(result.music_id))
    end
    return was_active or result.blocks_gameplay
end

return PlayerStatusFlow
