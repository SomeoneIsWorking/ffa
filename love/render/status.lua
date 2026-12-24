local Window = require("love.render.ffa_window")

local StatusRender = {}
-- FFA lays it over the status bar's Will row; here it hangs under the bar, which these source pixels lower it by.
local BELOW_BAR = 11
local STATUS_WINDOW = { x = 11, y = 1, width_delta = 7, height_delta = 3 }

function StatusRender.draw(view, width, height, font)
    if not view or not view.active or view.visible_rows == 0 then return end
    assert(font, "source status window requires decoded FFA font tiles")
    local metrics = Window.metrics(width, height)
    metrics.top = metrics.top + BELOW_BAR * metrics.scale
    local drawn, err = Window.draw(font, STATUS_WINDOW, view.first_visible_row, view.visible_rows, metrics)
    assert(drawn, err)
    if view.label and view.label ~= "" and view.first_visible_row <= 1
        and view.first_visible_row + view.visible_rows > 1 then
        local x, y = Window.position(STATUS_WINDOW, metrics, 1, 1)
        local text_drawn, text_error = font:draw_text(view.label, x, y, metrics.scale)
        assert(text_drawn, text_error)
    end
end

return StatusRender
