local Window = {}
local WindowTransition = require("love.game.window_transition")
Window.__index = Window
Window.IDLE, Window.OPENING, Window.PRINTING, Window.OPEN, Window.CLOSING, Window.HOLDING =
    "idle", "opening", "printing", "open", "closing", "holding"

-- Dialog $21 is the level-up fanfare window. startLevelUp (bank00 $3e6b) backs wMusic into
-- wCurrentMusicLevelUpBackup, issues hCurrentMusic = $1c and writes wDialogType = $21 -- the only
-- write of $21 anywhere in the guest -- before windowMenuStartSpecial opens it. The hold and the
-- close below are that routine's two halves: jp_02_49f7 (bank02 $49f7) arms wLevelUpFanfareDelay,
-- call_02_4a14 (bank02 $4a14) decrements it once per menu tick and, on the tick whose decrement
-- reaches zero, falls through instead of returning into openLevelUpStatusScreen (bank02 $4ee1),
-- which closes this window and then opens the $12 level-up status screen.
Window.FANFARE_DIALOG = 0x21
-- wLevelUpFanfareDelay is loaded with $96 at bank02 $49f7/$49f9 and decremented at bank02 $4a74,
-- so the fanfare window is held for exactly $96 menu ticks and the close starts on the last one.
Window.FANFARE_HOLD_TICKS = 0x96
-- windowData.$21 (bank02 $5cf4) is $00,$0a,$13,$07,$03,$10,$04. Byte 3 is the window height: $07,
-- which drawWindowStart's caller increments to $08 rows at bank02 $6743, so eight frame_row
-- events. Byte 4 is "amount of rows to draw with text": $03, so three content_item events. The
-- guest trace of startLevelUp agrees: 1 frame_setup, 8 frame_row, 3 content_item.
Window.FANFARE_OUTER_ROWS = 8
Window.FANFARE_CONTENT_ITEMS = 3

Window.STATUS_DIALOGS = {
    { dialog = Window.FANFARE_DIALOG, outer_rows = Window.FANFARE_OUTER_ROWS,
        content_items = Window.FANFARE_CONTENT_ITEMS },
    { dialog = 0x12, outer_rows = 12, content_items = 4 },
    { dialog = 0x13, outer_rows = 3, content_items = 1 },
    { dialog = 0x14, outer_rows = 14, content_items = 5 },
    { dialog = 0x1A, outer_rows = 0, content_items = 2 },
    { dialog = 0x15, outer_rows = 6, content_items = 1 },
}
Window.DIALOG_CONFIG = {
    [0x17] = { outer_rows = 6, content_items = 2 },
    [0x18] = { outer_rows = 6, content_items = 4 },
    [0x19] = { outer_rows = 6, content_items = 2 },
}

local function failure(message)
    return { ok = false, error = message }
end

local function copy_layer(layer)
    local result = {}
    for key, value in pairs(layer) do result[key] = value end
    return result
end

function Window.new()
    return setmetatable({ phase = Window.IDLE, layers = {}, chain = {}, chain_index = 0,
        active_dialog = -1, transition = nil, content_items = 0, visible_content_items = 0,
        preview_refresh = false, preview_setup_pending = false, fanfare_hold_remaining = 0,
        preview_visible_content_items = 0, preview_totals_ready = false }, Window)
end

function Window:begin_status_chain(preserve_layers)
    if self.phase ~= Window.IDLE and self.phase ~= Window.OPEN then
        return failure("level-up status chain cannot start during another window transition")
    end
    if not preserve_layers then self.layers = {} end
    self.chain, self.chain_index, self.preview_refresh = {}, 0, false
    for _, record in ipairs(Window.STATUS_DIALOGS) do
        -- startLevelUp is the guest's only writer of wDialogType = $21, so the fanfare opens on
        -- the route's first pass only. preserve_layers is the post-growth status refresh, which
        -- the guest reaches with $12 already open and never passes through $21 again.
        local skip = preserve_layers and record.dialog == Window.FANFARE_DIALOG
        if not skip then self.chain[#self.chain + 1] = record end
    end
    return self:_start_chain_record()
end

function Window:begin_growth_message()
    return self:_begin_single(0x17)
end

function Window:begin_growth_selection()
    return self:_begin_single(0x18)
end

function Window:begin_confirmation()
    return self:_begin_single(0x19)
end

function Window:begin_growth_preview_refresh()
    if self.phase ~= Window.OPEN or not self:_contains_dialog(0x18) then
        return failure("growth preview can refresh only while dialog $18 is open")
    end
    self.chain, self.chain_index, self.preview_refresh = {}, 0, true
    self.preview_setup_pending, self.preview_visible_content_items, self.preview_totals_ready =
        false, 0, false
    self.active_dialog, self.content_items, self.visible_content_items = 0x12, 4, 0
    self.phase = Window.PRINTING
    return { ok = true, changed = false, completed = false }
end

function Window:begin_confirmation_close()
    if self.phase ~= Window.OPEN or not self:_contains_dialog(0x19) then
        return failure("level-up confirmation can close only while dialog $19 is open")
    end
    self.active_dialog = 0x19
    if not self.transition or not self.transition:is_open() then
        return failure("level-up confirmation transition lost its open source state")
    end
    local closing = self.transition:begin_close()
    if not closing.ok then return closing end
    self.phase = Window.CLOSING
    return { ok = true, changed = false, completed = false }
end

function Window:is_transitioning()
    return self.phase == Window.OPENING or self.phase == Window.PRINTING
        or self.phase == Window.HOLDING or self.phase == Window.CLOSING
end

function Window:tick()
    if self.phase ~= Window.OPENING and self.phase ~= Window.PRINTING and self.phase ~= Window.HOLDING
        and self.phase ~= Window.CLOSING then
        return failure("level-up window sequence has no active transition")
    end
    if self.preview_refresh and self.preview_setup_pending then
        self.preview_setup_pending = false
        return { ok = true, changed = false, completed = false }
    end
    if self.preview_refresh and self.active_dialog == 0x1A then
        self.phase, self.preview_refresh, self.active_dialog = Window.OPEN, false, -1
        return { ok = true, changed = false, completed = true }
    end
    if self.phase == Window.HOLDING then return self:_tick_fanfare_hold() end
    if self.phase == Window.PRINTING then return self:_tick_content() end
    if self.phase == Window.CLOSING then return self:_tick_closing() end
    if self.active_dialog == 0x1A then return self:_finish_open_dialog(false) end
    local opened = self.transition:tick()
    if not opened.ok then return opened end
    if not opened.opened then return { ok = true, changed = opened.changed, completed = false } end
    local finished = self:_finish_open_dialog(true)
    if not finished.ok then return finished end
    -- Boundary: $21 prints its first text row on the tick its eighth frame row lands, so the two
    -- share a menu tick and the hold starts one tick earlier. The guest's own trace is the evidence:
    -- drawWindowTopOrBottom draws $21's last row and windowPrintMenuText draws its first of three
    -- text rows on tick 10, and wLevelUpFanfareDelay then counts down from tick 13, which puts
    -- windowCloseAndRestoreHidden on ticks 162-170 and $12's drawWindowStart on tick 171. One tick
    -- later the close is 163-171 and every window after $21 is a tick late. The status pages $12,
    -- $13 and $14 print their first text row on the tick after their last row and are not changed
    -- here.
    if self.active_dialog == Window.FANFARE_DIALOG then return self:_tick_content() end
    return finished
end

function Window:view()
    local visible_layers = {}
    for index, layer in ipairs(self.layers) do visible_layers[index] = copy_layer(layer) end
    if self.phase == Window.OPENING and self.active_dialog ~= 0x1A then
        local transition = self.transition:view()
        visible_layers[#visible_layers + 1] = {
            dialog = self.active_dialog, first_visible_row = transition.first_visible_row,
            visible_row_count = transition.visible_row_count, outer_rows = transition.outer_rows,
            visible_content_item_count = 0, content_item_count = self.content_items,
        }
    elseif self.phase == Window.CLOSING then
        local transition = self.transition:view()
        for index = #visible_layers, 1, -1 do
            if visible_layers[index].dialog == self.active_dialog then table.remove(visible_layers, index) end
        end
        visible_layers[#visible_layers + 1] = {
            dialog = self.active_dialog, first_visible_row = transition.first_visible_row,
            visible_row_count = transition.visible_row_count, outer_rows = transition.outer_rows,
            visible_content_item_count = self.content_items, content_item_count = self.content_items,
        }
    end
    return { phase = self.phase, active_dialog = self.active_dialog, layers = visible_layers,
        preview_refresh = self.preview_refresh,
        preview_content_item_count = self.preview_visible_content_items,
        preview_totals_ready = self.preview_totals_ready }
end

function Window:reset()
    self.phase, self.layers, self.chain, self.chain_index, self.active_dialog =
        Window.IDLE, {}, {}, 0, -1
    self.transition = nil
    self.content_items, self.visible_content_items = 0, 0
    self.preview_refresh, self.preview_setup_pending = false, false
    self.fanfare_hold_remaining = 0
    self.preview_visible_content_items, self.preview_totals_ready = 0, false
end

function Window:_begin_single(dialog)
    if self.phase ~= Window.OPEN then
        return failure("level-up window can open only after the previous transition completes")
    end
    local config = Window.DIALOG_CONFIG[dialog]
    if not config then return failure("level-up window dialog is not part of the source sequence") end
    self.chain, self.chain_index, self.preview_refresh = {}, 0, false
    return self:_start_dialog(dialog, config.outer_rows, config.content_items)
end

function Window:_start_chain_record()
    if self.chain_index >= #self.chain then
        self:_prune_to_status_layers()
        self.phase, self.active_dialog = Window.OPEN, -1
        return { ok = true, changed = false, completed = true }
    end
    self.chain_index = self.chain_index + 1
    local record = self.chain[self.chain_index]
    return self:_start_dialog(record.dialog, record.outer_rows, record.content_items)
end

function Window:_start_dialog(dialog, outer_rows, content_items)
    self.active_dialog, self.content_items = dialog, content_items
    self.visible_content_items = 0
    self.transition = nil
    if outer_rows > 0 then
        self.transition = assert(WindowTransition.new(outer_rows))
        local opening = self.transition:begin_open()
        if not opening.ok then return opening end
    end
    self.phase = Window.OPENING
    return { ok = true, changed = false, completed = false }
end

function Window:_finish_open_dialog(frame_changed)
    self:_remove_dialog(self.active_dialog)
    self.layers[#self.layers + 1] = {
        dialog = self.active_dialog, first_visible_row = 0,
        visible_row_count = self.transition and self.transition.visible_row_count or 0,
        outer_rows = self.transition and self.transition.outer_rows or 0,
        visible_content_item_count = 0, content_item_count = self.content_items,
    }
    self.phase = Window.PRINTING
    if self.active_dialog == 0x17 or self.active_dialog == 0x18 or self.active_dialog == 0x19 then
        self.visible_content_items = 1
        self:_set_visible_content_items(self.active_dialog, 1)
    end
    return { ok = true, changed = frame_changed, completed = false }
end

function Window:_tick_content()
    if self.preview_refresh then
        self.preview_visible_content_items = self.preview_visible_content_items + 1
        if self.preview_visible_content_items < 4 then
            return { ok = true, changed = true, completed = false }
        end
        -- Boundary: the preview row state ends here and the guest draws $1a. active_dialog has to
        -- already name $1a on this tick, because Window:view() synthesizes a layer for whatever
        -- active_dialog is while phase is OPENING. With $12 still active it appended a $12 layer
        -- carrying the completed $18 transition's 6/6 rows and a 4-item content count, which is a
        -- state the guest never draws. $1a has no row transition, so no layer is synthesized.
        self.preview_setup_pending, self.preview_totals_ready = true, true
        self.active_dialog, self.phase = 0x1A, Window.OPENING
        return { ok = true, changed = true, completed = false }
    else
        self.visible_content_items = self.visible_content_items + 1
        self:_set_visible_content_items(self.active_dialog, self.visible_content_items)
        if self.visible_content_items < self.content_items then
            return { ok = true, changed = true, completed = false }
        end
        if self.active_dialog == Window.FANFARE_DIALOG then return self:_begin_fanfare_hold() end
        if #self.chain > 0 then
            return self:_start_chain_record()
        end
        self.phase, self.active_dialog = Window.OPEN, -1
        return { ok = true, changed = true, completed = true }
    end
end

-- The $21 window's content is printed and then left on screen unchanged while wLevelUpFanfareDelay
-- counts down. Nothing about the window changes during the hold, so no tick reports a change; the
-- guest's only per-tick effect over these $96 ticks is the decrement at bank02 $4a74.
function Window:_begin_fanfare_hold()
    self.fanfare_hold_remaining = Window.FANFARE_HOLD_TICKS
    self.phase = Window.HOLDING
    return { ok = true, changed = false, completed = false }
end

function Window:_tick_fanfare_hold()
    self.fanfare_hold_remaining = self.fanfare_hold_remaining - 1
    if self.fanfare_hold_remaining > 0 then
        return { ok = true, changed = false, completed = false }
    end
    -- call_02_4a14's `dec [HL] / ret NZ` means the tick that reaches zero does not return: it runs
    -- openLevelUpStatusScreen, whose windowCloseAndRestoreHidden is its first statement. So the
    -- last hold tick is also the close's setup step, and the close runs one setup step plus one
    -- step per row -- nine windowCloseAndRestoreHidden executions for $21's eight rows, the same
    -- count the guest trace records at ticks 162-170.
    local closing = self.transition:begin_close()
    if not closing.ok then return closing end
    self.phase = Window.CLOSING
    return self:_tick_closing()
end

function Window:_tick_closing()
    local closing = self.transition:tick()
    if not closing.ok then return closing end
    if closing.closed then
        self:_remove_dialog(self.active_dialog)
        -- openLevelUpStatusScreen (bank02 $4ee1) opens $12 after windowCloseAndRestoreHidden has
        -- finished, so the fanfare's close hands the route to the next record instead of ending
        -- the sequence. Only $21 has a chain behind it; every other close ends the window.
        if self.active_dialog == Window.FANFARE_DIALOG then return self:_start_chain_record() end
        self.phase, self.active_dialog = Window.OPEN, -1
        return { ok = true, changed = closing.changed, completed = true }
    end
    return { ok = true, changed = closing.changed, completed = false }
end

function Window:_outer_rows(dialog)
    local config = Window.DIALOG_CONFIG[dialog]
    if config then return config.outer_rows end
    for _, record in ipairs(Window.STATUS_DIALOGS) do
        if record.dialog == dialog then return record.outer_rows end
    end
    return -1
end

function Window:_contains_dialog(dialog)
    for _, layer in ipairs(self.layers) do
        if layer.dialog == dialog then return true end
    end
    return false
end

function Window:_remove_dialog(dialog)
    for index = #self.layers, 1, -1 do
        if self.layers[index].dialog == dialog then table.remove(self.layers, index); return end
    end
end

function Window:_set_visible_content_items(dialog, count)
    for index = #self.layers, 1, -1 do
        if self.layers[index].dialog == dialog then
            self.layers[index].visible_content_item_count = count
            return
        end
    end
end

function Window:_prune_to_status_layers()
    for index = #self.layers, 1, -1 do
        local dialog = self.layers[index].dialog
        if Window.DIALOG_CONFIG[dialog] then table.remove(self.layers, index) end
    end
end

return Window
