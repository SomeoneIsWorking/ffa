-- The dialog window scriptOpCodeMsg 00:333D drives. A message is a stream of text and window controls
-- (love/game/message_decoder.lua's steps), and the window is state across messages: `<10>` opens it,
-- `<11>` closes it, and a message without either prints into whatever the last one left. `<12>` waits for
-- every button to be released and then for a press (textCtrlCodeWaitInput 00:3502), `<1B>` clears the text,
-- and `<13>` (textCtrlCodeYesNo 00:351A) asks Yes / No; yesNoWindowFinish 00:3547 continues the message.
local Decoder = require("love.game.message_decoder")
local Input = require("love.input")
local WindowTransition = require("love.game.window_transition")

local Controller = {}
Controller.__index = Controller
Controller.IDLE, Controller.OPENING, Controller.PRINTING, Controller.WAITING, Controller.CLOSING =
    "idle", "opening", "printing", "waiting", "closing"
Controller.RELEASING, Controller.CHOOSING, Controller.FINISHED = "releasing", "choosing", "finished"
Controller.TEXT_DELAY_TICKS, Controller.WINDOW_OUTER_ROWS = 5, 8
-- yesNoTextLabels 00:3F0A; index 0 is Yes, and B answers with $FF, whose bit 0 reads as No.
Controller.CHOICE_LABELS = { "Yes", "No" }
Controller.YES, Controller.NO = 0, 1

local function failure(message)
    return { ok = false, error = message }
end

function Controller.new()
    return setmetatable({ phase = Controller.IDLE, message = {}, steps = {}, step_index = 1, text = "",
        pending = "", text_timer = Controller.TEXT_DELAY_TICKS, player_source_y = -1, choice = nil, held = 0, names = {},
        window = assert(WindowTransition.new(Controller.WINDOW_OUTER_ROWS)) }, Controller)
end

-- wBoyName and wGirlName, which the naming screen and a load set; nil reads as the decoder's own.
function Controller:set_names(hero, heroine)
    self.names = { hero = hero, heroine = heroine }
end

function Controller:begin(bytes, player_source_y, hero_name, heroine_name)
    if self.phase ~= Controller.IDLE then return failure("message controller already has an active dialog") end
    if type(player_source_y) ~= "number" or player_source_y ~= math.floor(player_source_y)
        or player_source_y < 0 or player_source_y > 0xFF then
        return failure("message player Y is outside the unsigned source-pixel range")
    end
    local decoded = Decoder.decode(bytes, hero_name or self.names.hero, heroine_name or self.names.heroine)
    if not decoded.ok then return decoded end
    self.message, self.steps, self.step_index = decoded, decoded.steps, 1
    self.player_source_y = player_source_y
    local started = self:_next_step()
    if not started.ok then return started end
    -- A message that only clears the window (`<1B>` alone, in the ending) is over at once; the next tick says so.
    if started.finished then self.phase = Controller.FINISHED end
    return { ok = true, started = true, blocks_gameplay = true, changed = true }
end

-- Starts steps until one has to wait for ticks; `finished` when the message has none left.
function Controller:_next_step()
    while true do
        local step = self.steps[self.step_index]
        if not step then
            self.phase = Controller.IDLE
            return { ok = true, finished = true }
        end
        self.step_index = self.step_index + 1
        if step.kind == "open" then
            if not self.window:is_open() then
                self.window:reset()
                local opened = self.window:begin_open()
                if not opened.ok then return opened end
                self.text, self.phase = "", Controller.OPENING
                return { ok = true }
            end
        elseif step.kind == "close" then
            if self.window:is_open() then
                local closing = self.window:begin_close()
                if not closing.ok then return closing end
                local setup = self.window:tick()
                if not setup.ok then return setup end
                self.phase = Controller.CLOSING
                return { ok = true }
            end
        elseif step.kind == "text" then
            self.pending, self.text_timer, self.phase = step.text, Controller.TEXT_DELAY_TICKS, Controller.PRINTING
            return { ok = true }
        elseif step.kind == "clear" then
            self.text = ""
        elseif step.kind == "wait" then
            self.phase = Controller.RELEASING
            return { ok = true }
        elseif step.kind == "yes_no" then
            self.choice, self.phase = Controller.YES, Controller.CHOOSING
            return { ok = true }
        else
            return failure("message step '" .. tostring(step.kind) .. "' has no controller phase")
        end
    end
end

-- The result of the tick that consumed a step: the message is acknowledged when no step is left.
function Controller:_advance(answer)
    local next_step = self:_next_step()
    if not next_step.ok then return next_step end
    return { ok = true, blocks_gameplay = true, changed = true, phase = self.phase,
        acknowledged = next_step.finished, answer = answer }
end

function Controller:tick(held_buttons)
    if self.phase == Controller.IDLE then return { ok = true, blocks_gameplay = false, changed = false } end
    if type(held_buttons) ~= "number" or held_buttons < 0 then
        return failure("message held-button mask is invalid")
    end
    if self.phase == Controller.FINISHED then return self:_advance() end
    local previous = self.held
    self.held = held_buttons
    if self.phase == Controller.OPENING then
        local opened = self.window:tick()
        if not opened.ok then return opened end
        if opened.opened then return self:_advance() end
        return self:_blocked(opened.changed)
    end
    if self.phase == Controller.CLOSING then
        local closed = self.window:tick()
        if not closed.ok then return closed end
        if closed.closed then
            self.text = ""
            return self:_advance()
        end
        return self:_blocked(closed.changed)
    end
    if self.phase == Controller.PRINTING then
        -- A held button prints the rest at once, unless $DC TextSpeedLockOn set wWindowFlags bit 1.
        if held_buttons ~= 0 and not self.speed_locked then
            self.text, self.pending = self.text .. self.pending, ""
            return self:_advance()
        end
        self.text_timer = self.text_timer - 1
        if self.text_timer > 0 then return self:_blocked(false) end
        self.text, self.pending = self.text .. self.pending:sub(1, 1), self.pending:sub(2)
        self.text_timer = Controller.TEXT_DELAY_TICKS
        if self.pending == "" then return self:_advance() end
        return self:_blocked(true)
    end
    if self.phase == Controller.RELEASING then
        if held_buttons ~= 0 then return self:_blocked(false) end
        self.phase = Controller.WAITING
    end
    if self.phase == Controller.WAITING then
        if held_buttons == 0 then return self:_blocked(false) end
        return self:_advance()
    end
    -- processWindowInput 02:6893: up and down stop at the ends, A answers the cursor, B answers No.
    local pressed = Input.edges(held_buttons, previous)
    if Input.pressed(pressed, Input.UP) then self.choice = Controller.YES end
    if Input.pressed(pressed, Input.DOWN) then self.choice = Controller.NO end
    if Input.pressed(pressed, Input.A) or Input.pressed(pressed, Input.B) then
        local answer = Input.pressed(pressed, Input.A) and self.choice or Controller.NO
        self.choice = nil
        return self:_advance(answer)
    end
    return self:_blocked(false)
end

function Controller:view()
    local transition = self.window:view()
    local printing = self.phase ~= Controller.IDLE
    return { active = printing or self.window:is_open(), phase = self.phase, text = self.text,
        awaiting_input = self.phase == Controller.WAITING or self.phase == Controller.RELEASING,
        choice = self.choice and { labels = Controller.CHOICE_LABELS, cursor = self.choice + 1 } or nil,
        player_source_y = self.player_source_y, first_visible_row = transition.first_visible_row,
        visible_rows = transition.visible_row_count, message = self.message }
end

function Controller:reset()
    self.phase, self.message, self.steps, self.step_index = Controller.IDLE, {}, {}, 1
    self.text, self.pending, self.text_timer, self.player_source_y = "", "", Controller.TEXT_DELAY_TICKS, -1
    self.choice, self.held, self.speed_locked = nil, 0, false
    self.window:reset()
end

function Controller:is_active()
    return self.phase ~= Controller.IDLE
end

function Controller:_blocked(changed)
    return { ok = true, blocks_gameplay = true, changed = changed, phase = self.phase }
end

return Controller
