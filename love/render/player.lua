local PlayerRender = {}

local PALETTE = {
    { 0.035, 0.047, 0.075, 0 },
    { 0.18, 0.24, 0.23, 1 },
    { 0.62, 0.58, 0.42, 1 },
    { 0.95, 0.89, 0.52, 1 },
}

local DIRECTIONS = { east = 0, west = 1, north = 2, south = 3 }

function PlayerRender.pose_index(simulation)
    local direction = DIRECTIONS[simulation.facing]
    if direction == nil then
        return nil
    end
    return (simulation.walking and 4 or 0) + direction + 1
end

local function draw_fallback(simulation, screen_x, screen_y, scale)
    love.graphics.setColor(0.95, 0.89, 0.52, 1)
    love.graphics.circle("fill", screen_x, screen_y - scale * 0.2, math.max(5, scale * 0.22))
    love.graphics.setColor(0.20, 0.10, 0.08, 1)
    love.graphics.circle("line", screen_x, screen_y - scale * 0.2, math.max(5, scale * 0.22))
end

function PlayerRender.draw(pose_set, simulation, screen_x, screen_y, scale)
    local index = PlayerRender.pose_index(simulation)
    local pose = pose_set and index and pose_set.poses[index]
    if not pose then
        draw_fallback(simulation, screen_x, screen_y, scale)
        return
    end
    local pixel_size = scale / 16
    local origin_x = screen_x - pixel_size * 8
    local origin_y = screen_y - pixel_size * 16 - scale * 0.2
    for tile_index, pixels in ipairs(pose.tiles) do
        local tile_x = ((tile_index - 1) % 2) * 8
        local tile_y = math.floor((tile_index - 1) / 2) * 8
        for pixel_index, color_index in ipairs(pixels) do
            if color_index ~= 0 then
                local color = PALETTE[color_index + 1]
                love.graphics.setColor(color[1], color[2], color[3], color[4])
                local x = tile_x + (pixel_index - 1) % 8
                local y = tile_y + math.floor((pixel_index - 1) / 8)
                love.graphics.rectangle("fill", origin_x + x * pixel_size,
                    origin_y + y * pixel_size, pixel_size + 0.5, pixel_size + 0.5)
            end
        end
    end
end

return PlayerRender
