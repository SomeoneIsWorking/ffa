-- The first screen of a new install: it asks for the player's own copy of the game.
local RomSetupRender = {}

local fonts = {}
local function font(size)
    size = math.max(8, math.floor(size))
    fonts[size] = fonts[size] or love.graphics.newFont(size)
    return fonts[size]
end

function RomSetupRender.draw(view, width, height)
    love.graphics.clear(0.035, 0.047, 0.075, 1)
    local before, scale = love.graphics.getFont(), math.min(width / 200, height / 120)
    local left, top, wide, high = (width - 168 * scale) / 2, (height - 92 * scale) / 2, 168 * scale, 92 * scale
    love.graphics.setColor(0.08, 0.11, 0.18, 0.98)
    love.graphics.rectangle("fill", left, top, wide, high, 4 * scale)
    love.graphics.setColor(0.92, 0.86, 0.45, 1)
    love.graphics.setLineWidth(math.max(1, scale * 0.7))
    love.graphics.rectangle("line", left, top, wide, high, 4 * scale)
    local function line(text, y, size, red, green, blue)
        love.graphics.setFont(font(size * scale))
        love.graphics.setColor(red, green, blue, 1)
        love.graphics.printf(text, left + 8 * scale, top + y * scale, wide - 16 * scale, "center")
    end
    line("Final Fantasy Adventure in 3D", 8, 9, 1, 1, 1)
    line("This remake needs your own copy of the Game Boy game.", 22, 5, 0.8, 0.84, 0.9)
    love.graphics.setColor(0.92, 0.86, 0.45, 1)
    love.graphics.rectangle("fill", left + 44 * scale, top + 34 * scale, wide - 88 * scale, 17 * scale, 3 * scale)
    line(view.dialog_open and "Choosing..." or "Choose the file", 38, 7, 0.08, 0.1, 0.16)
    if view.status ~= "" then line(view.status, 57, 5, 0.95, 0.75, 0.6) end
    if love.system.getOS() ~= "Android" then
        line(view.path_text ~= "" and view.path_text or "You can also drop the file here, or type where it is and press Enter.", 74, 4.5, 0.6, 0.67, 0.78)
    end
    love.graphics.setFont(before)
    love.graphics.setLineWidth(1)
end

return RomSetupRender
