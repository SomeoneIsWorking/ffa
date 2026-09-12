local LevelUpRender = {}

function LevelUpRender.draw(view, width, height)
    if not view.active then return end
    local panel_width, panel_height = math.min(width - 80, 500), 360
    local left, top = (width - panel_width) * 0.5, (height - panel_height) * 0.5
    local clipped = false
    local window = view.window
    if window and (window.phase == "opening" or window.phase == "closing")
        and window.active_dialog ~= 0x1A then
        local layers = window.layers or {}
        local layer = layers[#layers]
        local rows = layer and layer.visible_row_count or 0
        local outer_rows = layer and layer.outer_rows or 0
        if outer_rows > 0 then
            love.graphics.setScissor(left, top, panel_width, panel_height * rows / outer_rows)
            clipped = true
        else
            return
        end
    end
    love.graphics.setColor(0.025, 0.04, 0.08, 0.98)
    love.graphics.rectangle("fill", left, top, panel_width, panel_height)
    love.graphics.setColor(0.92, 0.86, 0.45, 1)
    love.graphics.rectangle("line", left, top, panel_width, panel_height)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf(string.format("LEVEL UP  %d", view.level), left + 24, top + 20, panel_width - 48, "center")
    if view.phase == "pre_status" or view.phase == "growth_message" then
        love.graphics.printf(view.phase == "pre_status" and "Press Z to continue" or "Choose a stat",
            left + 24, top + 100, panel_width - 48, "center")
    elseif view.phase == "select" or view.phase == "confirm" then
        for index, name in ipairs(view.choices) do
            local y = top + 82 + (index - 1) * 34
            love.graphics.print((index == view.cursor and "> " or "  ") .. name, left + 70, y)
        end
        love.graphics.print(view.phase == "confirm" and (view.confirm_yes and "Confirm?  YES / NO" or "Confirm?  NO / YES")
            or "Z choose   X cancel", left + 70, top + 270)
    else
        love.graphics.printf("Growth applied\nPress Z to continue", left + 24, top + 120, panel_width - 48, "center")
    end
    love.graphics.setColor(0.72, 0.78, 0.88, 1)
    love.graphics.printf(string.format("XP %d / %d", view.experience, view.next_experience or 0),
        left + 24, top + panel_height - 34, panel_width - 48, "center")
    if clipped then love.graphics.setScissor() end
end

return LevelUpRender
