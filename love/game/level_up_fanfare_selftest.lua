-- The level-up fanfare window (dialog $21) and the preview-to-$1a handoff.
--
-- Two things are proven here, both against love/game/level_up_window.lua as the shipping owner:
--
--   1. The $21 lifecycle. startLevelUp (bank00 $3e6b) is the guest's only writer of
--      wDialogType = $21. jp_02_49f7 (bank02 $49f7) arms wLevelUpFanfareDelay with $96,
--      call_02_4a14 (bank02 $4a14) decrements it once per menu tick and falls through into
--      openLevelUpStatusScreen (bank02 $4ee1) on the tick that reaches zero, which closes the
--      window and then opens $12. The counts asserted below are windowData.$21 (bank02 $5cf4)
--      plus that close, and they match the guest trace of the retained oracle producer
--      src/app/level_up_lifecycle_oracle_main.cpp: one frame_setup (tick 2), eight frame_row
--      (ticks 3-10), three content_item (ticks 10-12) and nine close_step (ticks 162-170).
--
--   2. The preview handoff no longer synthesizes a stale $12 layer. Window:view() builds a layer
--      for whatever active_dialog is while the phase is OPENING, so leaving active_dialog at $12
--      across the handoff appended a $12 layer with the completed $18 transition's six rows. This
--      asserts on the view the window publishes, never on the flag that used to be wrong.
--
-- The fanfare song itself is the third thing: startLevelUp issues hCurrentMusic = $1c, so the
-- route's set_music request is dispatched through the real love/game/audio_session.lua boundary
-- and read back off its dispatch log. No second request path is built here.

local AudioSession = require("love.game.audio_session")
local Input = require("love.input")
local LevelUp = require("love.game.level_up")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerVitals = require("love.game.player_vitals")
local Progression = require("love.game.progression")
local Window = require("love.game.level_up_window")
local MusicProgram = require("love.assets.music_program")

local Selftest = {}

-- The guest counts one windowCloseAndRestoreHidden execution per close step, and that routine is
-- entered once for its init and once per remaining row (windowCloseInit increments the stored
-- height at bank02 $66a0). $21's eight rows are therefore nine close steps.
local CLOSE_STEPS = Window.FANFARE_OUTER_ROWS + 1

local Input_A, Input_DOWN = 16, 8

local function decoded_tables()
    local thresholds = {}
    for index = 1, 101 do thresholds[index] = index == 1 and 0 or index == 2 and 16 or 16 + index end
    thresholds[101] = 0x0FFFFF
    return { ok = true, thresholds = thresholds,
        choices = { { 2, 0, 0, 2 }, { 0, 2, 2, 0 }, { 0, 2, 2, 0 }, { 2, 0, 0, 2 } } }
end

local function top_layer(window)
    local layers = window:view().layers
    return layers[#layers]
end

-- Walk the $21 window to its completion, bucketing every tick by the phase it was in when the
-- tick began. A tick that begins in HOLDING and hands over to the close is a hold tick, and the
-- close step it starts is counted separately below, exactly as the guest's per-tick watches do.
local function trace_fanfare(window)
    local trace = { setup_ticks = 0, row_ticks = 0, row_offsets = {}, content_item_ticks = 0,
        hold_ticks = 0, close_steps = 0, completed = false, held_layer = nil }
    for _ = 1, 1024 do
        local phase = window.phase
        if phase ~= Window.OPENING and phase ~= Window.PRINTING and phase ~= Window.HOLDING
            and phase ~= Window.CLOSING then
            break
        end
        local result = window:tick()
        assert(result.ok, result.error)
        trace.completed = trace.completed or result.completed
        -- Count the ticks that ran a windowCloseAndRestoreHidden step, which is what the guest's
        -- close_step watch counts: every tick that began in CLOSING, plus the last hold tick,
        -- which call_02_4a14's fall-through spends inside the close too.
        if phase == Window.CLOSING or (phase == Window.HOLDING and window.phase == Window.CLOSING) then
            trace.close_steps = trace.close_steps + 1
        end
        -- The close hands the route to $12, which is not this window's lifecycle.
        if window.active_dialog ~= Window.FANFARE_DIALOG then break end
        if phase == Window.OPENING then
            if result.changed then
                trace.row_ticks = trace.row_ticks + 1
                trace.row_offsets[#trace.row_offsets + 1] = top_layer(window).visible_row_count
            else
                trace.setup_ticks = trace.setup_ticks + 1
            end
        elseif phase == Window.PRINTING then
            trace.content_item_ticks = trace.content_item_ticks + 1
        elseif phase == Window.HOLDING then
            trace.hold_ticks = trace.hold_ticks + 1
            trace.held_layer = top_layer(window)
        end
    end
    return trace
end

local function run_fanfare()
    -- The numbers below are the disassembly's, stated here once so a change to any of them has to
    -- change an assertion: windowData.$21 (bank02 $5cf4) is $00,$0a,$13,$07,$03,$10,$04, so the
    -- height $07 becomes eight rows at bank02 $6743 and byte 4 is three text rows; and
    -- wLevelUpFanfareDelay is loaded with $96 at bank02 $49f9 and decremented at bank02 $4a74.
    assert(Window.FANFARE_DIALOG == 0x21, "the fanfare dialog is not $21")
    assert(Window.FANFARE_OUTER_ROWS == 8, "windowData.$21 does not open eight frame rows")
    assert(Window.FANFARE_CONTENT_ITEMS == 3, "windowData.$21 does not draw three content items")
    assert(Window.FANFARE_HOLD_TICKS == 0x96, "wLevelUpFanfareDelay is not loaded with $96")

    local window = Window.new()
    assert(window:begin_status_chain(false).ok and window.phase == Window.OPENING
        and window:view().active_dialog == Window.FANFARE_DIALOG
        and top_layer(window).outer_rows == Window.FANFARE_OUTER_ROWS
        and top_layer(window).visible_row_count == 0,
        "the level-up route does not open the $21 fanfare window first")

    local trace = trace_fanfare(window)

    assert(trace.setup_ticks == 1,
        "$21 opened with " .. trace.setup_ticks .. " setup ticks, not the one drawWindowStart")
    assert(trace.row_ticks == Window.FANFARE_OUTER_ROWS,
        "$21 drew " .. trace.row_ticks .. " frame rows")
    for expected = 1, Window.FANFARE_OUTER_ROWS do
        assert(trace.row_offsets[expected] == expected,
            "row " .. expected .. " revealed " .. tostring(trace.row_offsets[expected]) .. " rows")
    end
    -- Three text rows, and the first of them shares the eighth frame row's tick: the guest's own
    -- trace has windowPrintMenuText and drawWindowTopOrBottom both running on tick 10, so only two
    -- of the three begin in PRINTING. The layer's printed-row counter is asserted below.
    assert(trace.content_item_ticks + 1 == Window.FANFARE_CONTENT_ITEMS,
        "$21 drew " .. (trace.content_item_ticks + 1) .. " content items")
    assert(trace.hold_ticks == Window.FANFARE_HOLD_TICKS,
        "$21 held for " .. trace.hold_ticks .. " ticks, not wLevelUpFanfareDelay's $96")
    assert(trace.close_steps == CLOSE_STEPS,
        "$21 closed in " .. trace.close_steps .. " steps, not one init plus one per row")
    -- openLevelUpStatusScreen (bank02 $4ee1) opens $12 once the close has finished.
    assert(window.phase == Window.OPENING and window:view().active_dialog == 0x12,
        "the $21 close did not hand the route to the $12 level-up status window")
    assert(not trace.completed, "the fanfare ended the level-up route instead of continuing it")

    -- The held window is the guest's $21 window: eight rows, three text rows, all three printed,
    -- and its own dialog rather than a $12 carry-over.
    local held = assert(trace.held_layer, "the $21 window was never on screen during its hold")
    assert(held.dialog == Window.FANFARE_DIALOG and held.outer_rows == Window.FANFARE_OUTER_ROWS
        and held.content_item_count == Window.FANFARE_CONTENT_ITEMS
        and held.visible_content_item_count == Window.FANFARE_CONTENT_ITEMS
        and held.first_visible_row == 0 and held.visible_row_count == Window.FANFARE_OUTER_ROWS,
        "the held $21 window does not carry its own row and item state")

    -- The fanfare opens once per level-up. startLevelUp is the only writer of $21, so the
    -- post-growth status refresh (preserve_layers) starts at $12 and never replays $21.
    local refresh = Window.new()
    assert(refresh:begin_status_chain(true).ok and refresh:view().active_dialog == 0x12,
        "the post-growth refresh replayed the fanfare window")
    return window
end

-- A count of layers, their dialogs and their row geometry. This is what the renderer sees, so it
-- is what the stale-$12 assertion is allowed to look at.
local function layer_shape(window)
    local shape = {}
    for index, layer in ipairs(window:view().layers) do
        shape[index] = string.format("$%02x/%d/%d/%d", layer.dialog, layer.first_visible_row,
            layer.visible_row_count, layer.outer_rows)
    end
    return table.concat(shape, ",")
end

local function run_preview_boundary()
    local tables = decoded_tables()
    local state = assert(LevelUp.new(assert(Progression.new(1, 16, 0)), tables))
    local stats = assert(PlayerStats.new())
    local vitals = assert(PlayerVitals.new(7, 19))
    local mana = assert(PlayerMana.new(1, 6))
    local refresh = function() return { ok = true } end
    local function press(mask)
        return state:handle(mask, stats.values, vitals, mana, nil, refresh)
    end
    local function drain()
        for _ = 1, 1024 do
            if not state.window_stage then return end
            assert(press(0).ok)
        end
        error("the level-up window did not complete within the source timing budget")
    end

    local function ready()
        local prompt = state:prompt()
        return prompt ~= nil and prompt.ready == true and state.window_stage == nil
    end

    -- Press on every tick the prompt reads the joypad, until the predicate holds. The dispatcher ladder
    -- costs real menu ticks (bank02's gameStateMenu runs one menu function per tick), so a press no
    -- longer advances the route on the call that carried it -- and a press sent before the prompt is
    -- ready is swallowed by the ladder, which is exactly what the immediacy this replaced looked like.
    local function pump(predicate, what)
        for _ = 1, 1024 do
            assert(press(ready() and Input.A or 0).ok, what .. ": a menu tick refused")
            if predicate() then return end
        end
        error("the level-up route never reached " .. what .. " within the source timing budget")
    end

    assert(press(0).started)
    drain()
    pump(function() return state.phase == LevelUp.GROWTH_MESSAGE and state.progression.level == 2 end,
        "the level increment")
    drain()
    pump(function() return state.phase == LevelUp.SELECT end, "the growth selection")
    drain()
    for _ = 1, 1024 do
        if state.cursor == 2 then break end
        assert(press(ready() and Input_DOWN or 0).ok, "the growth cursor: a menu tick refused")
    end
    assert(state.cursor == 2, "a DOWN press must move the growth cursor to the second row")
    pump(function() return state.phase == LevelUp.CONFIRM end, "the confirmation")
    assert(state.window_stage == "growth_preview")
    assert(state.window:view().active_dialog == 0x12)

    -- jp_02_4f19 ($4f19) draws the preview's first $12 row inside the dispatcher tick that opens it, so
    -- `preview_rows_drawn` starts at one and only the later rows are counted here. The guest prints four
    -- $12 rows (ticks 292-295), which is that opening row plus these three.
    for expected = 1, 3 do
        local stepped = press(0)
        assert(stepped.ok and state.window.preview_visible_content_items == expected,
            "the growth preview printed row " .. tostring(state.window.preview_visible_content_items)
            .. " on its tick, expected " .. expected)
    end
    assert(state.window:view().preview_rows_drawn == 4,
        "the guest prints four $12 rows in the growth preview, the window counted "
        .. tostring(state.window:view().preview_rows_drawn))
    local before = layer_shape(state.window)
    -- The last of those rows is also the handoff: the guest leaves the $12 preview rows and draws $1a
    -- on that same tick, so the window is already opening the totals window here.
    assert(state.window.phase == Window.OPENING and state.window.preview_setup_pending,
        "the preview did not hand off to $1a on its last row; phase is "
        .. tostring(state.window.phase))
    assert(state.window:view().active_dialog == 0x1A,
        "the preview handoff still names the $12 preview window")
    assert(layer_shape(state.window) == before,
        "the preview handoff synthesized a layer: " .. layer_shape(state.window))
    for _, layer in ipairs(state.window:view().layers) do
        -- windowData.$12 (bank02 $5c5e) has height $0b, so a real $12 layer has twelve rows. The
        -- stale layer carried the completed $18 transition's six.
        if layer.dialog == 0x12 then
            assert(layer.outer_rows == 12,
                "a $12 layer with " .. layer.outer_rows .. " rows is not the guest's $12 window")
        end
    end
    local settled = press(0)
    assert(settled.ok and state.window.phase == Window.OPENING and state.window.preview_totals_ready,
        "the handoff did not settle into the $1a totals")
    local finished = press(0)
    assert(finished.ok and state.window_stage == "confirmation"
        and state.window:view().active_dialog == 0x19 and state.window.preview_totals_ready,
        "the handoff did not hand the route to the $19 confirmation")
end

local function run_fanfare_music()
    local session = AudioSession.new({})
    local tables = decoded_tables()
    local state = assert(LevelUp.new(assert(Progression.new(1, 16, 0)), tables,
        function(request) return session:music_request(request) end))
    local stats = assert(PlayerStats.new())
    local vitals = assert(PlayerVitals.new(7, 19))
    local mana = assert(PlayerMana.new(1, 6))

    assert(LevelUp.FANFARE_MUSIC_REQUEST == 0x1C,
        "startLevelUp issues hCurrentMusic = $1c, not " .. LevelUp.FANFARE_MUSIC_REQUEST)
    assert(MusicProgram.REQUEST_FIRST_ID <= LevelUp.FANFARE_MUSIC_REQUEST
        and LevelUp.FANFARE_MUSIC_REQUEST <= MusicProgram.REQUEST_COUNT,
        "the fanfare request is outside the decoded music request range")

    local started = state:handle(0, stats.values, vitals, mana, nil, function() return { ok = true } end)
    assert(started.ok and started.started, "the level-up route did not start")
    assert(started.fanfare_music and started.fanfare_music.ok
        and started.fanfare_music.music_request == LevelUp.FANFARE_MUSIC_REQUEST,
        "the fanfare did not reach the audio session's set_music boundary")

    local log = session:dispatch_log()
    assert(#log == 1 and log[1].kind == AudioSession.MUSIC
        and log[1].id == LevelUp.FANFARE_MUSIC_REQUEST,
        "the audio session did not record exactly one set_music request for the fanfare")
    assert(session:state().music_requests == 1)
    assert(state:view(stats).window.active_dialog == Window.FANFARE_DIALOG,
        "the fanfare song was not requested by the $21 window's own route")
end

function Selftest.run()
    run_fanfare()
    run_preview_boundary()
    run_fanfare_music()
    return true
end

return Selftest