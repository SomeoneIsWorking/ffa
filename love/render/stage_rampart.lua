-- Battlements on a town's wall: one squared block to a cell, as FFA draws them, with a gap between, a pale worn crown
-- and the wall's bricks on its face.
local StageModels = require("love.render.stage_models")

local StageRampart = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
-- The castle's brick, and a castle picture that holds all four colours.
local BRICK, INK = 0x55, 0x1F
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
local HALF, THICK, HIGH = 0.33, 0.36, 0.5

local function plate(builder, number, light, x0, y0, x1, y1, z)
    painted(builder, INK, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

local function lid(builder, number, light, x0, x1, y, back, front)
    painted(builder, INK, number, light, { { x0, y, front }, { x1, y, front }, { x1, y, back }, { x0, y, back } })
end

function StageRampart.merlon(builder, merlon)
    local x, z, y = merlon.x + 0.5, merlon.z + 0.5, merlon.y
    local along = merlon.edge == "n" or merlon.edge == "s"
    local half, deep = along and HALF or THICK / 2, along and THICK / 2 or HALF
    if merlon.edge == "n" then z = merlon.z + deep elseif merlon.edge == "s" then z = merlon.z + 1 - deep + 0.04
    elseif merlon.edge == "w" then x = merlon.x + half else x = merlon.x + 1 - half end
    local high = HIGH - 0.05 * chance(merlon.x, merlon.z, 201)
    local x0, x1, front, back = x - half, x + half, z + deep, z - deep
    local light = scaled(builder:light(x, y + high + 0.1, front + 0.1), 0.95 + 0.1 * chance(merlon.x, merlon.z, 202))
    plate(builder, BLACK, light, x0 - 0.03, y, x1 + 0.03, y + high, front)
    polygon(builder, BRICK, light, { { x0, y, front + 0.01, 0.1, 0.8 }, { x1, y, front + 0.01, 0.1 + 2 * half, 0.8 },
        { x1, y + high - 0.06, front + 0.01, 0.1 + 2 * half, 0.25 }, { x0, y + high - 0.06, front + 0.01, 0.1, 0.25 } })
    -- A capping slab a little wider than the block.
    plate(builder, DARK, light, x0 - 0.04, y + high - 0.1, x1 + 0.04, y + high, front + 0.03)
    lid(builder, BLACK, light, x0 - 0.06, x1 + 0.06, y + high, back - 0.04, front + 0.05)
    lid(builder, LIGHT, light, x0 - 0.03, x1 + 0.03, y + high + 0.005, back - 0.01, front + 0.03)
    lid(builder, WHITE, light, x0 + 0.02, x1 - 0.03, y + high + 0.01, back + 0.05, front - 0.02)
    -- Its shadow on the wall-walk.
    lid(builder, DARK, scaled(light, 0.8), x1 + 0.03, x1 + 0.22, y + 0.008, back - 0.04, front - 0.06)
end

return StageRampart
