-- FFA's naming screen in its two windows, windowData.namingScreenTop 02:5CCC and namingScreenBottom 02:5CD6:
-- the name so far above, and six of the grid's nine rows below, scrolled to keep the cursor in view.
local Window = require("love.render.ffa_window")

local NameEntryRender = {}

local TOP = { x = 0, y = 0, width_delta = 14, height_delta = 3 }
local BOTTOM = { x = 0, y = 4, width_delta = 19, height_delta = 13 }
local VISIBLE_ROWS = 6

local function draw_text(font, record, metrics, text, column, row)
    local x, y = Window.position(record, metrics, column, row)
    local drawn, draw_error = font:draw_text(text, x, y, metrics.scale, false)
    assert(drawn, draw_error)
end

function NameEntryRender.draw(view, width, height, font)
    if not view then return end
    assert(font, "the naming screen requires decoded FFA font tiles")
    local metrics = Window.metrics(width, height)
    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("fill", 0, 0, width, height)
    for _, record in ipairs({ TOP, BOTTOM }) do
        local drawn, draw_error = Window.draw(font, record, 0, record.height_delta + 1, metrics)
        assert(drawn, draw_error)
    end
    draw_text(font, TOP, metrics, view.label, 1, 1)
    draw_text(font, TOP, metrics, view.name, 8, 1)
    draw_text(font, TOP, metrics, "____", 8, 2)
    local first = math.max(0, math.min(view.row - 2, view.rows - VISIBLE_ROWS))
    for shown = 0, VISIBLE_ROWS - 1 do
        for column = 0, view.columns - 1 do
            local letter = view.letters[(first + shown) * view.columns + column + 1]
            draw_text(font, BOTTOM, metrics, letter, 2 + column * 2, 1 + shown * 2)
        end
    end
    local x, y = Window.position(BOTTOM, metrics, 1 + view.column * 2, 1 + (view.row - first) * 2)
    local tile = 8 * metrics.scale
    local ink = font.atlas.colors[4]
    love.graphics.setColor(ink[1], ink[2], ink[3], 1)
    love.graphics.polygon("fill", x + tile * 0.2, y + tile * 0.15, x + tile * 0.85, y + tile * 0.5,
        x + tile * 0.2, y + tile * 0.85)
end

return NameEntryRender
