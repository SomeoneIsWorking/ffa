local VisualEffects = {}
VisualEffects.__index = VisualEffects

VisualEffects.FADE_BLACK_BGP = {
    0xE4, 0xE5, 0xE5, 0xE5, 0xE5, 0xF5, 0xF5, 0xF5,
    0xF5, 0xF9, 0xF9, 0xF9, 0xF9, 0xFA, 0xFA, 0xFA,
    0xFA, 0xFE, 0xFE, 0xFE, 0xFE, 0xFF,
}
VisualEffects.FADE_BLACK_OBP = {
    0xD3, 0xD7, 0xD7, 0xD7, 0xD7, 0xD7, 0xD7, 0xE7,
    0xE7, 0xE7, 0xE7, 0xEB, 0xEB, 0xEB, 0xEB, 0xFB,
    0xFB, 0xFB, 0xFB, 0xFB, 0xFB, 0xFF,
}
-- fadeToWhiteBGP 00:107B and fadeToWhiteOBP 00:1091.
VisualEffects.FADE_WHITE_BGP = {
    0xE4, 0xA4, 0xA4, 0xA4, 0xA4, 0xA0, 0xA0, 0xA0, 0xA0, 0x90, 0x90,
    0x90, 0x90, 0x50, 0x50, 0x50, 0x50, 0x40, 0x40, 0x40, 0x40, 0x00,
}
VisualEffects.FADE_WHITE_OBP = {
    0xD0, 0x90, 0x90, 0x90, 0x90, 0x90, 0x50, 0x50, 0x50, 0x50, 0x50,
    0x40, 0x50, 0x40, 0x40, 0x40, 0x40, 0x40, 0x40, 0x00, 0x40, 0x00,
}
VisualEffects.FADE_CALLS, VisualEffects.FLASH_CALLS, VisualEffects.SHAKE_CALLS = 66, 10, 64
VisualEffects.FLARE = 0.4
-- The shutter's two LCDC-effect scanlines over the 128-line room view (lcdcShutterEffectClose 01:40FC,
-- lcdcShutterEffectOpen 01:4109); each call moves both by two lines (01:41D6, 01:4205).
VisualEffects.SHUTTER_CLOSE_TOP, VisualEffects.SHUTTER_CLOSE_BOTTOM = 0x00, 0x7C
VisualEffects.SHUTTER_OPEN_TOP, VisualEffects.SHUTTER_OPEN_BOTTOM = 0x3C, 0x40
VisualEffects.SHUTTER_STEP, VisualEffects.ROOM_LINES = 2, 128

local function failure(message)
    return { ok = false, error = message }
end

local function shade(register, index)
    return math.floor(register / (2 ^ (index * 2))) % 4
end

local function brightness(index, bgp_table, obp_table)
    local levels = { 1, 2 / 3, 1 / 3, 0 }
    local total = 0
    local bgp, obp = bgp_table[index], obp_table[index]
    for source = 0, 3 do
        total = total + levels[shade(bgp, source) + 1] + levels[shade(obp, source) + 1]
    end
    return total / 8
end

-- Row 1 is the normal palette pair ($E4/$D3), so it draws no overlay and row 22 ($FF/$FF) draws black.
local function fade_alpha(index)
    local black, shades = VisualEffects.FADE_BLACK_BGP, VisualEffects.FADE_BLACK_OBP
    return math.max(0, math.min(1, 1 - brightness(index, black, shades) / brightness(1, black, shades)))
end

-- How much white the row lays over the picture: 0 for the normal pair, 1 for the last, $00/$00.
local function white_alpha(index)
    local white, shades = VisualEffects.FADE_WHITE_BGP, VisualEffects.FADE_WHITE_OBP
    local base = brightness(1, white, shades)
    return math.max(0, math.min(1, (brightness(index, white, shades) - base) / (1 - base)))
end

-- The fade tables' row for one call: wScriptOpCounter * 2 plus wScriptOpCounter2's low bit.
local function fade_row(call)
    local zero_based_call = call - 1
    return math.floor(zero_based_call / 6) * 2 + zero_based_call % 2
end

function VisualEffects.new()
    return setmetatable({ active = nil, fade_alpha = 0, white_alpha = 0, letterbox = false, flash_alpha = 0, shake_x = 0, shutter = nil },
        VisualEffects)
end

function VisualEffects:start_fade_to_black()
    if self.active then return failure("room story visual effect is already active") end
    self.active = { kind = "fade_to_black", calls = 1 }
    self.fade_alpha = fade_alpha(1)
    return { ok = true, complete = false, kind = self.active.kind, calls = self.active.calls,
        alpha = self.fade_alpha }
end

-- scriptOpCodeFadeToWhite 00:10A7.
function VisualEffects:start_fade_to_white()
    if self.active then return failure("room story visual effect is already active") end
    self.active = { kind = "fade_to_white", calls = 1 }
    self.fade_alpha, self.white_alpha = 0, white_alpha(1)
    return { ok = true, complete = false, kind = self.active.kind, calls = self.active.calls,
        alpha = self.white_alpha }
end

-- scriptOpCodeFadeToNormal (00:10DC) reads the same rows from $15 down: the white ones when wVideoOBP0
-- bit 0 is clear, which only a fade to white leaves so.
function VisualEffects:start_fade_to_normal()
    if self.active then return failure("room story visual effect is already active") end
    local from_white = self.white_alpha > 0
    self.active = { kind = "fade_to_normal", calls = 1, from_white = from_white }
    local row = #VisualEffects.FADE_BLACK_BGP - fade_row(1)
    if from_white then self.white_alpha = white_alpha(row) else self.fade_alpha = fade_alpha(row) end
    return { ok = true, complete = false, kind = self.active.kind, calls = self.active.calls,
        alpha = self.fade_alpha }
end

-- prepareShutterEffect 01:419C loads the closing scanlines; shutterEffectClose then runs once per call.
function VisualEffects:start_shutter_close()
    if self.active then return failure("room story visual effect is already active") end
    self.active = { kind = "shutter_close", calls = 0 }
    self.shutter = { top = VisualEffects.SHUTTER_CLOSE_TOP, bottom = VisualEffects.SHUTTER_CLOSE_BOTTOM }
    return { ok = true, complete = false, kind = self.active.kind, shutter = self.shutter }
end

-- The final setup (01:43CC) loads the opening scanlines; shutterEffectOpen counts wScriptOpCounter2 back
-- down from the close's count.
function VisualEffects:start_shutter_open()
    if self.active then return failure("room story visual effect is already active") end
    if not self.closed_calls then return failure("room story shutter opens without having closed") end
    self.active = { kind = "shutter_open", calls = 0, remaining = self.closed_calls }
    self.shutter = { top = VisualEffects.SHUTTER_OPEN_TOP, bottom = VisualEffects.SHUTTER_OPEN_BOTTOM }
    return { ok = true, complete = false, kind = self.active.kind, shutter = self.shutter }
end

function VisualEffects:_tick_shutter()
    local active, step = self.active, VisualEffects.SHUTTER_STEP
    active.calls = active.calls + 1
    if active.kind == "shutter_close" then
        local top, bottom = self.shutter.top + step, self.shutter.bottom - step
        if bottom <= top then
            self.active, self.closed_calls = nil, active.calls - 1
            self.shutter = { top = VisualEffects.ROOM_LINES / 2, bottom = VisualEffects.ROOM_LINES / 2 }
            return { ok = true, complete = true, kind = active.kind, calls = active.calls, shutter = self.shutter }
        end
        self.shutter = { top = top, bottom = bottom }
        return { ok = true, complete = false, kind = active.kind, calls = active.calls, shutter = self.shutter }
    end
    active.remaining = active.remaining - 1
    if active.remaining == 0 then
        self.active, self.shutter, self.closed_calls = nil, nil, nil
        return { ok = true, complete = true, kind = active.kind, calls = active.calls }
    end
    self.shutter = { top = self.shutter.top - step, bottom = self.shutter.bottom + step }
    return { ok = true, complete = false, kind = active.kind, calls = active.calls, shutter = self.shutter }
end

function VisualEffects:start_shake_screen()
    if self.active then return failure("room story visual effect is already active") end
    self.active = { kind = "shake_screen", calls = 1 }
    self:_apply_shake()
    return { ok = true, complete = false, kind = self.active.kind, calls = self.active.calls,
        offset = self.shake_x }
end

function VisualEffects:start_flash_screen()
    if self.active then return failure("room story visual effect is already active") end
    self.active = { kind = "flash_screen", calls = 1 }
    self.flash_alpha = 1
    return { ok = true, complete = false, kind = self.active.kind, calls = self.active.calls,
        alpha = self.flash_alpha }
end

function VisualEffects:tick()
    if not self.active then return failure("room story visual effect is not active") end
    if self.active.kind == "shutter_close" or self.active.kind == "shutter_open" then return self:_tick_shutter() end
    self.active.calls = self.active.calls + 1
    if self.active.kind == "fade_to_black" or self.active.kind == "fade_to_normal"
        or self.active.kind == "fade_to_white" then
        local call, kind = self.active.calls, self.active.kind
        local row = fade_row(call)
        local index = kind == "fade_to_normal" and #VisualEffects.FADE_BLACK_BGP - row or row + 1
        if kind == "fade_to_white" or self.active.from_white then
            self.white_alpha = white_alpha(index)
        else
            self.fade_alpha = fade_alpha(index)
        end
        if call >= VisualEffects.FADE_CALLS then
            self.active = nil
            return { ok = true, complete = true, kind = kind, calls = call, alpha = self.fade_alpha }
        end
        return { ok = true, complete = false, kind = kind, calls = call, alpha = self.fade_alpha }
    end
    if self.active.kind == "flash_screen" then
        local call = self.active.calls
        self.flash_alpha = call <= 5 and 1 or 0
        if call >= VisualEffects.FLASH_CALLS then
            self.active = nil
            self.flash_alpha = 0
            return { ok = true, complete = true, kind = "flash_screen", calls = call, alpha = 0 }
        end
        return { ok = true, complete = false, kind = "flash_screen", calls = call,
            alpha = self.flash_alpha }
    end
    self:_apply_shake()
    if self.active.calls >= VisualEffects.SHAKE_CALLS then
        local call = self.active.calls
        self.active = nil
        self.shake_x = 0
        return { ok = true, complete = true, kind = "shake_screen", calls = call,
            offset = 0 }
    end
    return { ok = true, complete = false, kind = "shake_screen", calls = self.active.calls,
        offset = self.shake_x }
end

function VisualEffects:shake_offset()
    return self.shake_x
end

-- lcdcLetterboxEffect 01:4050: the picture between two black bands. The lower one is the status bar with its tiles
-- blacked out (01:407B), so a message window opens over it.
function VisualEffects:draw_letterbox(width, height)
    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("fill", 0, 0, width, height / 8)
    love.graphics.rectangle("fill", 0, height * 7 / 8, width, height / 8)
end

function VisualEffects:draw_overlay(width, height)
    if self.shutter then
        local scale = height / VisualEffects.ROOM_LINES
        love.graphics.setColor(0, 0, 0, 1)
        love.graphics.rectangle("fill", 0, 0, width, self.shutter.top * scale)
        love.graphics.rectangle("fill", 0, self.shutter.bottom * scale, width, height - self.shutter.bottom * scale)
    end
    if self.white_alpha > 0 then
        love.graphics.setColor(1, 1, 1, self.white_alpha)
        love.graphics.rectangle("fill", 0, 0, width, height)
    end
    -- scriptOpCodeFlashScreen 00:0FE0 turns the palettes round for a moment; here a light flares up and goes out.
    if self.active and self.active.kind == "flash_screen" then
        love.graphics.setColor(1, 1, 1, VisualEffects.FLARE * (1 - (self.active.calls - 1) / VisualEffects.FLASH_CALLS))
        love.graphics.rectangle("fill", 0, 0, width, height)
    end
    local alpha = self.fade_alpha
    if alpha <= 0 then return end
    love.graphics.setColor(0, 0, 0, alpha)
    love.graphics.rectangle("fill", 0, 0, width, height)
end

function VisualEffects:_apply_shake()
    local phase = (self.active.calls - 1) % 8
    self.shake_x = (phase < 2 or phase >= 6) and -2 or 2
end

return VisualEffects
