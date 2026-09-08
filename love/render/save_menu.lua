local SaveMenuRender = {}

function SaveMenuRender.draw(view, width, height)
    if not view.open then
        return
    end
    local panel_width, panel_height = math.min(width - 80, 420), 260
    local left, top = (width - panel_width) * 0.5, (height - panel_height) * 0.5
    love.graphics.setColor(0.025, 0.035, 0.06, 0.94)
    love.graphics.rectangle("fill", left, top, panel_width, panel_height)
    love.graphics.setColor(0.92, 0.86, 0.45, 1)
    love.graphics.rectangle("line", left, top, panel_width, panel_height)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf("System", left + 24, top + 20, panel_width - 48, "center")
    for index, option in ipairs(view.options) do
        local y = top + 58 + (index - 1) * 32
        love.graphics.setColor(option.selected and 0.92 or 0.72, option.selected and 0.86 or 0.76,
            option.selected and 0.45 or 0.82, 1)
        love.graphics.print((option.selected and "> " or "  ") .. option.label, left + 40, y)
    end
    love.graphics.setColor(0.72, 0.78, 0.88, 1)
    love.graphics.printf(view.message ~= "" and view.message or "Z select   X close   M close",
        left + 24, top + panel_height - 34, panel_width - 48, "center")
end

return SaveMenuRender
