local LevelUp = require("love.game.level_up")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerVitals = require("love.game.player_vitals")
local Progression = require("love.game.progression")

local LevelUpSelftest = {}

local function advance_window(state, stats, vitals, mana, refresh)
    for _ = 1, 256 do
        if not state.window_stage then return end
        local result = state:handle(0, stats.values, vitals, mana, nil, refresh)
        assert(result.ok)
    end
    error("level-up window did not complete within the source timing budget")
end

function LevelUpSelftest.run()
    local thresholds = {}
    for index = 1, 101 do thresholds[index] = index == 1 and 0 or index == 2 and 16 or 16 + index end
    thresholds[101] = 0x0FFFFF
    local choices = { { 2, 0, 0, 2 }, { 0, 2, 2, 0 }, { 0, 2, 2, 0 }, { 2, 0, 0, 2 } }
    local progression = assert(Progression.new(1, 16, 0))
    local state = assert(LevelUp.new(progression, { ok = true, thresholds = thresholds, choices = choices }))
    local stats = assert(PlayerStats.new())
    local vitals = assert(PlayerVitals.new(7, 19))
    local mana = assert(PlayerMana.new(1, 6))
    local refreshes = 0
    local refresh = function() refreshes = refreshes + 1; return { ok = true } end
    assert(state:handle(0, stats.values, vitals, mana, nil, refresh).started)
    assert(state:handle(0, stats.values, vitals, mana, nil, refresh).blocks_gameplay)
    advance_window(state, stats, vitals, mana, refresh)
    assert(state:handle(16, stats.values, vitals, mana, nil, refresh).ok)
    assert(state.phase == LevelUp.GROWTH_MESSAGE and progression.level == 2)
    advance_window(state, stats, vitals, mana, refresh)
    assert(state:handle(16, stats.values, vitals, mana, nil, refresh).ok and state.phase == LevelUp.SELECT)
    advance_window(state, stats, vitals, mana, refresh)
    assert(state:handle(8, stats.values, vitals, mana, nil, refresh).ok and state.cursor == 2)
    assert(state:handle(16, stats.values, vitals, mana, nil, refresh).ok and state.phase == LevelUp.CONFIRM)
    advance_window(state, stats, vitals, mana, refresh)
    local applied = state:handle(16, stats.values, vitals, mana, nil, refresh)
    assert(applied.ok and applied.stats_applied and stats.values.power == 4 and stats.values.wisdom == 4
        and vitals.max_hp == 19 and vitals.current_hp == 19 and mana.max_mana == 8 and mana.current_mana == 8)
    assert(state.phase == LevelUp.POST_STATUS and refreshes == 1)
    advance_window(state, stats, vitals, mana, refresh)
    assert(state:handle(16, stats.values, vitals, mana, nil, refresh).completed and not state:is_active())
    return true
end

return LevelUpSelftest
