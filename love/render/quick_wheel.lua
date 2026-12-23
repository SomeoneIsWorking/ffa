-- Draws the weapon or magic wheel (love/game/quick_wheel.lua) over the game: each thing on a plate of FFA's paper in a ring, the
-- pointed one larger and ringed, its name and its strength or cost in the middle. A weapon shows FFA's icon; FFA has one icon
-- for all spells, so a spell shows its name.
local QuickWheel = require("love.game.quick_wheel")

local QuickWheelRender = {}

local TILE = 8

function QuickWheelRender.draw(view, width, height, font)
    if not view.open then return end
    local unit = math.max(2, math.floor(math.min(width, height) / 180))
    local middle_x, middle_y, radius, disc = width / 2, height / 2, unit * 56, unit * 18
    love.graphics.setColor(0, 0, 0, 0.45)
    love.graphics.rectangle("fill", 0, 0, width, height)
    for index, entry in ipairs(view.entries) do
        local x, y = QuickWheel.place(index, #view.entries)
        x, y = middle_x + x * radius, middle_y + y * radius
        local chosen = index == view.cursor
        local size = disc * (chosen and 1.2 or 1)
        love.graphics.setColor(font:panel_color())
        love.graphics.circle("fill", x, y, size)
        love.graphics.setColor(chosen and 1 or 0.1, chosen and 0.7 or 0.1, chosen and 0.15 or 0.16, 1)
        love.graphics.setLineWidth(unit * (chosen and 2.5 or 1))
        love.graphics.circle("line", x, y, size)
        love.graphics.setLineWidth(1)
        love.graphics.setColor(1, 1, 1, 1)
        local text, letters = entry.icon and "[" .. entry.icon .. "]" or entry.name, entry.icon and 1 or #entry.name
        local scale = entry.icon and unit * 2 or unit
        assert(font:draw_text(text, x - letters * TILE * scale / 2, y - TILE * scale / 2, scale))
    end
    local entry = view.entries[view.cursor]
    if entry then
        local name = entry.name
        local wide, high = (#name + 2) * TILE * unit, TILE * 3.5 * unit
        love.graphics.setColor(font:panel_color())
        love.graphics.rectangle("fill", middle_x - wide / 2, middle_y - high / 2, wide, high)
        love.graphics.setColor(1, 1, 1, 1)
        assert(font:draw_text(name, middle_x - #name * TILE * unit / 2, middle_y - TILE * 1.25 * unit, unit))
        local note = entry.note
        assert(font:draw_text(note, middle_x - #note * TILE * unit / 2, middle_y + TILE * 0.25 * unit, unit))
    end
end

return QuickWheelRender
