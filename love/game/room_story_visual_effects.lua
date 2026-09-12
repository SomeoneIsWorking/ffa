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
VisualEffects.FADE_CALLS, VisualEffects.FLASH_CALLS, VisualEffects.SHAKE_CALLS = 66, 10, 64

local function failure(message)
    return { ok = false, error = message }
end

local function shade(register, index)
    return math.floor(register / (2 ^ (index * 2))) % 4
end

local function fade_alpha(index)
    local brightness = { 1, 2 / 3, 1 / 3, 0 }
    local average = 0
    local bgp, obp = VisualEffects.FADE_BLACK_BGP[index], VisualEffects.FADE_BLACK_OBP[index]
    for source = 0, 3 do
        average = average + brightness[shade(bgp, source) + 1] + brightness[shade(obp, source) + 1]
    end
    average = average / 8
    return math.max(0, math.min(1, 1 - average / 0.5))
end

function VisualEffects.new()
    return setmetatable({ active = nil, fade_alpha = 0, flash_alpha = 0, shake_x = 0 }, VisualEffects)
end

function VisualEffects:start_fade_to_black()
    if self.active then return failure("room story visual effect is already active") end
    self.active = { kind = "fade_to_black", calls = 1 }
    self.fade_alpha = fade_alpha(1)
    return { ok = true, complete = false, kind = self.active.kind, calls = self.active.calls,
        alpha = self.fade_alpha }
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
    self.active.calls = self.active.calls + 1
    if self.active.kind == "fade_to_black" then
        local call = self.active.calls
        local zero_based_call = call - 1
        local table_index = math.floor(zero_based_call / 6) * 2 + zero_based_call % 2 + 1
        self.fade_alpha = fade_alpha(table_index)
        if self.active.calls >= VisualEffects.FADE_CALLS then
            self.active = nil
            self.fade_alpha = 1
            return { ok = true, complete = true, kind = "fade_to_black", calls = call, alpha = 1 }
        end
        return { ok = true, complete = false, kind = "fade_to_black", calls = call,
            alpha = self.fade_alpha }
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

function VisualEffects:draw_overlay(width, height)
    local alpha = math.max(self.fade_alpha, self.flash_alpha)
    if alpha <= 0 then return end
    love.graphics.setColor(0, 0, 0, alpha)
    love.graphics.rectangle("fill", 0, 0, width, height)
end

function VisualEffects:_apply_shake()
    local phase = (self.active.calls - 1) % 8
    self.shake_x = (phase < 2 or phase >= 6) and -2 or 2
end

return VisualEffects
