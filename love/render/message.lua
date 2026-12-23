local Window = require("love.render.ffa_window")

local MessageRender = {}
local DIALOG_WINDOW = { x = 0, y = 10, width_delta = 19, height_delta = 7 }
-- The yes/no window textCtrlCodeYesNo 00:351A opens over the dialog (wDialogType 7).
local CHOICE_WINDOW = { x = 0, y = 0, width_delta = 5, height_delta = 5 }

local function draw_choice(choice, metrics, font)
    local record = CHOICE_WINDOW
    local drawn, err = Window.draw(font, record, 0, record.height_delta + 1, metrics)
    assert(drawn, err)
    for index, label in ipairs(choice.labels) do
        local x, y = Window.position(record, metrics, 2, 1 + (index - 1) * 2)
        local text_drawn, text_error = font:draw_text(label, x, y, metrics.scale, false)
        assert(text_drawn, text_error)
    end
    local cursor_x, cursor_y = Window.position(record, metrics, 1, 1 + (choice.cursor - 1) * 2)
    local tile = 8 * metrics.scale
    local ink = font.atlas.colors[4]
    love.graphics.setColor(ink[1], ink[2], ink[3], 1)
    love.graphics.polygon("fill", cursor_x + tile * 0.2, cursor_y + tile * 0.15, cursor_x + tile * 0.8,
        cursor_y + tile * 0.5, cursor_x + tile * 0.2, cursor_y + tile * 0.85)
    love.graphics.setColor(1, 1, 1, 1)
end

function MessageRender.draw(view, width, height, font)
    if not view or not view.active or view.visible_rows == 0 then return end
    assert(font, "source dialog window requires decoded FFA font tiles")
    local record = DIALOG_WINDOW
    if math.floor(view.player_source_y / 8) >= DIALOG_WINDOW.y then
        record = { x = DIALOG_WINDOW.x, y = 0,
            width_delta = DIALOG_WINDOW.width_delta, height_delta = DIALOG_WINDOW.height_delta }
    end
    local metrics = Window.metrics(width, height)
    local drawn, err = Window.draw(font, record, view.first_visible_row, view.visible_rows, metrics)
    assert(drawn, err)
    local lines = {}
    for line in ((view.text or "") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    local visible, line_error = Window.text_lines(#lines, record.height_delta + 1,
        view.first_visible_row, view.visible_rows)
    assert(visible, line_error)
    for _, index in ipairs(visible) do
        local x, y = Window.position(record, metrics, 1, 1 + (index - 1) * 2)
        local text_drawn, text_error = font:draw_text(lines[index], x, y, metrics.scale, true)
        assert(text_drawn, text_error)
    end
    if view.choice then draw_choice(view.choice, metrics, font) end
end

return MessageRender
