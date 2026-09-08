local Palette = require("love.render.palette")

local TileBillboard = {}
local OAM_X_FLIP = 0x20

local function has_x_flip(attributes)
    return math.floor((attributes or 0) / OAM_X_FLIP) % 2 == 1
end

function TileBillboard.draw(pose, screen_x, screen_y, scale)
    local pixel_size = scale / 16
    local origin_x = screen_x - pixel_size * 8
    local origin_y = screen_y - pixel_size * 16 - scale * 0.2
    local flip_x = has_x_flip(pose.attr)
    for tile_index, pixels in ipairs(pose.tiles) do
        local tile_x = ((tile_index - 1) % 2) * 8
        local tile_y = math.floor((tile_index - 1) / 2) * 8
        for pixel_index, color_index in ipairs(pixels) do
            if color_index ~= 0 then
                local color = Palette.FFA[color_index + 1]
                love.graphics.setColor(color[1], color[2], color[3], color[4])
                local source_x = (pixel_index - 1) % 8
                local x = flip_x and 7 - source_x or source_x
                local y = math.floor((pixel_index - 1) / 8)
                love.graphics.rectangle("fill", origin_x + (tile_x + x) * pixel_size,
                    origin_y + (tile_y + y) * pixel_size, pixel_size + 0.5, pixel_size + 0.5)
            end
        end
    end
end

return TileBillboard
