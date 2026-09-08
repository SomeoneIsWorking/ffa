local NativeMenuRender = {}

function NativeMenuRender.draw(view, width, height)
    if not view.open then return end
    local panel_width, panel_height = math.min(width - 80, 460), 300
    local left, top = (width - panel_width) * 0.5, (height - panel_height) * 0.5
    love.graphics.setColor(0.025, 0.04, 0.08, 0.96)
    love.graphics.rectangle("fill", left, top, panel_width, panel_height)
    love.graphics.setColor(0.48, 0.68, 0.92, 0.95)
    love.graphics.rectangle("line", left, top, panel_width, panel_height)
    love.graphics.setColor(0.88, 0.94, 1, 1)
    love.graphics.printf("FFA NATIVE  " .. view.page_title, left + 24, top + 20, panel_width - 48, "center")
    for index, option in ipairs(view.options) do
        local y = top + 62 + (index - 1) * 32
        if option.selected then
            love.graphics.setColor(0.18, 0.30, 0.48, 0.9)
            love.graphics.rectangle("fill", left + 14, y - 5, panel_width - 28, 25)
        end
        love.graphics.setColor(0.9, 0.94, 1, 1)
        love.graphics.print((option.selected and "> " or "  ") .. option.label, left + 30, y)
    end
    love.graphics.setColor(0.68, 0.78, 0.9, 1)
    love.graphics.printf(view.message ~= "" and view.message or "ARROWS MOVE/PAGE   Z SELECT   X CLOSE",
        left + 24, top + panel_height - 34, panel_width - 48, "center")
end

return NativeMenuRender
