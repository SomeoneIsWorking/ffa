local PlayerStatus = require("love.game.player_status")

local Infliction = {}
Infliction.__index = Infliction
Infliction.IDLE = "idle"
Infliction.OPENING = "opening"
Infliction.SCANNING = "scanning"
Infliction.WAITING = "waiting"
Infliction.CLOSING = "closing"
Infliction.WINDOW_OUTER_ROWS = 4
Infliction.STATUS_LABELS = { [0] = "Pois", [1] = "Dark", [2] = "Ston", [3] = "Moog" }

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

function Infliction.new()
    return setmetatable({ phase = Infliction.IDLE, current_label = "", pending_mask = 0,
        original_mask = 0, scan_bit = -1, previous_held_buttons = 0,
        window_visible_rows = 0, window_first_row = 0, window_setup_pending = false }, Infliction)
end

function Infliction:begin(status_mask, held_buttons)
    if self.phase ~= Infliction.IDLE then
        return failure("status-infliction window is already active")
    end
    if not is_byte(status_mask) or status_mask > PlayerStatus.CLEARABLE_MASK then
        return failure("status-infliction window requires only clearable status bits")
    end
    if status_mask == 0 then
        return { ok = true, started = false, sfx_id = -1 }
    end
    self.pending_mask = status_mask
    self.original_mask = status_mask
    self.scan_bit = 3
    self.current_label = ""
    self.phase = Infliction.OPENING
    self.window_visible_rows = 0
    self.window_first_row = 0
    self.window_setup_pending = true
    self.previous_held_buttons = held_buttons or 0
    return { ok = true, started = true, sfx_id = 0x06 }
end

function Infliction:tick(held_buttons)
    if self.phase == Infliction.IDLE then
        return { ok = true, blocks_gameplay = false, completed = false, phase = self.phase }
    end
    held_buttons = held_buttons or 0
    local newly_pressed = 0
    local bit = 1
    while bit <= 0x100 do
        if math.floor(held_buttons / bit) % 2 == 1 and math.floor(self.previous_held_buttons / bit) % 2 == 0 then
            newly_pressed = newly_pressed + bit
        end
        bit = bit * 2
    end
    self.previous_held_buttons = held_buttons
    if self.phase == Infliction.OPENING then
        if self.window_setup_pending then
            self.window_setup_pending = false
        else
            self.window_visible_rows = self.window_visible_rows + 1
            if self.window_visible_rows == Infliction.WINDOW_OUTER_ROWS then
                self.phase = Infliction.SCANNING
            end
        end
    elseif self.phase == Infliction.SCANNING then
        if self.scan_bit < 0 then
            self.phase = Infliction.CLOSING
            self.window_setup_pending = true
        else
            local status_bit = 2 ^ self.scan_bit
            local label_index = self.scan_bit
            self.scan_bit = self.scan_bit - 1
            if math.floor(self.pending_mask / status_bit) % 2 == 1 then
                self.current_label = Infliction.STATUS_LABELS[label_index]
                self.phase = Infliction.WAITING
            end
        end
    elseif self.phase == Infliction.WAITING then
        if newly_pressed ~= 0 then
            self.current_label = ""
            self.phase = Infliction.SCANNING
        end
    elseif self.phase == Infliction.CLOSING then
        if self.window_setup_pending then
            self.window_setup_pending = false
        else
            self.window_first_row = self.window_first_row + 1
            self.window_visible_rows = self.window_visible_rows - 1
            if self.window_visible_rows == 0 then
                return self:_complete()
            end
        end
    end
    return { ok = true, blocks_gameplay = true, completed = false, phase = self.phase,
        label = self.current_label }
end

function Infliction:_complete()
    local completed_mask = self.original_mask
    local music_id = math.floor(completed_mask / PlayerStatus.MOOGLE) % 2 == 1 and 0x12 or 0x1E
    self:reset()
    return { ok = true, blocks_gameplay = true, completed = true,
        status_mask = completed_mask, music_id = music_id }
end

function Infliction:reset()
    self.phase = Infliction.IDLE
    self.current_label = ""
    self.pending_mask = 0
    self.original_mask = 0
    self.scan_bit = -1
    self.previous_held_buttons = 0
    self.window_visible_rows = 0
    self.window_first_row = 0
    self.window_setup_pending = false
end

function Infliction:is_active()
    return self.phase ~= Infliction.IDLE
end

function Infliction:view()
    return { active = self:is_active(), phase = self.phase, label = self.current_label,
        waiting = self.phase == Infliction.WAITING, first_visible_row = self.window_first_row,
        visible_rows = self.window_visible_rows }
end

return Infliction
