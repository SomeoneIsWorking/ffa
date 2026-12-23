local NativeMenuRender = {}

local DEFAULT_HINT = "ARROWS MOVE/PAGE   Z SELECT   X CLOSE"
local FOOTER_SPACING = 22

-- The panel is shared by the in-game menu and the startup title screen. `message` is a refusal or
-- result, `note` is standing state, and `hint` is what the current phase accepts; each is drawn only
-- when its owner supplies it, so a screen with a refusal does not lose its controls.
function NativeMenuRender.draw(view, width, height)
    if not view.open then return end
    local panel_width, panel_height = math.min(width - 80, 460), 300
    -- `at_side` leaves the picture beside the panel in view.
    local left, top = view.at_side and 24 or (width - panel_width) * 0.5, (height - panel_height) * 0.5
    love.graphics.setColor(0.025, 0.04, 0.08, 0.96)
    love.graphics.rectangle("fill", left, top, panel_width, panel_height)
    love.graphics.setColor(0.48, 0.68, 0.92, 0.95)
    love.graphics.rectangle("line", left, top, panel_width, panel_height)
    love.graphics.setColor(0.88, 0.94, 1, 1)
    love.graphics.printf(view.heading or ("FFA NATIVE  " .. view.page_title), left + 24, top + 20,
        panel_width - 48, "center")
    for index, option in ipairs(view.options) do
        local y = top + 62 + (index - 1) * 32
        if option.selected then
            love.graphics.setColor(0.18, 0.30, 0.48, 0.9)
            love.graphics.rectangle("fill", left + 14, y - 5, panel_width - 28, 25)
        end
        love.graphics.setColor(0.9, 0.94, 1, 1)
        love.graphics.print((option.selected and "> " or "  ") .. option.label, left + 30, y)
        if option.value then love.graphics.printf(option.value, left + 30, y, panel_width - 60, "right") end
    end
    local footers = {}
    if view.message ~= nil and view.message ~= "" then
        footers[#footers + 1] = { view.message, 1, 0.78, 0.55 }
    end
    if view.note ~= nil and view.note ~= "" then
        footers[#footers + 1] = { view.note, 0.62, 0.72, 0.86 }
    end
    footers[#footers + 1] = { view.hint or DEFAULT_HINT, 0.68, 0.78, 0.9 }
    for index, footer in ipairs(footers) do
        love.graphics.setColor(footer[2], footer[3], footer[4], 1)
        love.graphics.printf(footer[1], left + 24, top + panel_height - 34 - (index - 1) * FOOTER_SPACING,
            panel_width - 48, "center")
    end
end

return NativeMenuRender