local Window = require("love.render.ffa_window")

local MessageRender = {}
local DIALOG_WINDOW = { x = 0, y = 10, width_delta = 19, height_delta = 7 }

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
end

return MessageRender
