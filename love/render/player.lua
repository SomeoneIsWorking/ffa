local PlayerRender = {}
local TileBillboard = require("love.render.tile_billboard")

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
    TileBillboard.draw(pose, screen_x, screen_y, scale)
end

return PlayerRender
