local Input = require("love.input")
local LevelUp = require("love.game.level_up")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerVitals = require("love.game.player_vitals")
local Progression = require("love.game.progression")

local LevelUpSelftest = {}

local Latency = require("love.game.menu_dispatch_latency")

local function advance_window(state, stats, vitals, mana, refresh)
    for _ = 1, 256 do
        if not state.window_stage then return end
        local result = state:handle(0, stats.values, vitals, mana, nil, refresh)
        assert(result.ok)
    end
    error("level-up window did not complete within the source timing budget")
end

-- One menu tick. The press is edge-triggered, so only the tick that must consume it carries A; every
-- later tick on the same ladder hop carries nothing, exactly as the guest's joypad edge does.
--
-- gameStateMenu (bank02 $4860) runs exactly one menu function per tick and publishes its successor into
-- wMenuStateFunctionNew ($5877), which jp_02_5922 ($5945/$5948) copies into the current function at the
-- end of the tick -- so every hop on a ladder is exactly one tick. A press therefore no longer advances
-- the route on the call that carried it, and this test asserts that measured delay instead of the
-- immediacy it replaced.
local function tick(state, stats, vitals, mana, refresh, pressed)
    local result = state:handle(pressed or 0, stats.values, vitals, mana, nil, refresh)
    assert(result.ok, "a menu tick refused: " .. tostring(result.error))
    return result
end

-- The prompt only reads the joypad once its own readiness says so, which is the guest's
-- `dialog == .. && state == ..` condition; asking before that would press a key into a ladder that
-- has not reached the function that reads it.
local function prompt_ready(state)
    local prompt = state:prompt()
    return prompt ~= nil and prompt.ready == true
end

-- Drive menu ticks until the predicate holds, and return how many it took. Presses A on the first tick
-- the prompt is ready for -- or on every tick once it is, since the guest's own prompt waits for it -- and
-- presses nothing while a window owns the route.
-- Tick 1 is the tick that carries the press, so the returned count is measured from the press itself
-- against the ladder's own budget.
--
-- The count returned is menu ticks *after* the press, which is what the ladder's hops measure. A press
-- the caller already sent before calling this is tick zero, so callers that pre-press pass no press here.
-- Also returns whether the effect had already landed on the press tick itself, which must be false for
-- every prompt on this route: that immediacy is what the ladder replaced.
local function pump_until(state, stats, vitals, mana, refresh, predicate, what, with_press, button)
    local pressed_at
    local press_button = button or Input.A
    for ticks = 1, 256 do
        local press = 0
        if with_press and state.window_stage == nil and prompt_ready(state) then
            press, pressed_at = press_button, pressed_at or ticks
        end
        tick(state, stats, vitals, mana, refresh, press)
        if predicate() then return ticks - (pressed_at or 0), ticks == pressed_at end
    end
    error("level-up route never reached " .. what .. " within the source timing budget")
end

-- The prompt's total budget in menu ticks: the ticks it spends arming plus every hop on its ladder.
-- gameStateMenu (bank02 $4860) runs one menu function per tick and publishes its successor at the end of
-- it, so a hop is a tick.
--
-- This test asserts three things and deliberately not a fourth. It asserts that an effect is NOT
-- immediate -- that immediacy is exactly what the ladder replaced -- and that each one lands inside the
-- ladder's own tick budget, so a route that overruns or never arrives fails here.
--
-- It does NOT assert which hop carries an effect, and that is a real limit rather than an omission. I
-- tried: comparing the measured tick against `Latency.effect_ticks` is self-referential, because that is
-- the ladder's own hop count, so moving an effect one hop earlier inside the ladder left the assertion
-- green. Which hop carries which effect is the ladder's claim, and the only thing that can falsify it is
-- the guest -- which tools/check_level_up_lifecycle_oracle.py does, at 159/159 ordered events.
local function budget_ticks(prompt)
    return assert(Latency.ticks_arm(prompt)) + assert(Latency.effect_ticks(prompt))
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

    -- The level does NOT move on the call that carried the press: bank02's ladder costs a measurable
    -- number of ticks, and that immediacy is exactly what this replaced.
    local increment_budget = budget_ticks("level_increment")
    local increment_ticks, increment_same_tick = pump_until(state, stats, vitals, mana, refresh,
        function() return state.phase == LevelUp.GROWTH_MESSAGE and progression.level == 2 end,
        "the level increment", true)
    assert(not increment_same_tick,
        "the level incremented on the press tick, which is the immediacy the ladder replaced")
    assert(progression.level == 2, "the ladder's own effect must increment the level")
    assert(increment_ticks <= increment_budget,
        "the level increment landed after " .. increment_ticks .. " ticks, over the ladder's "
        .. increment_budget .. "-tick budget")
    assert(progression.level == 2, "the ladder's own effect must increment the level")
    advance_window(state, stats, vitals, mana, refresh)

    -- The growth message's press opens the selection's window on one ladder hop; the phase only becomes
    -- SELECT once that window has drawn, so the hop is asserted and the arrival is left to the bounded
    -- pump rather than being given a formula this test would have to invent.
    local open_budget = budget_ticks("growth_message")
    local open_ticks = pump_until(state, stats, vitals, mana, refresh,
        function() return state.window_stage ~= nil end, "the growth selection window", true)
    assert(open_ticks <= open_budget,
        "the growth selection window opened after " .. open_ticks .. " ticks, over the ladder's "
        .. open_budget .. "-tick budget")
    advance_window(state, stats, vitals, mana, refresh)

    -- The cursor is moved by call_02_4aa2 ($4aa2), which writes wSelectedMenuIndex ($4acc) and leaves
    -- wMenuStateCurrentFunction alone -- so it is not a ladder hop and takes no tick of its own.
    pump_until(state, stats, vitals, mana, refresh, function() return state.cursor == 2 end,
        "the growth cursor", true, Input.DOWN)
    assert(state.cursor == 2, "a DOWN press must move the growth cursor to the second row")
    local confirm_budget = budget_ticks("growth_preview")
    local confirm_ticks = pump_until(state, stats, vitals, mana, refresh,
        function() return state.phase == LevelUp.CONFIRM end, "the confirmation", true)
    assert(confirm_ticks <= confirm_budget,
        "the confirmation arrived after " .. confirm_ticks .. " ticks, over the ladder's "
        .. confirm_budget .. "-tick budget")
    advance_window(state, stats, vitals, mana, refresh)

    local applied
    local apply_budget = budget_ticks("growth_confirm")
    local apply_ticks = pump_until(state, stats, vitals, mana, refresh,
        function() return state.phase == LevelUp.POST_STATUS end, "the stat application", true)
    assert(apply_ticks <= apply_budget,
        "the stat application landed after " .. apply_ticks .. " ticks, over the ladder's "
        .. apply_budget .. "-tick budget")
    applied = tick(state, stats, vitals, mana, refresh, Input.A)
    assert(applied.ok and stats.values.power == 4 and stats.values.wisdom == 4
        and vitals.max_hp == 19 and vitals.current_hp == 19 and mana.max_mana == 8 and mana.current_mana == 8)
    assert(state.phase == LevelUp.POST_STATUS and refreshes == 1)
    advance_window(state, stats, vitals, mana, refresh)
    -- The route's last prompt, `route_end`, reports itself ready only after its own ladder, so the
    -- completing press is pumped rather than sent blind.
    local final = pump_until(state, stats, vitals, mana, refresh,
        function() return not state:is_active() end, "the route's completion", true)
    assert(final >= 1 and not state:is_active(),
        "the level-up route must complete and leave no active state behind")
    return true
end

return LevelUpSelftest
