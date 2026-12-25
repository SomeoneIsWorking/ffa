-- Draws the buttons on the glass (love/app/touch_controls.lua): FFA's paper seen through, dark rimmed, each with a sign of what it does.
local TouchControlsRender = {}

local PAPER, INK, HELD = { 0.97, 0.95, 0.86 }, { 0.1, 0.09, 0.15 }, { 1, 0.72, 0.2 }
local THROUGH = 0.5

-- Signs in a square from -1 to 1: lists of convex polygons.
local GLYPHS = {
    sword = { { 0.72, -0.86, 0.86, -0.72, -0.12, 0.34, -0.34, 0.12 }, { -0.52, 0.02, -0.02, 0.52, -0.14, 0.64, -0.64, 0.14 }, { -0.44, 0.3, -0.3, 0.44, -0.7, 0.84, -0.84, 0.7 } },
    bag = { { -0.3, -0.75, 0.3, -0.75, 0.18, -0.42, -0.18, -0.42 }, { -0.25, -0.34, 0.25, -0.34, 0.68, 0.24, 0.5, 0.75, -0.5, 0.75, -0.68, 0.24 } },
    spark = { { 0, -0.9, 0.2, -0.2, -0.2, -0.2 }, { 0.9, 0, 0.2, 0.2, 0.2, -0.2 }, { 0, 0.9, -0.2, 0.2, 0.2, 0.2 }, { -0.9, 0, -0.2, -0.2, -0.2, 0.2 }, { -0.2, -0.2, 0.2, -0.2, 0.2, 0.2, -0.2, 0.2 } },
    pick = { { -0.72, 0.62, 0.28, -0.4, 0.42, -0.26, -0.58, 0.76 }, { -0.5, -0.66, 0.1, -0.72, 0.36, -0.3, 0.2, -0.3 }, { 0.1, -0.72, 0.72, -0.1, 0.3, -0.36 }, { 0.72, -0.1, 0.66, 0.5, 0.3, -0.2, 0.3, -0.36 } },
    menu = { { -0.6, -0.5, 0.6, -0.5, 0.6, -0.26, -0.6, -0.26 }, { -0.6, -0.12, 0.6, -0.12, 0.6, 0.12, -0.6, 0.12 }, { -0.6, 0.26, 0.6, 0.26, 0.6, 0.5, -0.6, 0.5 } },
    A = { { -0.13, -0.7, 0.13, -0.7, -0.3, 0.7, -0.6, 0.7 }, { -0.13, -0.7, 0.13, -0.7, 0.6, 0.7, 0.3, 0.7 }, { -0.34, 0.14, 0.34, 0.14, 0.4, 0.38, -0.4, 0.38 } },
    B = { { -0.5, -0.7, -0.22, -0.7, -0.22, 0.7, -0.5, 0.7 }, { -0.3, -0.7, 0.2, -0.7, 0.42, -0.5, 0.2, -0.46, -0.3, -0.46 }, { 0.42, -0.5, 0.42, -0.2, 0.2, -0.24, 0.2, -0.46 },
        { -0.3, -0.14, -0.3, 0.12, 0.24, 0.12, 0.42, -0.2, 0.2, -0.24 }, { 0.24, -0.12, 0.52, 0.12, 0.28, 0.2, 0.1, 0.1 }, { 0.52, 0.12, 0.52, 0.46, 0.28, 0.42, 0.28, 0.2 }, { 0.52, 0.46, 0.28, 0.7, -0.3, 0.7, -0.3, 0.44, 0.28, 0.42 } },
}
-- A gear: a ring of teeth round a disc.
GLYPHS.gear = {}
for tooth = 0, 7 do
    local angle, points = tooth * math.pi / 4, {}
    for _, corner in ipairs({ { 0.34, -0.2 }, { 0.78, -0.13 }, { 0.78, 0.13 }, { 0.34, 0.2 } }) do
        points[#points + 1] = corner[1] * math.cos(angle) - corner[2] * math.sin(angle)
        points[#points + 1] = corner[1] * math.sin(angle) + corner[2] * math.cos(angle)
    end
    GLYPHS.gear[tooth + 1] = points
end

local function ink(color, alpha) love.graphics.setColor(color[1], color[2], color[3], alpha) end

local function glyph(name, x, y, size)
    for _, polygon in ipairs(GLYPHS[name]) do
        local points = {}
        for index = 1, #polygon, 2 do points[index], points[index + 1] = x + polygon[index] * size, y + polygon[index + 1] * size end
        love.graphics.polygon("fill", points)
    end
    if name == "gear" then love.graphics.setLineWidth(size * 0.3) love.graphics.circle("line", x, y, size * 0.42) end
end

local function plate(x, y, size, held)
    ink(held and HELD or PAPER, held and 0.8 or THROUGH * 0.75)
    love.graphics.circle("fill", x, y, size)
    love.graphics.setLineWidth(math.max(1.5, size * 0.07))
    ink(INK, THROUGH + 0.2)
    love.graphics.circle("line", x, y, size)
end

function TouchControlsRender.draw(controls, layout)
    if not controls.shown then return end
    for _, button in ipairs(layout.buttons) do
        plate(button.x, button.y, button.size, controls.held[button.key])
        ink(INK, 0.8)
        if button.ring then
            love.graphics.setLineWidth(button.size * 0.12)
            for part = 0, 3 do
                love.graphics.arc("line", "open", button.x, button.y, button.size * 0.76, part * math.pi / 2 + 0.25, (part + 1) * math.pi / 2 - 0.25)
            end
        end
        glyph(button.glyph, button.x, button.y, button.size * (button.ring and 0.42 or 0.58))
    end
    local pad = controls:pad(layout)
    plate(pad.x, pad.y, pad.size, false)
    for _, way in ipairs({ { "right", 1, 0 }, { "down", 0, 1 }, { "left", -1, 0 }, { "up", 0, -1 } }) do
        local x, y, size = way[2], way[3], pad.size
        local held = controls.held[way[1]]
        ink(held and HELD or INK, held and 1 or 0.7)
        love.graphics.polygon("fill", pad.x + x * size * 0.86, pad.y + y * size * 0.86,
            pad.x + x * size * 0.52 - y * size * 0.26, pad.y + y * size * 0.52 + x * size * 0.26,
            pad.x + x * size * 0.52 + y * size * 0.26, pad.y + y * size * 0.52 - x * size * 0.26)
    end
    love.graphics.setLineWidth(1)
    love.graphics.setColor(1, 1, 1, 1)
end

return TouchControlsRender
