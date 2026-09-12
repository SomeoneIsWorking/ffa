local MessageRender = {}

function MessageRender.draw(view, width, height)
    if not view or not view.active or view.visible_rows == 0 then return end
    local panel_width, panel_height = math.min(width - 80, 560), 220
    local left, top = (width - panel_width) * 0.5, (height - panel_height) * 0.5
    local clipped = view.phase == "opening" or view.phase == "closing"
    if clipped then
        love.graphics.setScissor(left, top, panel_width, panel_height * view.visible_rows / 8)
    end
    love.graphics.setColor(0.02, 0.03, 0.08, 0.97)
    love.graphics.rectangle("fill", left, top, panel_width, panel_height)
    love.graphics.setColor(0.92, 0.86, 0.45, 1)
    love.graphics.rectangle("line", left, top, panel_width, panel_height)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf(view.text or "", left + 28, top + 32, panel_width - 56, "left")
    if view.awaiting_input then
        love.graphics.setColor(0.72, 0.78, 0.88, 1)
        love.graphics.printf("Press a button", left + 28, top + panel_height - 34, panel_width - 56, "right")
    end
    if clipped then love.graphics.setScissor() end
end

return MessageRender
