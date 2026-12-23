-- The FFA menu dispatcher's per-frame ladder, in menu ticks.
--
-- gameStateMenu (bank02 $4860) runs exactly one menu function per tick: it masks bit 7 off
-- wMenuStateCurrentFunction at $4866, indexes gameStateMenuJumptable ($47c8) with the rest and calls
-- through callHL ($4874). A function publishes its successor into wMenuStateFunctionNew ($5877) or
-- wMenuStateCurrentFunction (setMenuStateCurrentFunction, $6c98), and jp_02_5922 ($5945/$5948) copies
-- the former into the latter at the end of the tick, so every hop on a ladder is exactly one tick.
--
-- One consequence of that shape is that a function which ends by falling into jp_02_5877 keeps
-- running past the publish: jp_02_5877 (`ld [wMenuStateFunctionNew], A / ld A,[wDialogType] /
-- call calulateAPDN`) falls through into call_02_5880 ($5880), which writes $17 into
-- wMenuStateCurrentFunction ($5890/$5892), and that falls through into call_02_5895 ($5895) -- the
-- dialog's contents, windowPrintMenuText's dispatcher. So a dialog whose frame finishes on a routine
-- that reaches jp_02_5877 prints its first text row on that same tick, and one whose frame finishes on
-- a routine that only calls setMenuStateCurrentFunction ($4988) and returns ($498b) spends the next
-- tick on function $2b before it prints. That is the whole of `shares_frame_tick` below, and it is why
-- the level-up ladder has per-dialog geometry at all.
--
-- This module owns those ladders, that geometry, and the walk itself. It owns no level-up rule.

local Latency = {}

-- windowData (bank02 $5baa onwards) is ten bytes per dialog, indexed by wDialogType: x, y, width,
-- height, text rows, ... drawWindowStart reads the height at $673b and `inc B`s it at $6743, so a
-- dialog's frame is (height + 1) lines. drawWindow ($6700) dispatches on wDrawWindowStep --
-- drawWindowStart ($670a), drawWindowTopOrBottom ($6783), windowDrawMiddle ($6798),
-- drawWindowBottom ($67b4) -- and the last line is drawn by windowDrawBottom, which falls straight into
-- windowDrawFinished ($67b7); that clears bit 7 at $67d5/$67d7 inside the last line's own tick, which
-- is what lets the caller see the frame finish on that tick. windowPrintMenuText ($5b68) prints the
-- dialog's byte-4 text rows one per menu tick until its `dec C` ($5b84) reaches zero and it hands
-- over through jp_02_5922 ($5b8b/$5945).
local function dialog(dialog_id, data, height, text_rows, frame_rows)
    return { dialog = dialog_id, data = data, height = height, text_rows = text_rows,
        frame_rows = frame_rows or (height + 1),
        -- Whether the dialog's first text row lands on the tick that drew its last frame row: true
        -- when the frame's finishing routine reaches jp_02_5877 ($5877) and falls through
        -- call_02_5880 ($5880) into call_02_5895 ($5895), false when it returns after
        -- `ld B,$2b / call setMenuStateCurrentFunction` ($4986/$4988/$498b) and the print runs on the
        -- $2b tick instead.
        shares_frame_tick = false, row_dialogs = nil }
end

-- The level-up status route, in order: $21 the fanfare window, $12 the level-up status screen, $13
-- its gold page, $14 its HP/MP page, $1a the preview totals and $15 the prompt the route ends on.
--
-- $1a is the window with no frame at all: drawWindowStart's `cp A,$1a / jr Z, windowDrawFinished`
-- ($6772/$6775) finishes it before its first line, so it draws nothing but its own drawWindowStart.
-- It still spends its byte-4 text rows, and none of the three print routines the guest watches draws
-- it, so the route stands on those ticks -- the guest's 214 and 215 after $1a on 213, and again its
-- 322 and 323 after $1a on 321.
Latency.STATUS_DIALOGS = {
    dialog(0x21, "02:5cf4", 0x07, 3),
    dialog(0x12, "02:5c5e", 0x0B, 4),
    dialog(0x13, "02:5c68", 0x02, 1),
    dialog(0x14, "02:5c72", 0x0D, 5),
    dialog(0x1A, "02:5cae", 0x09, 2, 0),
    dialog(0x15, "02:5c7c", 0x05, 1),
}

-- The three dialogs the route opens after the prompt: $17 the growth message, $18 the growth
-- selection (windowData.selectLevelupStats, 02:5c9a) and $19 the confirmation (02:5ca4).
--
-- The confirmation is the odd one. It is not drawn by a ladder of its own. call_02_4f97 ($4f97), the
-- function the route reaches for the confirmation round, tests `bit 6, [wWindowSecondaryFlags]`
-- ($4fae/$4fb0) and writes $19 (`ld A,$19 / ld [wDialogType], A`, $4fb4/$4fb6) on one tick and $18
-- (`ld A,$18 / ld [wDialogType], A`, $4fc0/$4fc2) on the next, each ending with `jp windowInitMain`
-- ($4fb9/$4fc5), whose `ld A,[wDialogType] / call drawWindow` ($4898/$489b) advances the one shared
-- wDrawWindowStep ladder. So the confirmation's frame and the selection's trailing lines are the same
-- ladder, drawn one line per menu tick, and the dialog the dispatcher names alternates.
--
-- The confirmation's own height ($05) asks for six lines and wDrawWindowStep is one ladder, so the
-- toggle has written $19 for the drawWindowStart and $18 for every other line: the guest's
-- $19,$18,$19,$18,$19,$18,$19 across ticks 259-265. That is the alternation below, and it is why the
-- selection draws three lines past the point where it stood when the confirmation opened.
Latency.CONFIRMATION_LINES = 6
Latency.SELECTION_DIALOGS = {
    dialog(0x17, "02:5c90", 0x05, 2),
    dialog(0x18, "02:5c9a", 0x05, 4),
    dialog(0x19, "02:5ca4", 0x05, 2),
}

-- The dialog the dispatcher names for each line of a window's frame, when it is not simply the
-- dialog itself. call_02_4f97 ($4f97) flips wWindowSecondaryFlags bit 6 with `set 6,[HL]` ($4fb2) and
-- `res 6,[HL]` ($4fbc) and writes the matching dialog, so its second and every later tick names $18
-- while the first named $19.
local function alternating(dialog_id, frame_rows)
    local row_dialogs = {}
    for row = 1, frame_rows do
        row_dialogs[row] = row % 2 == 1 and (dialog_id - 1) or dialog_id
    end
    return row_dialogs
end

local function select(dialog_id)
    for _, record in ipairs(Latency.SELECTION_DIALOGS) do
        if record.dialog == dialog_id then return record end
    end
    error("no selection dialog record for $" .. string.format("%02x", dialog_id))
end

local CONFIRMATION = select(0x19)
CONFIRMATION.frame_rows = Latency.CONFIRMATION_LINES
CONFIRMATION.row_dialogs = alternating(0x19, Latency.CONFIRMATION_LINES)

-- The dialogs whose first text row lands on the tick that drew their last frame row, and why. Every
-- one of them finishes its frame on a routine that reaches jp_02_5877, and every dialog that does not
-- share finishes on call_02_492b's `ld B,$2b / call setMenuStateCurrentFunction` tail ($4986/$4988):
-- $12 through windowInitExistingFrame's `cp A,$12 / jr Z, call_02_48f0` ($48c1/$48c3) and $13, $14
-- through call_02_492b itself. The guest's own ticks agree: $21 on 10, $15 on 222, $17 on 235, $18 on
-- 245 and $19 on 265 each carry two events, while $12, $13 and $14 carry their first text row on the
-- tick after their last row (184, 192, 208 against last rows 183, 191, 207).
local SHARING_FRAME_TICK = { [0x21] = true, [0x15] = true, [0x17] = true, [0x18] = true,
    [0x19] = true }

for _, records in ipairs({ Latency.STATUS_DIALOGS, Latency.SELECTION_DIALOGS }) do
    for _, record in ipairs(records) do
        record.shares_frame_tick = SHARING_FRAME_TICK[record.dialog] == true
    end
end

-- The growth preview's $12 row. It is not one of the status windows: the selection's press reaches
-- data_02_4c20 ($4c20), whose `ld A,[wDialogType] / cp A,$18 / jp Z, jp_02_4f19` ($4c3a/$4c3d/$4c3f)
-- sends the route to the preview, and jp_02_4f19 draws the first of its four rows in the same
-- dispatcher tick. So the preview's rows are counted from the tick that opens it.
Latency.PREVIEW_ROWS = 4
Latency.PREVIEW_FIRST_ROW_ON_OPEN_TICK = true

-- One menu function per ladder tick, and the effect it runs if any. The ladder's tick `index` is the
-- guest's `press tick + index`, so the press tick itself is index zero and runs no entry.
local function tick(routine, effect, draws_frame)
    return { routine = routine, effect = effect, draws_frame = draws_frame == true }
end



-- The ladder each prompt walks after the tick that carried its accepted press, one entry per menu
-- tick. The routine names and addresses are the guest's own, and each entry is the function that ran
-- on that guest tick.
Latency.LADDER = {
    -- Dialog $15, the level increment. Press on guest tick 225, increaseLevel on 228, $17's
    -- drawWindowStart on 229. call_02_4a79 ($4a79) hands the accepted press to call_02_4c0e ($4c0e),
    -- whose whole body is the press latch call_02_56c9 ($56c9); the latch's `.jr_02_56f5` entry
    -- ($56f5) spends a tick on `dec [wD860]` ($56fa) before it falls through, which is why $05 is two
    -- ticks long here. Only then does `ld B,$08` ($4c12) publish function $08, and call_02_4cf7
    -- ($4cf7) is that function, whose dialog test `cp A,$15 / jp Z, jp_02_503a` ($4d08/$4d0a)
    -- reaches `call increaseLevel` ($5041) and then `ld A,$2e / ld [wMenuStateCurrentFunction], A`
    -- ($5049/$504b). The tick after is call_02_504f ($504f), whose `call drawWindow` is the growth
    -- message's drawWindowStart.
    level_increment = {
        tick("$05 call_02_4c0e @02:4c0e (press latch call_02_56c9 @02:56c9)"),
        tick("$05 call_02_4c0e @02:4c0e"),
        tick("$08 call_02_4cf7 @02:4cf7 -> jp_02_503a @02:503a -> call increaseLevel @02:5041",
            "level_increment"),
        tick("$2e call_02_504f @02:504f -> call drawWindow @02:504f", "open_growth_message", true),
    },
    -- Dialog $17, the growth message handing over to the selection. Press on guest tick 238, $18's
    -- drawWindowStart on 239. windowWaitForAnyButton ($51d5) tests the joypad in
    -- `ld A,E / and A,D / ret Z` ($51d8/$51d9/$51da) and, when a button is down, writes the next
    -- dialog and then `ld A,$81 / ld [wMenuStateCurrentFunction], A` ($51eb/$51ef/$51f1). $81 is
    -- windowInitMain ($4889), whose `ld A,[wDialogType] / call drawWindow` ($4898/$489b) is the new
    -- window's own drawWindowStart on the next tick. One tick.
    growth_message = {
        tick("$01 windowInitMain @02:4889 -> call drawWindow @02:489b", "open_growth_selection", true),
    },
    -- Dialog $18, the selection handing over to the growth preview. Press on guest tick 251, the
    -- preview's first $12 text row on 253. call_02_4c0e ($4c0e) spends the first tick on the press
    -- latch call_02_56c9 ($56c9) and the second on
    -- `ld A,[wDialogType] / cp A,$18 / jp Z, jp_02_4f19` ($4c3a/$4c3d/$4c3f) from data_02_4c20
    -- ($4c20), and jp_02_4f19's four-row growth arithmetic draws its first $12 text row inside that
    -- tick. Two ticks.
    growth_preview = {
        tick("$05 call_02_4c0e @02:4c0e (press latch call_02_56c9 @02:56c9)"),
        tick("$05 call_02_4c0e @02:4c0e -> data_02_4c20 @02:4c20 -> jp_02_4f19 @02:4f19",
            "open_growth_preview"),
    },
    -- Dialog $19, the confirmation committing the growth. Press on guest tick 270, growth_commit on
    -- 278, post-growth status screen on 279. call_02_4c64 ($4c64) is the frame pass
    -- (`ld B,$1a / call call_02_67f9` $4c67/$4c69, `ld A,$07 / jp NZ, jp_02_5877` $4c74/$4c76) and
    -- re-arms the latch on the five ticks after the press the route spends waiting on it; then
    -- call_02_4cf7 ($4cf7) takes its `call NZ, call_02_56c9 / ret NZ` ($4cfc/$4cff) branch on the two
    -- ticks after that and commits the growth through `cp A,$19 / jp Z, jp_02_531c` ($4d0d/$4d0f).
    -- The tick after, windowInitMain ($4889) draws the status screen through call drawWindow ($489b).
    -- Nine ticks: six on $07, two on $08 and one on $01.
    growth_confirm = {
        tick("$07 call_02_4c64 @02:4c64 (ld B,$1a / call call_02_67f9 @02:4c69)"),
        tick("$07 call_02_4c64 @02:4c64"),
        tick("$07 call_02_4c64 @02:4c64"),
        tick("$07 call_02_4c64 @02:4c64"),
        tick("$07 call_02_4c64 @02:4c64"),
        tick("$07 call_02_4c64 @02:4c64"),
        tick("$08 call_02_4cf7 @02:4cf7 (press latch call_02_56c9 @02:56c9)"),
        tick("$08 call_02_4cf7 @02:4cf7 -> jp_02_531c @02:531c", "commit_growth"),
        tick("$01 windowInitMain @02:4889 -> call drawWindow @02:489b", "open_post_growth_status", true),
    },
    -- Dialog $15 again, ending the route. Press on guest tick 333, wMainGameState = 0 on 342.
    -- call_02_4a79 ($4a79) holds for the six ticks the route spends re-arming the prompt, then
    -- call_02_4c0e ($4c0e) runs twice -- once on the latch call_02_56c9 ($56c9) and once after it
    -- expires -- and publishes $08. call_02_4cf7 ($4cf7) then takes jp_02_503a's other branch:
    -- `bit 0, [wWindowSecondaryFlags]` ($503d) is set once the growth has been committed, so
    -- `jr NZ, call_02_5062` ($503f) runs instead of increaseLevel, and call_02_5062's
    -- `ld A,$00 / ld [wMenuStateCurrentFunction], A` ($5072/$5074) is the function $00 that
    -- setMenuStateCurrentFunction turns into wMainGameState = 0 at $6cb3/$6cb6. Nine ticks: six on
    -- $03, two on $05 and one on $08.
    route_end = {
        tick("$03 call_02_4a79 @02:4a79 (ld B,$19 / call call_02_67f9 @02:4a90)"),
        tick("$03 call_02_4a79 @02:4a79"),
        tick("$03 call_02_4a79 @02:4a79"),
        tick("$03 call_02_4a79 @02:4a79"),
        tick("$03 call_02_4a79 @02:4a79"),
        tick("$03 call_02_4a79 @02:4a79"),
        tick("$05 call_02_4c0e @02:4c0e (press latch call_02_56c9 @02:56c9)"),
        tick("$05 call_02_4c0e @02:4c0e"),
        tick("$08 call_02_4cf7 @02:4cf7 -> call_02_5062 @02:5062 -> wMainGameState = 0 @02:6cb6",
            "end_route"),
    },
}

-- The menu function each prompt waits on, as the guest's own readiness condition states it
-- (src/app/level_up_lifecycle_oracle_main.cpp, should_press): $15 with $03 and level 1, $17 with $26,
-- $18 with $03, $19 with $07, and $15 with $03 once wWindowSecondaryFlags bit 0 is set.
Latency.ARMED_FUNCTION = {
    level_increment = 0x03,
    growth_message = 0x26,
    growth_preview = 0x03,
    growth_confirm = 0x07,
    route_end = 0x03,
}

-- The guest's own input stage each prompt is, which is the order its route visits them.
Latency.PROMPT_STAGE = {
    level_increment = 0,
    growth_message = 1,
    growth_preview = 2,
    growth_confirm = 3,
    route_end = 4,
}

-- Ticks between the tick that leaves a prompt's window fully printed and the tick the dispatcher
-- first reaches the function the prompt waits on.
--
-- call_02_4a14 ($4a14), the routine a window's hand-off publishes as function $1b, spends one tick
-- per hop to that function: `ld B,$03 / ld A,B / call setMenuStateCurrentFunction`
-- ($4a5e/$4a60/$4a61) is the one tick $15 and $18 wait. The confirmation waits for that tick and one
-- more, because its window hands over to $03 first and call_02_4c53 ($4c53) -- the function
-- call_02_4a79 reaches for dialog $19 at `cp A,$19 / jp Z, call_02_4c53` ($4a88/$4a8a) -- publishes
-- $07 at $4c5d/$4c60. $17 waits for nothing, because windowWaitForAnyButton ($51d5, function $26) is
-- itself the function it waits on.
local ARM_TICKS = {
    level_increment = 1,
    growth_message = 0,
    growth_preview = 1,
    growth_confirm = 2,
    route_end = 1,
}

-- Ticks a prompt goes on reporting itself ready for once the press came, which is the length of the menu function it waits on: a
-- status-screen prompt sits on $03 (call_02_4a79, $4a79) until that function takes A, and the
-- confirmation sits on $07 (call_02_4c64, $4c64) until it does, which is why those two are the long
-- ones and the rest are the two ticks $03 needs before it hands over to the latch.
local READY_TICKS = {
    level_increment = 2,
    growth_message = 2,
    growth_preview = 2,
    growth_confirm = 8,
    route_end = 8,
}

-- One prompt's own state, and the walk of its ladder.
local Dispatch = {}
Dispatch.__index = Dispatch

function Latency.dispatch(prompt)
    local hops = Latency.LADDER[prompt]
    local arm, ready = ARM_TICKS[prompt], READY_TICKS[prompt]
    if not hops or arm == nil or ready == nil or Latency.PROMPT_STAGE[prompt] == nil then
        return nil, "unknown menu dispatcher prompt " .. tostring(prompt)
    end
    return setmetatable({ name = prompt, ladder = hops, arm_remaining = arm,
        ready_remaining = ready, ladder_tick = 0, accepted = false, done = false }, Dispatch)
end

-- Whether the dispatcher is on the function that waits on the button. No press can reach a prompt
-- before this, because the armed function is what reads the joypad -- and it stays true while the
-- ladder walks, because the guest's own readiness test is a read of wDialogType and
-- wMenuStateCurrentFunction and neither of them changes until the ladder's effect does. That is what
-- makes the guest press again on ticks 272, 274, 276 and 335, 337, 339.
function Dispatch:is_ready()
    return self.arm_remaining <= 0 and (not self.accepted or self.ready_remaining > 0) and not self.done
end

function Dispatch:is_accepted()
    return self.accepted
end

function Dispatch:stage()
    return Latency.PROMPT_STAGE[self.name]
end

-- One menu tick of the prompt. It reports the effect the route must run on this tick, whether that
-- entry also draws the window's frame, or nil.
function Dispatch:tick(pressed)
    if self.done then return nil, false end
    if self.arm_remaining > 0 then
        self.arm_remaining = self.arm_remaining - 1
        return nil, false
    end
    local took = false
    if not self.accepted and pressed and self:is_ready() then
        self.accepted, took, self.ladder_tick = true, true, 0
    end
    -- Every tick the dispatcher spends on the armed function from the press on is one it consumes, because that is how long the guest's own readiness test keeps reading
    -- true. That is what makes the guest press again on ticks 272, 274, 276 and 335, 337, 339 and
    -- what closes the window on tick 277 rather than one tick later.
    -- Without a press call_02_680e ($682a) and windowWaitForAnyButton ($51da) return and wait for as long as it takes.
    if self.accepted and self.ready_remaining > 0 then self.ready_remaining = self.ready_remaining - 1 end
    -- The press tick itself is the ladder's index zero: it runs the armed function's own press
    -- latch and publishes nothing, so index one is the tick after it.
    if not self.accepted or took then return nil, false end
    self.ladder_tick = self.ladder_tick + 1
    local entry = self.ladder[self.ladder_tick]
    if not entry then
        self.done = true
        return nil, false
    end
    if self.ladder_tick >= #self.ladder then self.done = true end
    return entry.effect, entry.draws_frame
end

function Dispatch:view()
    return { name = self.name, ready = self:is_ready(), accepted = self.accepted,
        arm_ticks_remaining = self.arm_remaining, ready_ticks_remaining = self.ready_remaining,
        ladder_tick = self.ladder_tick, ladder_ticks = #self.ladder, done = self.done,
        stage = self:stage() }
end

-- Ticks from the tick that leaves a prompt's window fully printed to the tick it reports itself ready.
function Latency.ticks_arm(prompt)
    local count = ARM_TICKS[prompt]
    if count == nil then return nil, "unknown menu dispatcher prompt " .. tostring(prompt) end
    return count
end

-- Ticks a prompt reports itself ready for.
function Latency.ticks_ready(prompt)
    local count = READY_TICKS[prompt]
    if count == nil then return nil, "unknown menu dispatcher prompt " .. tostring(prompt) end
    return count
end

-- Ticks from the tick that carried a prompt's accepted press to the tick that left the prompt. The
-- ladder's own length, because a ladder hop is a menu tick.
function Latency.effect_ticks(prompt)
    local hops = Latency.LADDER[prompt]
    if not hops then return nil, "unknown menu dispatcher prompt " .. tostring(prompt) end
    return #hops
end

-- The effects a prompt's ladder runs, in order, with the ladder tick each one lands on.
function Latency.effects(prompt)
    local hops = Latency.LADDER[prompt]
    if not hops then return nil, "unknown menu dispatcher prompt " .. tostring(prompt) end
    local effects = {}
    for index, entry in ipairs(hops) do
        if entry.effect then effects[#effects + 1] = { name = entry.effect, tick = index } end
    end
    return effects
end

local function indexed(records)
    local by_dialog = {}
    for _, record in ipairs(records) do by_dialog[record.dialog] = record end
    return by_dialog
end

local STATUS = indexed(Latency.STATUS_DIALOGS)
local SELECTION = indexed(Latency.SELECTION_DIALOGS)

local function record_or_error(dialog_id)
    local record = STATUS[dialog_id] or SELECTION[dialog_id]
    if not record then
        return nil, "dialog " .. tostring(dialog_id) .. " is not on the level-up route"
    end
    return record
end

-- The frame rows a dialog draws.
function Latency.frame_rows(dialog_id)
    local record, err = record_or_error(dialog_id)
    if not record then return nil, err end
    return record.frame_rows
end

-- The text rows a dialog prints.
function Latency.text_rows(dialog_id)
    local record, err = record_or_error(dialog_id)
    if not record then return nil, err end
    return record.text_rows
end

-- Whether a dialog's first text row lands on the tick that drew its last frame row.
function Latency.shares_frame_tick(dialog_id)
    local record, err = record_or_error(dialog_id)
    if not record then return nil, err end
    return record.shares_frame_tick
end

-- The dialog the dispatcher names for one of a dialog's frame rows, which is the dialog itself unless
-- call_02_4f97's toggle is drawing the line.
function Latency.row_dialog(dialog_id, row)
    local record, err = record_or_error(dialog_id)
    if not record then return nil, err end
    if row < 1 or row > record.frame_rows then
        return nil, "dialog " .. string.format("$%02x", dialog_id) .. " has no frame row " .. tostring(row)
    end
    if record.row_dialogs then return record.row_dialogs[row] end
    return record.dialog
end

-- The windowData record a dialog's geometry came from.
function Latency.dialog_record(dialog_id)
    return record_or_error(dialog_id)
end

return Latency