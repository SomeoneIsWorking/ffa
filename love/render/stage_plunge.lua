-- The foot of a great fall, one cell of it: spray thrown up where the water strikes, in small round puffs (`hung plunge`,
-- on a climb that is a fall's own face, down which a story drops the hero).
local StageModels = require("love.render.stage_models")

local StagePlunge = {}

local chance = StageModels.chance
-- A picture map $00 never shows, whose slot carries the clouds' white and blue.
local PUFF = 0x0F
local SIDES = 9

function StagePlunge.plunge(builder, climb)
    local foot = climb.bottom.level
    local function patch(number, points)
        local u, v = StageModels.ink(builder, PUFF, number)
        for index = 2, #points - 1 do
            for _, point in ipairs({ points[1], points[index], points[index + 1] }) do builder:vertex(PUFF, point[1], point[2], point[3], u, v, { 1, 1, 1 }) end
        end
    end
    for puff = 0, 6 do
        local x = climb.x + (puff + 0.2 + 0.7 * chance(climb.x, puff, 291)) / 7
        local z = climb.z + 1.1 + 0.55 * chance(climb.x, puff, 292)
        local size = 0.13 + 0.17 * chance(climb.x, puff, 293)
        -- Those nearest the fall are thrown highest.
        local y = foot + 0.05 + 0.5 * math.max(0, climb.z + 1.5 - z) * chance(climb.x, puff, 294)
        for _, look in ipairs({ { 1.12, 1, -0.03 }, { 1, 0, 0 } }) do
            local points = {}
            for step = 0, SIDES - 1 do
                local angle = step * 2 * math.pi / SIDES
                local reach = size * look[1] * (0.9 + 0.2 * chance(climb.x + puff, step, 295))
                points[#points + 1] = { x + math.cos(angle) * reach, y + size * 0.6 + math.sin(angle) * reach * 0.75 + look[3], z + look[1] * -0.02 + 0.05 }
            end
            patch(look[2], points)
        end
    end
end

return StagePlunge
