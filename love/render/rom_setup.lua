local RomSetupRender = {}

function RomSetupRender.draw(view, width, height)
    love.graphics.clear(0.035, 0.047, 0.075, 1)
    local scale = math.min(width / 160, height / 144)
    local panel_width = math.min(width - 48 * scale, 128 * scale)
    local panel_height = 80 * scale
    local left = (width - panel_width) * 0.5
    local top = (height - panel_height) * 0.5
    love.graphics.setColor(0.08, 0.11, 0.18, 0.98)
    love.graphics.rectangle("fill", left, top, panel_width, panel_height)
    love.graphics.setColor(0.92, 0.86, 0.45, 1)
    love.graphics.setLineWidth(math.max(1, scale))
    love.graphics.rectangle("line", left, top, panel_width, panel_height)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf("Final Fantasy Adventure", left + 8 * scale, top + 8 * scale,
        panel_width - 16 * scale, "center")
    love.graphics.setColor(0.8, 0.84, 0.9, 1)
    love.graphics.printf("Press Enter to Browse\nDrop a ROM here, or type its path then press Enter",
        left + 8 * scale, top + 22 * scale, panel_width - 16 * scale, "center")
    local path = view.path_text == "" and "(no path entered)" or view.path_text
    love.graphics.setColor(0.65, 0.72, 0.82, 1)
    love.graphics.printf(path, left + 8 * scale, top + 43 * scale, panel_width - 16 * scale, "center")
    if view.status ~= "" then
        love.graphics.setColor(1, 0.55, 0.45, 1)
        love.graphics.printf(view.status, left + 8 * scale, top + 57 * scale,
            panel_width - 16 * scale, "center")
    end
end

return RomSetupRender
