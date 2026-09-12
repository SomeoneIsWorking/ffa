local Window = {}
local WindowTransition = require("love.game.window_transition")
Window.__index = Window
Window.IDLE, Window.OPENING, Window.PRINTING, Window.OPEN, Window.CLOSING =
    "idle", "opening", "printing", "open", "closing"

Window.STATUS_DIALOGS = {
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
        preview_refresh = false, preview_setup_pending = false,
        preview_visible_content_items = 0, preview_totals_ready = false }, Window)
end

function Window:begin_status_chain(preserve_layers)
    if self.phase ~= Window.IDLE and self.phase ~= Window.OPEN then
        return failure("level-up status chain cannot start during another window transition")
    end
    if not preserve_layers then self.layers = {} end
    self.chain, self.chain_index, self.preview_refresh = {}, 0, false
    for index, record in ipairs(Window.STATUS_DIALOGS) do
        self.chain[index] = record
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
    return self.phase == Window.OPENING or self.phase == Window.PRINTING or self.phase == Window.CLOSING
end

function Window:tick()
    if self.phase ~= Window.OPENING and self.phase ~= Window.PRINTING and self.phase ~= Window.CLOSING then
        return failure("level-up window sequence has no active transition")
    end
    if self.preview_refresh and self.preview_setup_pending then
        self.preview_setup_pending, self.preview_totals_ready = false, true
        self.active_dialog = 0x1A
        return { ok = true, changed = false, completed = false }
    end
    if self.preview_refresh and self.active_dialog == 0x1A then
        self.phase, self.preview_refresh, self.active_dialog = Window.OPEN, false, -1
        return { ok = true, changed = false, completed = true }
    end
    if self.phase == Window.PRINTING then return self:_tick_content() end
    if self.phase == Window.CLOSING then return self:_tick_closing() end
    if self.active_dialog == 0x1A then return self:_finish_open_dialog(false) end
    local opened = self.transition:tick()
    if not opened.ok then return opened end
    if opened.opened then return self:_finish_open_dialog(true) end
    return { ok = true, changed = opened.changed, completed = false }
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
        self.preview_setup_pending, self.phase = true, Window.OPENING
        return { ok = true, changed = true, completed = false }
    else
        self.visible_content_items = self.visible_content_items + 1
        self:_set_visible_content_items(self.active_dialog, self.visible_content_items)
        if self.visible_content_items < self.content_items then
            return { ok = true, changed = true, completed = false }
        end
        if #self.chain > 0 then
            return self:_start_chain_record()
        end
        self.phase, self.active_dialog = Window.OPEN, -1
        return { ok = true, changed = true, completed = true }
    end
end

function Window:_tick_closing()
    local closing = self.transition:tick()
    if not closing.ok then return closing end
    if closing.closed then
        self:_remove_dialog(self.active_dialog)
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
