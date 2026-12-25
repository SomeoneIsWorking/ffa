-- The buttons on the glass over the shipping Input: a finger holds its button's key until it lifts, two fingers share one, a thumb
-- steers without lifting, a controller sends the buttons away and lets everything go, and all stand inside the safe area apart.
local App = require("love.app")
local Input = require("love.input")
local Settings = require("love.app.settings")
local TouchControls = require("love.app.touch_controls")

local Selftest = {}

local function apart(layout, safe)
    for index, one in ipairs(layout.buttons) do
        assert(one.x - one.size >= safe.x and one.x + one.size <= safe.x + safe.width and one.y - one.size >= safe.y
            and one.y + one.size <= safe.y + safe.height, one.key .. " stands inside the safe area")
        for other = index + 1, #layout.buttons do
            local two = layout.buttons[other]
            assert(math.sqrt((one.x - two.x) ^ 2 + (one.y - two.y) ^ 2) > one.size + two.size, one.key .. " and " .. two.key .. " stand apart")
        end
        assert(math.sqrt((one.x - layout.pad.x) ^ 2 + (one.y - layout.pad.y) ^ 2) > one.size + layout.pad.size, one.key .. " stands off the pad")
    end
end

function Selftest.run()
    for _, screen in ipairs({ { 2400, 1080, 3, 90 }, { 2560, 1600, 2, 0 }, { 1280, 720, 2, 0 }, { 1024, 768, 1, 0 } }) do
        local safe = { x = screen[4], y = 0, width = screen[1] - 2 * screen[4], height = screen[2] }
        for _, menus in ipairs({ false, true }) do apart(TouchControls.layout(screen[1], screen[2], safe, screen[3], menus), safe) end
    end

    local app = App.new()
    app.settings, app.rom_ready = Settings.load(Settings.memory_store(nil)), true
    local touch, input = app.glass.controls, app.input
    local layout = TouchControls.layout(2400, 1080, nil, 3, false)
    local sink = app.glass.sink
    local places = { pad = layout.pad }
    for _, button in ipairs(layout.buttons) do places[button.key] = button end
    local function down(id, x, y) touch:pressed(id, x, y, layout, 2400, sink) end

    down(1, places.z.x, places.z.y)
    assert(touch.shown and input.held_buttons == 0, "the first touch only brings the buttons")
    down(1, places.z.x, places.z.y)
    down(2, places.z.x + 5, places.z.y)
    assert(input:is_held(Input.A), "a finger holds its button")
    input:consume_frame()
    touch:released(1, sink)
    assert(input:is_held(Input.A), "a second finger keeps it held")
    touch:released(2, sink)
    assert(not input:is_held(Input.A), "the last one lets it go")

    local pad, size = layout.pad, layout.pad.size
    down(3, pad.x + size * 0.7, pad.y)
    assert(input:is_held(Input.RIGHT) and not input:is_held(Input.DOWN), "the pad's right side goes right")
    touch:moved(3, pad.x + size * 0.6, pad.y + size * 0.6, layout, sink)
    assert(input:is_held(Input.RIGHT) and input:is_held(Input.DOWN), "a corner goes both ways")
    input:consume_frame()
    touch:moved(3, pad.x, pad.y - size * 3, layout, sink)
    assert(input:is_held(Input.UP) and not input:is_held(Input.RIGHT) and not input:is_held(Input.DOWN), "the thumb steers past the edge")
    down(4, places.a.x, places.a.y)
    assert(input:is_held(Input.WHEEL), "a wheel is held with the other thumb")
    input:consume_frame()
    touch:rest(sink)
    assert(not touch.shown and input.held_buttons == 0, "a controller sends the buttons away and lets everything go")

    touch.shown = true
    down(5, 900, 400)
    assert(input.held_buttons == 0 and touch:pad(layout).x == 900, "a thumb beside the pad brings the pad under it")
    touch:moved(5, 900 - layout.unit, 400, layout, sink)
    assert(input:is_held(Input.LEFT), "and steers from there")
    input:consume_frame()
    touch:released(5, sink)
    assert(input.held_buttons == 0 and touch:pad(layout) == layout.pad)

    -- A tap shorter than a frame still reaches the frame that follows, once.
    down(6, places.z.x, places.z.y)
    touch:released(6, sink)
    assert(input:is_held(Input.A) and Input.pressed(input:consume_frame().newly_pressed_buttons, Input.A) and input:is_held(Input.A))
    assert(input:consume_frame().newly_pressed_buttons == 0 and input.held_buttons == 0, "then it is over")

    -- What stands ready but closed leaves the buttons to the hero.
    local talking, levelling = false, false
    assert(app.glass:in_menus(), "the title screen has A and B")
    app.simulation, app.level_up = {}, { is_active = function() return levelling end }
    app.message_controller, app.shop_window = { is_active = function() return talking end }, { view = function() return { open = false } end }
    assert(not app.glass:in_menus(), "the hero has all buttons")
    talking = true
    assert(app.glass:in_menus(), "a talk has A and B")
    talking, levelling = false, true
    assert(app.glass:in_menus(), "a level gained has A and B")
    return true
end

return Selftest
