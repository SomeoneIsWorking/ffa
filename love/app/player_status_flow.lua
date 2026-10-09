-- The player's status ailments in the live session: the per-tick status consequence, the infliction roll
-- a damaging hit queues, and the status window that applies the ailment when it closes.
local PlayerStatus = require("love.game.player_status")

local PlayerStatusFlow = {}

function PlayerStatusFlow.tick(app)
    local result = app.player_status:tick(app.player_vitals.max_hp, app.player_vitals.current_hp, 0)
    assert(result.ok, result.error)
    if result.damage > 0 then
        assert(app.player_vitals:subtract_damage(result.damage).ok)
    end
    if result.healing > 0 then
        assert(app.player_vitals:restore_health(result.healing).ok)
    end
    app.last_status_tick = result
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
        assert(app.audio_session:music_request(result.music_id))
    end
    return was_active or result.blocks_gameplay
end

return PlayerStatusFlow
