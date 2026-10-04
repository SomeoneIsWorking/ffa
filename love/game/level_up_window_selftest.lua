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

-- Draw a dialog's remaining text rows, one per menu tick.
--
-- A tick is spent on the frame whenever the window is still opening one, because the guest's
-- drawWindowStart ($673b/$6743) and windowPrintMenuText ($5b68) are separate menu functions and
-- `jp_02_5877` falls through into the print on some dialogs and not others (Latency.shares_frame_tick).
-- So the loop advances the window, skips ticks that drew a frame, and requires exactly one printed row on
-- every tick that did not -- which still fails if the window prints nothing, prints two rows at once, or
-- prints past the count it declared.
local function print_content(window, dialog, count, initial)
    local visible = initial or 0
    local idle = 0
    while visible < count do
        local stepped = window:tick()
        assert(stepped.ok, "printing dialog " .. string.format("$%02x", dialog) .. " refused a tick at "
            .. visible .. " of " .. count .. " rows: " .. tostring(stepped.error))
        local after = visible_content(window, dialog)
        if after == visible then
            -- No row this tick: it went on the frame. Bound it so a window that never prints fails.
            idle = idle + 1
            assert(idle <= 8, "dialog " .. string.format("$%02x", dialog) .. " drew "
                .. idle .. " frames without printing any of its " .. count .. " text rows")
        else
            assert(after == visible + 1,
                "dialog " .. string.format("$%02x", dialog) .. " printed to " .. after
                .. " rows in one tick, expected " .. (visible + 1))
            idle = 0
        end
        visible = after
    end
    assert(visible_content(window, dialog) == count,
        "dialog " .. string.format("$%02x", dialog) .. " holds " .. visible_content(window, dialog)
        .. " printed rows, expected " .. count)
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
    -- $15 prints its single text row on the tick its last frame row lands (the guest trace has both on
    -- tick 222), so it is already printed when the frame finishes.
    print_content(window, 0x15, 1, 1)
    assert(window.phase == Window.OPEN and #window:view().layers == 5
        and window:view().active_dialog == -1)
    assert(window:begin_growth_message().ok)
    advance_open(window, 6)
    print_content(window, 0x17, 2, 1)
    assert(window:begin_growth_selection().ok)
    advance_open(window, 6)
    print_content(window, 0x18, 4, 1)
    assert(window:begin_growth_preview_refresh().ok)
    -- The preview reopens dialog $1a's frame before it prints, so a tick can go on that frame rather
    -- than on a row. Pump the print ticks, allowing frame ticks and requiring that no tick ever prints
    -- more than one row.
    --
    -- The count is read from BOTH counters, and the reason matters: jp_02_4f19 ($4f19) draws the
    -- preview's first $12 row inside the dispatcher tick that opens it, so `preview_rows_drawn` starts
    -- at one while `preview_visible_content_items` counts only the later rows. The guest prints four
    -- (ticks 292-295), which is one plus three -- so asserting either counter alone would be wrong.
    -- The three rows printed after the one the opening tick drew.
    local later_rows = 3
    local printed, frame_ticks = 0, 0
    while printed < later_rows do
        local stepped = window:tick()
        assert(stepped.ok, "the growth preview refused a tick at row " .. printed
            .. ": " .. tostring(stepped.error))
        local now = window.preview_visible_content_items
        if now == printed then
            frame_ticks = frame_ticks + 1
            assert(frame_ticks <= 8, "the growth preview drew " .. frame_ticks
                .. " frames without printing any of its rows")
        else
            assert(now == printed + 1, "the growth preview printed to row " .. now
                .. " in one tick, expected " .. (printed + 1))
            frame_ticks = 0
        end
        printed = now
    end
    assert(window:view().preview_rows_drawn == 4,
        "the guest prints four $12 rows in the growth preview (ticks 292-295), the window counted "
        .. tostring(window:view().preview_rows_drawn))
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
