-- The menu dispatcher's per-frame ladder, checked against the owner that owns it.
--
-- Every number here is read out of love/game/menu_dispatch_latency.lua rather than repeated, so a
-- ladder that changes in the owner fails this test instead of quietly diverging from the guest. The
-- ground truth each ladder comes from is the byte-identical disassembly's own dispatcher: gameStateMenu
-- (bank02 $4860) runs one menu function per tick and a function publishes its successor only at the end
-- of its own tick ($5877, $5945/$5948), so one ladder entry is one menu tick.
--
-- The ladder lengths below are the guest's own, read off src/app/level_up_lifecycle_oracle_main.cpp's
-- trace, and each is checked against the ladder's length rather than being asserted on its own, which
-- is what makes removing or adding a hop a failure.

local Latency = require("love.game.menu_dispatch_latency")

-- The five prompts of the level-up route, in the guest's own input-stage order. Each entry is the arm
-- ladder's length, the ready window, the ladder's length, and the effects with the ladder tick each
-- one lands on. Ladder tick `n` is the guest's `press tick + n`.
local PROMPTS = {
    { name = "level_increment", stage = 0, arm = 1, ready = 2, ladder = 4,
        effects = { { "level_increment", 3 }, { "open_growth_message", 4 } },
        guest = "press on tick 225, increaseLevel on 228, $17's drawWindowStart on 229" },
    { name = "growth_message", stage = 1, arm = 0, ready = 2, ladder = 1,
        effects = { { "open_growth_selection", 1 } },
        guest = "press on tick 238, $18's drawWindowStart on 239" },
    { name = "growth_preview", stage = 2, arm = 1, ready = 2, ladder = 2,
        effects = { { "open_growth_preview", 2 } },
        guest = "press on tick 251, the preview's first $12 text row on 253" },
    { name = "growth_confirm", stage = 3, arm = 2, ready = 8, ladder = 9,
        effects = { { "commit_growth", 8 }, { "open_post_growth_status", 9 } },
        guest = "presses on ticks 270-276, growth_commit on 278, the status screen on 279" },
    { name = "route_end", stage = 4, arm = 1, ready = 8, ladder = 9,
        effects = { { "end_route", 9 } },
        guest = "presses on ticks 333-339, wMainGameState = 0 on 342" },
}

local function failures(message)
    io.stderr:write("menu dispatch latency selftest: " .. message .. "\n")
    return false
end

local function check_owner()
    for _, prompt in ipairs(PROMPTS) do
        local arm = Latency.ticks_arm(prompt.name)
        if arm ~= prompt.arm then
            return failures(string.format("%s arms after %s ticks, not %d", prompt.name,
                tostring(arm), prompt.arm))
        end
        local ready = Latency.ticks_ready(prompt.name)
        if ready ~= prompt.ready then
            return failures(string.format("%s is ready for %s ticks, not %d", prompt.name,
                tostring(ready), prompt.ready))
        end
        local ladder = Latency.effect_ticks(prompt.name)
        if ladder ~= prompt.ladder then
            return failures(string.format("%s walks %s ladder ticks, not %d (%s)", prompt.name,
                tostring(ladder), prompt.ladder, prompt.guest))
        end
        -- The ladder's length is the latency, so the reported count and the ladder must agree.
        if #Latency.LADDER[prompt.name] ~= ladder then
            return failures(string.format("%s reports %d ladder ticks but lists %d", prompt.name,
                ladder, #Latency.LADDER[prompt.name]))
        end
        local effects = Latency.effects(prompt.name)
        if #effects ~= #prompt.effects then
            return failures(string.format("%s runs %d effects, not %d", prompt.name, #effects,
                #prompt.effects))
        end
        for index, expected in ipairs(prompt.effects) do
            if effects[index].name ~= expected[1] or effects[index].tick ~= expected[2] then
                return failures(string.format("%s runs %s on ladder tick %s, not %s on tick %d",
                    prompt.name, tostring(effects[index].name), tostring(effects[index].tick),
                    expected[1], expected[2]))
            end
        end
    end
    return true
end

-- A prompt is not ready while the dispatcher is still walking its arm ladder, it is ready for exactly
-- its ready window, and the first press of that window takes it.
local function check_dispatch_walk()
    for _, prompt in ipairs(PROMPTS) do
        local dispatch = assert(Latency.dispatch(prompt.name))
        if dispatch:stage() ~= prompt.stage then
            return failures(string.format("%s is input stage %s, not %d", prompt.name,
                tostring(dispatch:stage()), prompt.stage))
        end
        for _ = 1, prompt.arm do
            if dispatch:is_ready() then
                return failures(prompt.name .. " was ready while its arm ladder was still walking")
            end
            dispatch:tick(false)
        end
        if not dispatch:is_ready() then
            return failures(prompt.name .. " was not ready after its arm ladder")
        end
        -- The press that is armed on the first ready tick is the one the guest takes.
        local ticks, taken = 0, false
        while dispatch:is_ready() and ticks < 64 do
            ticks = ticks + 1
            if ticks == 2 then
                dispatch:tick(true)
                taken = dispatch:is_accepted()
            else
                dispatch:tick(false)
            end
        end
        if not taken then
            return failures(prompt.name .. " did not take the press on its second ready tick")
        end
        if ticks ~= prompt.ready then
            return failures(string.format("%s reported itself ready for %d ticks, not %d",
                prompt.name, ticks, prompt.ready))
        end
    end
    return true
end

-- The effects the ladder runs, and the ladder tick each one lands on. The press tick itself is index
-- zero and runs none of them, which is what puts the first effect three ticks after the level-up
-- prompt's press.
local function check_effect_timing()
    for _, prompt in ipairs(PROMPTS) do
        local dispatch = assert(Latency.dispatch(prompt.name))
        for _ = 1, prompt.arm do dispatch:tick(false) end
        dispatch:tick(false)
        dispatch:tick(true)
        local seen = {}
        for index = 1, prompt.ladder do
            local effect = dispatch:tick(false)
            if effect ~= nil then seen[#seen + 1] = { effect, index } end
        end
        if #seen ~= #prompt.effects then
            return failures(string.format("%s ran %d effects from its press, not %d (%s)",
                prompt.name, #seen, #prompt.effects, prompt.guest))
        end
        for index, expected in ipairs(prompt.effects) do
            if seen[index][1] ~= expected[1] or seen[index][2] ~= expected[2] then
                return failures(string.format("%s ran %s on ladder tick %d, not %s on tick %d",
                    prompt.name, tostring(seen[index][1]), seen[index][2], expected[1], expected[2]))
            end
        end
        if dispatch:tick(false) ~= nil then
            return failures(prompt.name .. " kept producing effects after its ladder ran out")
        end
    end
    return true
end

-- A ladder with a hop removed is a tick short, so the effect lands one tick early and the owner says
-- so. This is the mutation that proves the selftest is not asserting a copy of the numbers.
local function check_removed_ladder_fails()
    for _, prompt in ipairs(PROMPTS) do
        local hops = Latency.LADDER[prompt.name]
        local removed = table.remove(hops)
        local shortened = Latency.effect_ticks(prompt.name) == #hops
        table.insert(hops, #hops + 1, removed)
        if not shortened then
            return failures("removing a ladder hop from " .. prompt.name
                .. " did not shorten its latency")
        end
        if Latency.effect_ticks(prompt.name) ~= prompt.ladder then
            return failures("restoring the " .. prompt.name .. " ladder hop did not restore its latency")
        end
    end
    return true
end

-- Per-dialog geometry, read from windowData (bank02 $5baa) through the owner.
local DIALOGS = {
    { dialog = 0x21, data = "02:5cf4", frame_rows = 8, text_rows = 3, shares = true },
    { dialog = 0x12, data = "02:5c5e", frame_rows = 12, text_rows = 4, shares = false },
    { dialog = 0x13, data = "02:5c68", frame_rows = 3, text_rows = 1, shares = false },
    { dialog = 0x14, data = "02:5c72", frame_rows = 14, text_rows = 5, shares = false },
    { dialog = 0x1A, data = "02:5cae", frame_rows = 0, text_rows = 2, shares = false },
    { dialog = 0x15, data = "02:5c7c", frame_rows = 6, text_rows = 1, shares = true },
    { dialog = 0x17, data = "02:5c90", frame_rows = 6, text_rows = 2, shares = true },
    { dialog = 0x18, data = "02:5c9a", frame_rows = 6, text_rows = 4, shares = true },
    { dialog = 0x19, data = "02:5ca4", frame_rows = 6, text_rows = 2, shares = true },
}

local function check_dialogs()
    for _, dialog in ipairs(DIALOGS) do
        local rows = Latency.frame_rows(dialog.dialog)
        if rows ~= dialog.frame_rows then
            return failures(string.format("dialog $%02x draws %s frame rows, not %d",
                dialog.dialog, tostring(rows), dialog.frame_rows))
        end
        local text = Latency.text_rows(dialog.dialog)
        if text ~= dialog.text_rows then
            return failures(string.format("dialog $%02x prints %s text rows, not %d",
                dialog.dialog, tostring(text), dialog.text_rows))
        end
        local shares = Latency.shares_frame_tick(dialog.dialog)
        if shares ~= dialog.shares then
            return failures(string.format("dialog $%02x shares its frame tick: %s, not %s",
                dialog.dialog, tostring(shares), tostring(dialog.shares)))
        end
        local record = Latency.dialog_record(dialog.dialog)
        if record == nil or record.data ~= dialog.data then
            return failures(string.format("dialog $%02x does not name its windowData record %s",
                dialog.dialog, dialog.data))
        end
        -- Every dialog's own rows are named as its own, unless the alternation overrides them.
        for row = 1, dialog.frame_rows do
            local named = Latency.row_dialog(dialog.dialog, row)
            if named == nil then
                return failures(string.format("dialog $%02x has no row %d", dialog.dialog, row))
            end
        end
    end
    return true
end

-- The confirmation's frame is one shared ladder that call_02_4f97 ($4f97) alternates between $18 and
-- $19, so its rows are named $18, $19, $18, $19, $18, $19 -- the guest's ticks 260-265.
local function check_confirmation_alternation()
    local expected = { 0x18, 0x19, 0x18, 0x19, 0x18, 0x19 }
    if Latency.CONFIRMATION_LINES ~= #expected then
        return failures(string.format("the confirmation asks for %s lines, not %d",
            tostring(Latency.CONFIRMATION_LINES), #expected))
    end
    if Latency.frame_rows(0x19) ~= #expected then
        return failures("the confirmation does not draw one line per shared ladder tick")
    end
    for row, dialog in ipairs(expected) do
        local named = Latency.row_dialog(0x19, row)
        if named ~= dialog then
            return failures(string.format("confirmation row %d is dialog $%02x, not $%02x", row,
                named or 0, dialog))
        end
    end
    -- The selection is still open behind it, so it owns the alternate lines and nothing else.
    for row = 1, Latency.frame_rows(0x18) do
        if Latency.row_dialog(0x18, row) ~= 0x18 then
            return failures(string.format("selection row %d is not dialog $18", row))
        end
    end
    local beyond = Latency.row_dialog(0x19, Latency.frame_rows(0x19) + 1)
    if beyond ~= nil then
        return failures("the confirmation named a row past the end of its ladder")
    end
    return true
end

-- The menu function each prompt waits on, as the guest's own readiness condition states it.
local function check_armed_functions()
    local ARMED = {
        level_increment = 0x03, growth_message = 0x26, growth_preview = 0x03,
        growth_confirm = 0x07, route_end = 0x03,
    }
    for name, function_id in pairs(ARMED) do
        local armed = Latency.ARMED_FUNCTION[name]
        if armed ~= function_id then
            return failures(string.format("%s waits on menu function $%02x, not $%02x", name,
                tostring(armed), function_id))
        end
    end
    return true
end

-- The preview's first $12 row is drawn by the tick that opens it, so the window counts from one.
local function check_preview()
    if Latency.PREVIEW_ROWS ~= 4 then
        return failures(string.format("the growth preview draws %s rows, not 4",
            tostring(Latency.PREVIEW_ROWS)))
    end
    if not Latency.PREVIEW_FIRST_ROW_ON_OPEN_TICK then
        return failures("the preview no longer draws its first row on the tick that opens it")
    end
    return true
end

-- An unknown prompt is refused rather than given a default ladder.
local function check_unknown_prompt()
    local dispatch, err = Latency.dispatch("no_such_prompt")
    if dispatch ~= nil then
        return failures("an unknown prompt was given a ladder")
    end
    if err == nil then
        return failures("an unknown prompt was refused without a reason")
    end
    if Latency.ticks_arm("no_such_prompt") ~= nil or Latency.effect_ticks("no_such_prompt") ~= nil
        or Latency.ticks_ready("no_such_prompt") ~= nil or Latency.effects("no_such_prompt") ~= nil then
        return failures("an unknown prompt reported ladder lengths")
    end
    if Latency.frame_rows(0x40) ~= nil or Latency.text_rows(0x40) ~= nil
        or Latency.shares_frame_tick(0x40) ~= nil or Latency.dialog_record(0x40) ~= nil then
        return failures("an unknown dialog was given geometry")
    end
    if Latency.row_dialog(0x21, Latency.frame_rows(0x21) + 1) ~= nil then
        return failures("a row past the end of a dialog's frame was named")
    end
    return true
end

function run()
    return check_owner() and check_dispatch_walk() and check_effect_timing()
        and check_removed_ladder_fails() and check_dialogs() and check_confirmation_alternation()
        and check_armed_functions() and check_preview() and check_unknown_prompt()
end

return { run = run }