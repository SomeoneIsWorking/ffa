local Decoder = require("love.game.message_decoder")
local WindowTransition = require("love.game.window_transition")

local Controller = {}
Controller.__index = Controller
Controller.IDLE, Controller.OPENING, Controller.PRINTING, Controller.WAITING, Controller.CLOSING =
    "idle", "opening", "printing", "waiting", "closing"
Controller.TEXT_DELAY_TICKS, Controller.WINDOW_OUTER_ROWS = 5, 8

local function failure(message)
    return { ok = false, error = message }
end

local function controls_has(controls, wanted)
    for _, value in ipairs(controls) do if value == wanted then return true end end
    return false
end

function Controller.new()
    return setmetatable({ phase = Controller.IDLE, message = {}, pages = {}, waits = {}, page_index = 1,
        revealed = 0, text_timer = Controller.TEXT_DELAY_TICKS, player_source_y = -1,
        window = assert(WindowTransition.new(Controller.WINDOW_OUTER_ROWS)) }, Controller)
end

function Controller:begin(bytes, player_source_y, hero_name, heroine_name)
    if self.phase ~= Controller.IDLE then return failure("message controller already has an active dialog") end
    if type(player_source_y) ~= "number" or player_source_y ~= math.floor(player_source_y)
        or player_source_y < 0 or player_source_y > 0xFF then
        return failure("message player Y is outside the unsigned source-pixel range")
    end
    local decoded = Decoder.decode(bytes, hero_name, heroine_name)
    if not decoded.ok then return decoded end
    if not controls_has(decoded.controls, "open_dialog") or not controls_has(decoded.controls, "close_dialog") then
        return failure("message requires source open and close controls")
    end
    for index, count in ipairs(decoded.page_wait_counts) do
        if count ~= 1 then return failure("message page " .. index .. " requires exactly one wait-input") end
    end
    self.message, self.pages, self.waits = decoded, decoded.page_texts, decoded.page_wait_counts
    self.page_index, self.revealed, self.text_timer = 1, 0, Controller.TEXT_DELAY_TICKS
    self.player_source_y, self.phase = player_source_y, Controller.OPENING
    self.window:reset()
    local opened = self.window:begin_open()
    if not opened.ok then return opened end
    return { ok = true, started = true, blocks_gameplay = true, changed = true }
end

function Controller:tick(newly_pressed_buttons)
    if self.phase == Controller.IDLE then return { ok = true, blocks_gameplay = false, changed = false } end
    if type(newly_pressed_buttons) ~= "number" or newly_pressed_buttons < 0 then
        return failure("message newly-pressed button mask is invalid")
    end
    if self.phase == Controller.OPENING then
        local opened = self.window:tick()
        if not opened.ok then return opened end
        if opened.opened then self.phase = Controller.PRINTING end
        return self:_blocked(opened.changed)
    end
    if self.phase == Controller.CLOSING then
        local closed = self.window:tick()
        if not closed.ok then return closed end
        if closed.closed then
            local result = { ok = true, blocks_gameplay = true, changed = true, acknowledged = true }
            self:reset()
            return result
        end
        return self:_blocked(closed.changed)
    end
    local page = self.pages[self.page_index]
    if self.revealed < #page then
        self.text_timer = self.text_timer - 1
        if self.text_timer == 0 then self.revealed, self.text_timer = self.revealed + 1, Controller.TEXT_DELAY_TICKS end
        return self:_blocked(self.text_timer == Controller.TEXT_DELAY_TICKS)
    end
    self.phase = Controller.WAITING
    if newly_pressed_buttons == 0 then return self:_blocked(false) end
    self.page_index = self.page_index + 1
    if self.page_index <= #self.pages then
        self.revealed, self.text_timer, self.phase = 0, Controller.TEXT_DELAY_TICKS, Controller.PRINTING
        return self:_blocked(true)
    end
    self.phase = Controller.CLOSING
    local closing = self.window:begin_close()
    if not closing.ok then return closing end
    local setup = self.window:tick()
    if not setup.ok then return setup end
    return self:_blocked(true)
end

function Controller:view()
    local transition = self.window:view()
    local page = self.pages[self.page_index] or ""
    return { active = self.phase ~= Controller.IDLE, phase = self.phase, text = page:sub(1, self.revealed),
        page_index = self.page_index, page_count = #self.pages, awaiting_input = self.phase == Controller.WAITING,
        player_source_y = self.player_source_y, first_visible_row = transition.first_visible_row,
        visible_rows = transition.visible_row_count, message = self.message }
end

function Controller:reset()
    self.phase, self.message, self.pages, self.waits = Controller.IDLE, {}, {}, {}
    self.page_index, self.revealed, self.text_timer, self.player_source_y = 1, 0, Controller.TEXT_DELAY_TICKS, -1
    self.window:reset()
end

function Controller:is_active()
    return self.phase ~= Controller.IDLE
end

function Controller:_blocked(changed)
    return { ok = true, blocks_gameplay = true, changed = changed, phase = self.phase }
end

return Controller
