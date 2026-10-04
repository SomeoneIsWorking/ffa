local Window = require("love.game.level_up_window")

local Selftest = {}

local function advance_open(window, expected_rows)
    assert(window:tick().ok and window:view().layers[#window:view().layers].visible_row_count == 0)
    for row = 1, expected_rows do
        assert(window:tick().ok)
        local layers = window:view().layers
        assert(layers[#layers].visible_row_count == row or window.phase == Window.PRINTING)
    end
end

local function visible_content(window, dialog)
    for _, layer in ipairs(window:view().layers) do
        if layer.dialog == dialog then return layer.visible_content_item_count end
    end
    return 0
end

local function print_content(window, dialog, count, initial)
    local visible = initial or 0
    while visible < count do
        assert(window:tick().ok)
        visible = visible + 1
        assert(visible_content(window, dialog) == visible)
    end
end

function Selftest.run()
    local window = Window.new()
    assert(window:begin_status_chain(false).ok and window.phase == Window.OPENING
        and window:view().active_dialog == 0x21)
    advance_open(window, Window.FANFARE_OUTER_ROWS)
    -- The $21 window prints its first text row on the tick its eighth frame row lands, so one of the
    -- three rows is already printed when the last row is.
    print_content(window, 0x21, Window.FANFARE_CONTENT_ITEMS, 1)
    assert(window.phase == Window.HOLDING, "the $21 fanfare did not reach its hold")
    while window.phase == Window.HOLDING do assert(window:tick().ok) end
    assert(window.phase == Window.CLOSING and window:view().active_dialog == 0x21)
    while window.phase == Window.CLOSING do assert(window:tick().ok) end
    advance_open(window, 12)
    print_content(window, 0x12, 4)
    advance_open(window, 3)
    print_content(window, 0x13, 1)
    advance_open(window, 14)
    print_content(window, 0x14, 5)
    assert(window:tick().ok and window.phase == Window.PRINTING and window:view().active_dialog == 0x1A)
    print_content(window, 0x1A, 2)
    advance_open(window, 6)
    print_content(window, 0x15, 1)
    assert(window.phase == Window.OPEN and #window:view().layers == 5
        and window:view().active_dialog == -1)
    assert(window:begin_growth_message().ok)
    advance_open(window, 6)
    print_content(window, 0x17, 2, 1)
    assert(window:begin_growth_selection().ok)
    advance_open(window, 6)
    print_content(window, 0x18, 4, 1)
    assert(window:begin_growth_preview_refresh().ok)
    for expected = 1, 4 do
        assert(window:tick().ok and window.preview_visible_content_items == expected)
    end
    assert(window.preview_setup_pending)
    assert(window:tick().ok and window.preview_totals_ready and window.phase == Window.OPENING)
    assert(window:tick().ok and window.phase == Window.OPEN and window.preview_totals_ready)
    assert(window:begin_confirmation().ok)
    advance_open(window, 6)
    print_content(window, 0x19, 2, 1)
    assert(window:begin_confirmation_close().ok)
    assert(window:tick().ok and window:view().layers[#window:view().layers].visible_row_count == 6)
    for rows = 5, 0, -1 do
        assert(window:tick().ok)
        if rows > 0 then
            assert(window:view().layers[#window:view().layers].visible_row_count == rows)
        else
            assert(window.phase == Window.OPEN and window:view().active_dialog == -1)
        end
    end
    assert(window.phase == Window.OPEN and #window:view().layers == 7)
    return true
end

return Selftest
