local Palette = require("love.render.palette")

local ProjectileRender = {}

function ProjectileRender.draw(projectile, screen_x, screen_y, scale)
    if not projectile or not projectile.pose then
        return
    end
    local pixel_size = scale / 16
    local tile_count = #projectile.pose.tiles
    local width = math.min(2, tile_count) * 8
    local origin_x = screen_x - width * pixel_size * 0.5
    local origin_y = screen_y - math.ceil(tile_count / 2) * 8 * pixel_size - scale * 0.2
    for tile_index, pixels in ipairs(projectile.pose.tiles) do
        local tile_x = ((tile_index - 1) % 2) * 8
        local tile_y = math.floor((tile_index - 1) / 2) * 8
        for pixel_index, color_index in ipairs(pixels) do
            if color_index ~= 0 then
                local color = Palette.FFA[color_index + 1]
                love.graphics.setColor(color[1], color[2], color[3], color[4])
                local x = (pixel_index - 1) % 8
                local y = math.floor((pixel_index - 1) / 8)
                love.graphics.rectangle("fill", origin_x + (tile_x + x) * pixel_size,
                    origin_y + (tile_y + y) * pixel_size, pixel_size + 0.5, pixel_size + 0.5)
            end
        end
    end
end

return ProjectileRender
