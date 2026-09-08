local StatusRender = {}

function StatusRender.draw(view, width, height)
    if not view or not view.active or view.visible_rows == 0 then
        return
    end
    local scale = math.min(width / 160, height / 144)
    local window_width = 7 * 8 * scale
    local window_height = 4 * 8 * scale
    local left = (width - window_width) * 0.5
    local top = (height - window_height) * 0.5
    love.graphics.setColor(0.02, 0.03, 0.08, 0.96)
    love.graphics.rectangle("fill", left, top, window_width, window_height)
    love.graphics.setColor(0.92, 0.86, 0.45, 1)
    love.graphics.setLineWidth(math.max(1, scale))
    love.graphics.rectangle("line", left, top, window_width, window_height)
    if view.label and view.label ~= "" then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(view.label, left, top + 8 * scale, window_width, "center")
    end
end

return StatusRender
