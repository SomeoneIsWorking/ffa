local TileBillboard = require("love.render.tile_billboard")

local NpcRender = {}

function NpcRender.draw(actor, screen_x, screen_y, scale)
    if actor and actor.pose then
        TileBillboard.draw(actor.pose, screen_x, screen_y, scale)
    end
end

return NpcRender
