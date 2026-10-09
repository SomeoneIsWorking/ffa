local VisualEffects = require("love.game.room_story_visual_effects")

local Selftest = {}

function Selftest.run()
    local fade = VisualEffects.new()
    -- Call 1 writes row 0, the normal $E4/$D3 pair, so the first call draws no overlay.
    local started = fade:start_fade_to_black()
    assert(started.ok and started.calls == 1 and started.alpha == 0)
    local partial = fade:tick()
    assert(partial.alpha > 0 and partial.alpha < 1)
    for _ = 2, 64 do
        assert(fade:tick().ok and fade.active ~= nil)
    end
    local finished = fade:tick()
    assert(finished.ok and finished.complete and finished.calls == VisualEffects.FADE_CALLS
        and finished.alpha == 1 and fade.active == nil and fade.fade_alpha == 1)
    -- $BC reads the same rows from $15 down: black on call 1, the normal palette on call 66.
    local back = fade:start_fade_to_normal()
    assert(back.ok and back.alpha == 1)
    for _ = 2, 65 do
        assert(fade:tick().ok and fade.active ~= nil)
    end
    local normal = fade:tick()
    assert(normal.complete and normal.calls == VisualEffects.FADE_CALLS and normal.alpha == 0
        and fade.fade_alpha == 0 and fade.active == nil)

    -- The shutter closes in 31 calls (top +2, bottom -2 from $00/$7C) and opens in the 30 it counted.
    local shutter = VisualEffects.new()
    assert(not shutter:start_shutter_open().ok, "a shutter cannot open before it has closed")
    assert(shutter:start_shutter_close().ok and shutter.shutter.top == 0 and shutter.shutter.bottom == 0x7C)
    for call = 1, 30 do
        local moved = shutter:tick()
        assert(moved.ok and not moved.complete and moved.shutter.top == call * 2
            and moved.shutter.bottom == 0x7C - call * 2)
    end
    local closed = shutter:tick()
    assert(closed.complete and closed.calls == 31 and shutter.shutter.top == shutter.shutter.bottom)
    assert(shutter:start_shutter_open().ok and shutter.shutter.top == 0x3C and shutter.shutter.bottom == 0x40)
    for call = 1, 29 do
        local moved = shutter:tick()
        assert(moved.ok and not moved.complete and moved.shutter.top == 0x3C - call * 2)
    end
    local opened = shutter:tick()
    assert(opened.complete and opened.calls == 30 and shutter.shutter == nil and shutter.active == nil)

    local shake = VisualEffects.new()
    assert(shake:start_shake_screen().offset == -2)
    assert(shake:tick().offset == -2 and shake:tick().offset == 2 and shake:shake_offset() == 2)
    for _ = 4, VisualEffects.SHAKE_CALLS - 1 do
        assert(shake:tick().ok and shake.active ~= nil)
    end
    local shake_finished = shake:tick()
    assert(shake_finished.ok and shake_finished.complete and shake_finished.calls == VisualEffects.SHAKE_CALLS
        and shake_finished.offset == 0 and shake.active == nil and shake:shake_offset() == 0)
    assert(not VisualEffects.new():tick().ok)
    local flash = VisualEffects.new()
    assert(flash:start_flash_screen().alpha == 1)
    for _ = 2, 5 do assert(flash:tick().alpha == 1) end
    for _ = 6, 9 do assert(flash:tick().alpha == 0) end
    local flash_finished = flash:tick()
    assert(flash_finished.complete and flash_finished.alpha == 0 and flash.flash_alpha == 0)
    assert(not flash:tick().ok)
    return true
end

return Selftest
