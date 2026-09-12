local VisualEffects = require("love.game.room_story_visual_effects")

local Selftest = {}

function Selftest.run()
    local fade = VisualEffects.new()
    local started = fade:start_fade_to_black()
    assert(started.ok and started.calls == 1 and started.alpha > 0 and started.alpha < 1)
    for _ = 1, 64 do
        assert(fade:tick().ok and fade.active ~= nil)
    end
    local finished = fade:tick()
    assert(finished.ok and finished.complete and finished.calls == VisualEffects.FADE_CALLS
        and finished.alpha == 1 and fade.active == nil and fade.fade_alpha == 1)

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
